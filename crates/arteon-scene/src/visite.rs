//! La scène d'une exposition et sa visite : l'entrée, puis chaque salle dans l'ordre du fichier, avec
//! un arrêt devant chaque tableau et autour de chaque sculpture ; d'une salle à l'autre, le chemin
//! passe par les portes, et la visite revient à l'entrée. Une fonction pure du temps, comme la marche
//! libre d'un pas à l'autre : tout se teste sans navigateur.

use std::borrow::Cow;
use std::ops::Deref;

use arteon_core::plan::{Door, Room, Side, WALL};

use crate::{Passage, Rect, Statue, bench, entrance, obstacles, on_wall, push_out, room_at, route};

/// Un tableau accroché : sa salle, son mur, sa place sur le mur (en mètres depuis le milieu), la
/// hauteur de son centre et sa taille.
#[derive(Clone, Copy, Debug)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
pub struct Tableau {
    pub room: usize,
    pub side: Side,
    pub position: f32,
    pub center: f32,
    pub width: f32,
    pub height: f32,
}

/// Ce que regarde le visiteur à un arrêt.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Focus {
    /// Un tableau (son index dans `artworks`).
    Art(usize),
    /// Une sculpture (son index dans `sculptures`).
    Sculpture(usize),
}

/// Un arrêt de la visite : où se tient le visiteur, ce qu'il regarde, combien de temps.
#[derive(Clone, Copy, Debug)]
pub struct Stop {
    pub eye: [f32; 3],
    pub look: [f32; 3],
    pub hold: f32,
    pub focus: Option<Focus>,
}

pub const EYE: f32 = 1.65;
/// La tangente de la moitié du champ de vision vertical de la caméra (45°).
pub const HALF_FOV_TAN: f32 = 0.414_213_56;

fn stop(eye: [f32; 3], look: [f32; 3], hold: f32) -> Stop {
    Stop {
        eye,
        look,
        hold,
        focus: None,
    }
}

/// L'écran du visiteur : ses proportions (largeur / hauteur), et la part de l'image que l'interface
/// couvre en haut et en bas (la barre de visite, le cartel) ; le tableau regardé est cadré dans ce
/// qui reste.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Screen {
    pub aspect: f32,
    pub top: f32,
    pub bottom: f32,
}

impl Screen {
    /// L'écran pour lequel le parcours est tracé : large, et rien par-dessus.
    pub const PLAN: Screen = Screen {
        aspect: 16.0 / 9.0,
        top: 0.0,
        bottom: 0.0,
    };
}

/// Ce que voit le visiteur à un moment de la visite.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Pose {
    pub eye: [f32; 3],
    pub look: [f32; 3],
    /// L'œuvre regardée, s'il y en a une.
    pub focus: Option<Focus>,
}

/// Le rayon du visiteur, vu de dessus.
pub const BODY: f32 = 0.3;

/// Une exposition mise en place : ses salles, ses tableaux et ses sculptures, avec tout ce qui s'en
/// calcule une fois (les obstacles, le parcours et sa durée). Les tableaux et les sculptures gardent
/// l'ordre du fichier : `Focus` est leur rang.
pub struct Scene<'a, T: Clone, D: Clone> {
    pub rooms: Cow<'a, [Room<T, D>]>,
    pub tableaux: Vec<Tableau>,
    pub statues: Vec<Statue>,
    /// Les obstacles du visiteur, vus de dessus : murs, bancs, socles.
    pub walls: Vec<Rect>,
    /// Les bancs et les sculptures : (x, z, rayon).
    round: Vec<(f32, f32, f32)>,
    /// Le parcours de la visite guidée.
    pub stops: Vec<Stop>,
    /// Le trajet de chaque arrêt au suivant, et le moment où l'on y arrive, en secondes.
    travels: Vec<f32>,
    arrivals: Vec<f32>,
    duration: f32,
}

impl<'a, T: Clone, D: Clone + Deref<Target = [Door]>> Scene<'a, T, D> {
    pub fn new(rooms: impl Into<Cow<'a, [Room<T, D>]>>, tableaux: Vec<Tableau>, statues: Vec<Statue>) -> Self {
        let rooms = rooms.into();
        let walls = obstacles(&rooms, &statues);
        let mut scene = Scene {
            rooms,
            tableaux,
            statues,
            walls,
            round: vec![],
            stops: vec![],
            travels: vec![],
            arrivals: vec![],
            duration: 0.0,
        };
        scene.round = (0..scene.rooms.len())
            .flat_map(|r| scene.round_obstacles(r))
            .collect();
        scene.stops = scene.plan();
        let list = &scene.stops;
        scene.travels = (0..list.len())
            .map(|i| travel(&list[i], &list[(i + 1) % list.len()]))
            .collect();
        for (stop, travel) in scene.stops.iter().zip(&scene.travels) {
            scene.arrivals.push(scene.duration);
            scene.duration += stop.hold + travel;
        }
        scene
    }

    /// La durée d'un tour complet, en secondes.
    pub fn duration(&self) -> f32 {
        self.duration
    }

    /// Le centre d'un tableau, sur la face du mur.
    pub fn tableau_center(&self, art: usize) -> [f32; 3] {
        let a = &self.tableaux[art];
        on_wall(&self.rooms[a.room], a.side, a.position, a.center, 0.0).0
    }

    /// Le recul possible devant un tableau, jusqu'au mur d'en face.
    fn room_for(&self, art: usize) -> f32 {
        let a = &self.tableaux[art];
        let room = &self.rooms[a.room];
        let across = match a.side {
            Side::East | Side::West => room.width,
            _ => room.depth,
        };
        (across - 2.0 * WALL - 0.7).max(1.2)
    }

    /// L'œil et le point regardé devant le tableau `art`, sur cet écran.
    pub fn art_view(&self, art: usize, screen: Screen) -> ([f32; 3], [f32; 3]) {
        let a = &self.tableaux[art];
        let center = self.tableau_center(art);
        // Le tableau tient dans la bande libre entre la barre et le cartel.
        let Screen {
            aspect,
            top,
            bottom,
        } = screen;
        let band = (1.0 - top - bottom).max(0.4);
        let mut d = distance_for(a.width, a.height / band, aspect).min(self.room_for(art));
        let (ix, iz) = a.side.inward();
        // Reculer, mais pas jusque dans un banc ou un socle : s'arrêter 40 cm avant.
        let blocked = |k: f32| {
            let (x, z) = (center[0] + ix * k, center[2] + iz * k);
            self.walls.iter().any(|&(x0, x1, z0, z1)| {
                x > x0 - 0.4 && x < x1 + 0.4 && z > z0 - 0.4 && z < z1 + 0.4
            })
        };
        let mut k = 0.6;
        while k < d {
            if blocked(k) {
                d = (k - 0.1).max(1.2);
                break;
            }
            k += 0.1;
        }
        // Regarder un peu plus bas (ou plus haut) : le tableau monte au milieu de la bande libre.
        let shift = (bottom - top) * d * HALF_FOV_TAN;
        (
            [center[0] + ix * d, EYE, center[2] + iz * d],
            [center[0], center[1] - shift, center[2]],
        )
    }

    /// L'œil et le point regardé devant une sculpture : de face (ou du côté le plus dégagé),
    /// assez loin pour la voir en entier.
    pub fn sculpture_view(&self, s: &Statue) -> ([f32; 3], [f32; 3]) {
        let room = &self.rooms[s.room];
        let top = s.plinth + s.height;
        let d = ((top / 2.0) / (HALF_FOV_TAN * 0.8)).max(s.radius + 1.5);
        let target = [s.x, (s.plinth + top) / 2.0, s.z];
        let eye_y = EYE.min(top + 0.2).max(1.2);
        // De face d'abord, puis en tournant d'un quart de tour, jusqu'à trouver la place.
        for turn in [0.0f32, 0.5, -0.5, 1.0, -1.0, 2.0] {
            let angle = s.rotation + turn * std::f32::consts::FRAC_PI_2;
            let (fx, fz) = (angle.sin(), angle.cos());
            for k in [1.0f32, 0.85, 0.7] {
                let (x, z) = (s.x + fx * d * k, s.z + fz * d * k);
                if room.contains(x, z, 0.8) {
                    return ([x, eye_y, z], target);
                }
            }
        }
        ([room.x, eye_y, room.z], target)
    }

    /// Les trois points d'un passage de porte : un peu avant, au milieu, un peu après.
    fn through(&self, p: &Passage) -> [[f32; 3]; 3] {
        let (ix, iz) = p.side.inward();
        let reach = |room: usize, along: f32| -> f32 {
            let r = &self.rooms[room];
            let half = match p.side {
                Side::North | Side::South => r.depth,
                _ => r.width,
            } / 2.0;
            along.min(half - 0.4).max(0.3)
        };
        let before = reach(p.from, 1.6);
        let after = reach(p.to, 1.6);
        [
            [p.x + ix * before, EYE, p.z + iz * before],
            [p.x, EYE, p.z],
            [p.x - ix * after, EYE, p.z - iz * after],
        ]
    }

    /// Le parcours : des arrêts reliés en ligne droite (la caméra glisse d'un arrêt au suivant).
    fn plan(&self) -> Vec<Stop> {
        let galleries: Vec<usize> = (0..self.rooms.len())
            .filter(|&i| !self.rooms[i].corridor)
            .collect();
        let Some(&first) = galleries.first() else {
            return vec![stop([0.0, EYE, 0.0], [0.0, EYE, -5.0], 3.0)];
        };
        // L'entrée du musée (la porte extérieure ; au sud de la première salle par défaut).
        let room = &self.rooms[first];
        let (hall, ex_x, ex_z, ex_side) =
            entrance(&self.rooms).unwrap_or((first, room.x, room.z + room.depth / 2.0, Side::South));
        let (ix, iz) = ex_side.inward();
        let start_eye = [ex_x + ix * 0.8, EYE, ex_z + iz * 0.8];
        let target = &self.rooms[hall];
        let mut list = vec![stop(start_eye, [target.x, EYE, target.z], 2.5)];
        // De l'entrée à la première salle d'exposition.
        if hall != first {
            self.walk_to(&mut list, hall, first);
            let eye = list.last().map_or(start_eye, |s| s.eye);
            list.push(stop(eye, overview(&list, eye, room), 1.2));
        }
        let mut at = first;
        for (n, &g) in galleries.iter().enumerate() {
            if n > 0 {
                self.walk_to(&mut list, at, g);
                let r = &self.rooms[g];
                let eye = list.last().map_or([r.x, EYE, r.z], |s| s.eye);
                list.push(stop(eye, overview(&list, eye, r), 1.2));
            }
            self.visit_room(&mut list, g);
            at = g;
        }
        // Retour à l'entrée, par les portes.
        self.walk_to(&mut list, at, hall);
        list
    }

    /// Ajoute le chemin de la salle `a` à la salle `b`, porte après porte.
    fn walk_to(&self, list: &mut Vec<Stop>, a: usize, b: usize) {
        for p in route(&self.rooms, a, b).unwrap_or_default() {
            let [before, middle, after] = self.through(&p);
            // Jusqu'à la porte, en contournant le banc et les sculptures de la salle.
            if let Some(last) = list.last().map(|s| s.eye) {
                self.detour(list, p.from, last, before);
            }
            list.push(stop(before, ahead(before, middle), 0.0));
            list.push(stop(middle, ahead(middle, after), 0.0));
            list.push(stop(after, ahead(middle, after), 0.0));
        }
    }

    /// Les arrêts d'une salle : ses tableaux et ses sculptures, du plus proche au plus proche
    /// en partant de la position actuelle, avec un détour autour des sculptures.
    fn visit_room(&self, list: &mut Vec<Stop>, room: usize) {
        // Les tableaux de gauche à droite, mur après mur (ouest, nord, est, sud).
        let mut tableaux: Vec<usize> = (0..self.tableaux.len())
            .filter(|&i| self.tableaux[i].room == room)
            .collect();
        tableaux.sort_by(|&a, &b| {
            let (a, b) = (&self.tableaux[a], &self.tableaux[b]);
            a.side
                .order()
                .cmp(&b.side.order())
                .then(a.position.total_cmp(&b.position))
        });
        let statues = self
            .statues
            .iter()
            .enumerate()
            .filter(|(_, s)| s.room == room);
        let mut todo: Vec<Stop> = tableaux
            .into_iter()
            .map(|i| {
                let (eye, look) = self.art_view(i, Screen::PLAN);
                Stop {
                    eye,
                    look,
                    hold: 4.0,
                    focus: Some(Focus::Art(i)),
                }
            })
            .chain(statues.map(|(i, s)| {
                let (eye, look) = self.sculpture_view(s);
                Stop {
                    eye,
                    look,
                    hold: 4.5,
                    focus: Some(Focus::Sculpture(i)),
                }
            }))
            .collect();
        while !todo.is_empty() {
            let here = list.last().map_or([0.0; 3], |s| s.eye);
            let (k, _) = todo
                .iter()
                .enumerate()
                .map(|(k, s)| (k, (s.eye[0] - here[0]).hypot(s.eye[2] - here[2])))
                .fold((0, f32::MAX), |m, c| if c.1 < m.1 { c } else { m });
            let next = todo.remove(k);
            self.detour(list, room, here, next.eye);
            list.push(next);
        }
    }

    /// Ce qu'il faut contourner dans une salle, vu de dessus : (x, z, rayon). Les sculptures
    /// et le banc.
    fn round_obstacles(&self, room: usize) -> Vec<(f32, f32, f32)> {
        let mut out: Vec<(f32, f32, f32)> = self
            .statues
            .iter()
            .filter(|s| s.room == room)
            .map(|s| (s.x, s.z, s.radius))
            .collect();
        if bench(&self.rooms, &self.statues, room).is_some() {
            let r = &self.rooms[room];
            out.push((r.x, r.z, 1.25));
        }
        out
    }

    /// Si le trajet droit de `a` à `b` passe trop près d'une sculpture ou du banc, un point de
    /// passage à côté.
    fn detour(&self, list: &mut Vec<Stop>, room: usize, a: [f32; 3], b: [f32; 3]) {
        for (x, z, radius) in self.round_obstacles(room) {
            let (dx, dz) = (b[0] - a[0], b[2] - a[2]);
            let len2 = (dx * dx + dz * dz).max(1e-6);
            let t = (((x - a[0]) * dx + (z - a[2]) * dz) / len2).clamp(0.0, 1.0);
            let (px, pz) = (a[0] + dx * t, a[2] + dz * t);
            let gap = (px - x).hypot(pz - z);
            let clear = radius + 0.7;
            if gap < clear && t > 0.05 && t < 0.95 {
                // De côté, perpendiculairement au trajet, du côté où il passait déjà.
                let len = len2.sqrt();
                let (nx, nz) = (-dz / len, dx / len);
                let sign = if (px - x) * nx + (pz - z) * nz >= 0.0 {
                    1.0
                } else {
                    -1.0
                };
                let (wx, wz) = (x + nx * sign * (clear + 0.3), z + nz * sign * (clear + 0.3));
                let r = &self.rooms[room];
                if r.contains(wx, wz, 0.6) {
                    let point = [wx, EYE, wz];
                    list.push(stop(point, ahead(a, point), 0.0));
                }
            }
        }
    }

    /// Écarte un point de trajet des bancs et des sculptures : s'il entre dans leur cercle de
    /// sécurité, il est repoussé sur son bord. Le trajet contourne l'obstacle en arc, quelle
    /// que soit la forme de l'écran (les arrêts, eux, changent avec elle).
    fn steer_clear(&self, mut p: [f32; 3]) -> [f32; 3] {
        for &(x, z, r) in &self.round {
            let clear = r + 0.45;
            let (dx, dz) = (p[0] - x, p[2] - z);
            let d = dx.hypot(dz);
            if d < clear {
                let (ux, uz) = if d > 1e-4 {
                    (dx / d, dz / d)
                } else {
                    (1.0, 0.0)
                };
                p[0] = x + ux * clear;
                p[2] = z + uz * clear;
            }
        }
        p
    }

    /// L'œil et le point regardé d'un arrêt, sur cet écran.
    fn placed(&self, stop: &Stop, screen: Screen) -> ([f32; 3], [f32; 3]) {
        match stop.focus {
            Some(Focus::Art(i)) => self.art_view(i, screen),
            _ => (stop.eye, stop.look),
        }
    }

    /// Ce que voit le visiteur au temps `t` de la visite (en boucle), sur cet écran.
    pub fn tour_pose(&self, t: f32, screen: Screen) -> Pose {
        let list = &self.stops;
        let mut rest = t.rem_euclid(self.duration());
        for (i, here) in list.iter().enumerate() {
            let a = self.placed(here, screen);
            if rest < here.hold {
                return Pose {
                    eye: a.0,
                    look: a.1,
                    focus: here.focus,
                };
            }
            rest -= here.hold;
            let next = &list[(i + 1) % list.len()];
            let duration = self.travels[i];
            if rest < duration {
                let b = self.placed(next, screen);
                let k = rest / duration;
                // Le cartel garde l'œuvre quittée jusqu'à mi-chemin, puis montre la suivante.
                let focus = if k < 0.5 {
                    here.focus
                } else {
                    next.focus.or(here.focus)
                };
                // Départ et arrivée en douceur aux arrêts ; vitesse constante aux points de passage.
                let k = match (here.hold > 0.0, next.hold > 0.0) {
                    (true, true) => k * k * (3.0 - 2.0 * k),
                    (true, false) => k * k,
                    (false, true) => 1.0 - (1.0 - k) * (1.0 - k),
                    (false, false) => k,
                };
                let eye = self.steer_clear(lerp3(a.0, b.0, k));
                return Pose {
                    eye,
                    look: blend_look(eye, a, b, k),
                    focus,
                };
            }
            rest -= duration;
        }
        let (eye, look) = self.placed(&list[0], screen);
        Pose {
            eye,
            look,
            focus: list[0].focus,
        }
    }

    /// La visite guidée quitte-t-elle l'œuvre où elle est arrêtée, entre `t` et `t` + `dt` ?
    pub fn leaves(&self, t: f32, dt: f32) -> bool {
        let now = t.rem_euclid(self.duration());
        self.stops.iter().zip(&self.arrivals).any(|(stop, &arrival)| {
            stop.focus.is_some() && stop.hold > 0.0 && (arrival..arrival + stop.hold).contains(&now) && now + dt >= arrival + stop.hold
        })
    }

    /// Le moment où l'on arrive devant l'œuvre suivante (`step` > 0) ou précédente
    /// (`step` < 0), à partir du temps `t`.
    pub fn jump_time(&self, t: f32, step: i32) -> f32 {
        let list = &self.stops;
        let total = self.duration();
        let now = t.rem_euclid(total);
        let mut works: Vec<f32> = (0..list.len())
            .filter(|&i| list[i].focus.is_some())
            .map(|i| self.arrivals[i])
            .collect();
        if works.is_empty() || step == 0 {
            return t;
        }
        works.sort_by(f32::total_cmp);
        let here = works.iter().rposition(|&w| w <= now + 0.01);
        let target = match here {
            Some(i) => (i as i32 + step).rem_euclid(works.len() as i32) as usize,
            None if step > 0 => (step as usize - 1) % works.len(),
            None => (works.len() as i32 + step).rem_euclid(works.len() as i32) as usize,
        };
        t - now + works[target]
    }

    /// Le moment de la visite où l'on arrive devant `focus`.
    pub fn time_of(&self, focus: Focus) -> Option<f32> {
        let list = &self.stops;
        (0..list.len())
            .find(|&i| list[i].focus == Some(focus))
            .map(|i| self.arrivals[i])
    }

    /// Un pas du visiteur libre, de (x, z) à (nx, nz) : il glisse le long des obstacles et ne sort pas
    /// du musée par une porte extérieure.
    pub fn step(&self, from: (f32, f32), to: (f32, f32)) -> (f32, f32) {
        let (x, z) = push_out(&self.walls, to.0, to.1, BODY);
        if room_at(&self.rooms, x, z).is_some() {
            (x, z)
        } else {
            from
        }
    }

    /// L'œuvre que regarde le visiteur libre : la plus proche dans son champ de vision.
    pub fn focus_in_view(&self, eye: [f32; 3], yaw: f32) -> Option<Focus> {
        let (fx, fz) = (yaw.sin(), yaw.cos());
        let score = |x: f32, z: f32, reach: f32| -> Option<f32> {
            let (dx, dz) = (x - eye[0], z - eye[2]);
            let d = dx.hypot(dz);
            let cos = (dx * fx + dz * fz) / d.max(1e-3);
            (d < reach && cos > 0.9).then_some(d)
        };
        let arts = self.tableaux.iter().enumerate().filter_map(|(i, a)| {
            let c = self.tableau_center(i);
            score(c[0], c[2], 5.5 + a.width).map(|d| (d, Focus::Art(i)))
        });
        let statues =
            self.statues.iter().enumerate().filter_map(|(i, s)| {
                score(s.x, s.z, 5.0 + s.height).map(|d| (d, Focus::Sculpture(i)))
            });
        arts.chain(statues)
            .min_by(|a, b| a.0.total_cmp(&b.0))
            .map(|(_, f)| f)
    }
}

/// La distance à laquelle regarder un tableau de `width` × `height` sur un écran de
/// proportions `aspect` (largeur / hauteur) : assez loin pour qu'il tienne dans l'image
/// avec de l'air autour ; sur un téléphone en portrait, le visiteur recule.
pub fn distance_for(width: f32, height: f32, aspect: f32) -> f32 {
    let fit_width = (width / 2.0) / (HALF_FOV_TAN * aspect.max(0.2) * 0.62);
    let fit_height = (height / 2.0) / (HALF_FOV_TAN * 0.72);
    fit_width.max(fit_height).max(1.8)
}

fn ahead(from: [f32; 3], to: [f32; 3]) -> [f32; 3] {
    let (dx, dz) = (to[0] - from[0], to[2] - from[2]);
    let len = (dx * dx + dz * dz).sqrt().max(1e-3);
    [to[0] + dx / len * 6.0, EYE, to[2] + dz / len * 6.0]
}

/// Le point regardé en entrant dans une salle : son centre, un peu plus bas que l'œil
/// (8° au plus) ; si l'œil en est tout près (une salle étroite), droit devant, dans le
/// sens de la marche.
fn overview<T, D>(list: &[Stop], eye: [f32; 3], room: &Room<T, D>) -> [f32; 3] {
    let (dx, dz) = (room.x - eye[0], room.z - eye[2]);
    let d = (dx * dx + dz * dz).sqrt();
    if d >= 1.5 {
        return [room.x, (EYE - 0.14 * d).max(1.4), room.z];
    }
    // Le sens de la marche : depuis le dernier arrêt qui n'est pas à la même place.
    let from = list
        .iter()
        .rev()
        .map(|s| s.eye)
        .find(|p| (p[0] - eye[0]).hypot(p[2] - eye[2]) > 0.2);
    let (mut ux, mut uz) = from.map_or((0.0, -1.0), |p| (eye[0] - p[0], eye[2] - p[2]));
    let n = ux.hypot(uz).max(1e-3);
    (ux, uz) = (ux / n, uz / n);
    [eye[0] + ux * 3.0, EYE - 0.2, eye[2] + uz * 3.0]
}

/// La durée du trajet entre deux arrêts : selon la distance et l'angle à tourner.
fn travel(a: &Stop, b: &Stop) -> f32 {
    let distance = (b.eye[0] - a.eye[0]).hypot(b.eye[2] - a.eye[2]);
    let (ya, _) = heading(a.eye, a.look);
    let (yb, _) = heading(b.eye, b.look);
    let turn = ((yb - ya + std::f32::consts::PI).rem_euclid(std::f32::consts::TAU)
        - std::f32::consts::PI)
        .abs();
    let walking = distance / 1.3;
    let turning = turn.to_degrees() / 50.0;
    // Les points de passage (sans arrêt) s'enchaînent vite ; les arrêts prennent le temps.
    let least = if a.hold == 0.0 || b.hold == 0.0 {
        0.8
    } else {
        2.5
    };
    walking.max(turning).clamp(least, 12.0)
}

fn lerp3(a: [f32; 3], b: [f32; 3], k: f32) -> [f32; 3] {
    [
        a[0] + (b[0] - a[0]) * k,
        a[1] + (b[1] - a[1]) * k,
        a[2] + (b[2] - a[2]) * k,
    ]
}

/// La direction du regard : (cap autour de y, inclinaison), en radians.
pub fn heading(eye: [f32; 3], look: [f32; 3]) -> (f32, f32) {
    let d = [look[0] - eye[0], look[1] - eye[1], look[2] - eye[2]];
    let flat = (d[0] * d[0] + d[2] * d[2]).sqrt();
    (d[0].atan2(d[2]), d[1].atan2(flat))
}

/// Le regard entre deux arrêts : le cap tourne par le plus court chemin. On interpole la
/// direction et non le point regardé : entre deux murs opposés, ce point passerait par
/// l'œil, et la caméra basculerait vers le plafond.
fn blend_look(eye: [f32; 3], a: ([f32; 3], [f32; 3]), b: ([f32; 3], [f32; 3]), k: f32) -> [f32; 3] {
    use std::f32::consts::{PI, TAU};
    let ((yaw_a, pitch_a), (yaw_b, pitch_b)) = (heading(a.0, a.1), heading(b.0, b.1));
    let turn = (yaw_b - yaw_a + PI).rem_euclid(TAU) - PI;
    let (yaw, pitch) = (yaw_a + turn * k, pitch_a + (pitch_b - pitch_a) * k);
    [
        eye[0] + yaw.sin() * pitch.cos(),
        eye[1] + pitch.sin(),
        eye[2] + yaw.cos() * pitch.cos(),
    ]
}
