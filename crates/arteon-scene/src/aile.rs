//! L'aile ajoutée au musée pendant la visite, pour des œuvres qui ne sont pas dans l'exposition : on
//! cherche un mur extérieur libre, on y perce une porte, et l'on aligne derrière autant de galeries de
//! douze œuvres qu'il en faut.

use std::ops::Deref;

use arteon_core::plan::{Door, Room, Side};

use crate::{Accrochee, Musee, Statue, Tableau, entrance};

/// La longueur d'une galerie de l'aile (dans le sens de la marche), sa largeur et sa hauteur.
const LENGTH: f32 = 20.0;
const ACROSS: f32 = 9.0;
pub const WING_HEIGHT: f32 = 5.0;
/// La largeur des portes de l'aile (celle qui la relie au musée peut être plus étroite).
const DOOR: f32 = 3.0;
/// Les œuvres d'une galerie : six par grand mur.
pub const PER_ROOM: usize = 12;
const PER_WALL: usize = PER_ROOM / 2;
/// La plus grande dimension d'une œuvre de l'aile, en mètres.
const SIZE: f32 = 1.6;

/// La taille d'une œuvre de l'aile, en mètres, d'après les proportions de son image (largeur / hauteur).
pub fn wing_size(ratio: f32) -> (f32, f32) {
    let ratio = ratio.clamp(0.3, 3.0);
    if ratio >= 1.0 { (SIZE, SIZE / ratio) } else { ((SIZE * ratio).max(0.5), SIZE) }
}

/// Où l'aile s'attache au musée, et ses galeries.
#[derive(Clone, Debug)]
pub struct Wing {
    /// La salle du musée d'où l'on y entre, et la porte à y percer.
    pub room: usize,
    pub door: Door,
    /// Ses galeries, de la plus proche à la plus lointaine ; sans nom, aux couleurs de la salle d'où l'on
    /// vient.
    pub galleries: Vec<Room<(), Vec<Door>>>,
    /// Le rang de la première, une fois ajoutées à la suite des salles du musée.
    first: usize,
}

/// Le rectangle (x0, x1, z0, z1) d'une salle.
type Rect = (f32, f32, f32, f32);

fn rect(x: f32, z: f32, width: f32, depth: f32) -> Rect {
    (x - width / 2.0, x + width / 2.0, z - depth / 2.0, z + depth / 2.0)
}

fn overlap(a: Rect, b: Rect, margin: f32) -> bool {
    a.0 < b.1 + margin && b.0 < a.1 + margin && a.2 < b.3 + margin && b.2 < a.3 + margin
}

/// Les galeries derrière la porte (`x`, `z`) du mur `side` : (centre x, centre z, largeur, profondeur).
fn galleries(x: f32, z: f32, side: Side, count: usize) -> impl Iterator<Item = (f32, f32, f32, f32)> {
    let (ix, iz) = side.inward();
    (0..count).map(move |k| {
        let d = LENGTH * k as f32 + LENGTH / 2.0;
        let (cx, cz) = (x - ix * d, z - iz * d);
        match side {
            Side::North | Side::South => (cx, cz, ACROSS, LENGTH),
            Side::East | Side::West => (cx, cz, LENGTH, ACROSS),
        }
    })
}

/// Où percer la porte de l'aile : une salle, un mur et une position le long de ce mur. Le mur doit donner
/// sur l'extérieur, la porte ne toucher ni un tableau, ni une autre porte, ni une sculpture, et l'aile ne
/// recouvrir aucune salle ni barrer l'entrée du musée.
fn doorway<T, D: Deref<Target = [Door]>>(
    rooms: &[Room<T, D>],
    tableaux: &[Tableau],
    statues: &[Statue],
    count: usize,
    door: f32,
    margin: f32,
) -> Option<(usize, Side, f32)> {
    let outside = entrance(rooms).map(|(_, x, z, side)| {
        let (ix, iz) = side.inward();
        (x - ix * 3.0, z - iz * 3.0)
    });
    // Les dernières salles d'abord : l'aile prolonge la visite.
    for (r, room) in rooms.iter().enumerate().rev().filter(|(_, room)| !room.corridor) {
        for side in [Side::North, Side::East, Side::West, Side::South] {
            let reach = room.wall_length(side) / 2.0 - door / 2.0 - 0.8;
            if reach < 0.0 {
                continue;
            }
            // Le milieu du mur, puis de part et d'autre, tous les cinquante centimètres.
            let steps = (1..).map(|k| k as f32 * 0.5).take_while(|p| *p <= reach);
            let free = |&position: &f32| {
                let (lo, hi) = (position - door / 2.0 - margin, position + door / 2.0 + margin);
                let hits = |at: f32, width: f32| at - width / 2.0 < hi && lo < at + width / 2.0;
                if room.doors.iter().any(|d| d.side == side && hits(d.position, d.width))
                    || tableaux.iter().any(|t| t.room == r && t.side == side && hits(t.position, t.width))
                {
                    return false;
                }
                let (x, z) = room.point_on(side, position);
                if statues.iter().any(|s| (s.x - x).hypot(s.z - z) < s.radius + door) {
                    return false;
                }
                galleries(x, z, side, count).all(|(cx, cz, w, d)| {
                    let gallery = rect(cx, cz, w, d);
                    !rooms.iter().enumerate().any(|(k, other)| {
                        let margin = if k == r { -0.05 } else { 0.3 };
                        overlap(gallery, rect(other.x, other.z, other.width, other.depth), margin)
                    }) && outside.is_none_or(|(x, z)| {
                        !(gallery.0 - 2.0 < x && x < gallery.1 + 2.0 && gallery.2 - 2.0 < z && z < gallery.3 + 2.0)
                    })
                })
            };
            if let Some(position) = std::iter::once(0.0).chain(steps.flat_map(|p| [p, -p])).find(free) {
                return Some((r, side, position));
            }
        }
    }
    None
}

impl Wing {
    /// L'aile de `works` œuvres pour ce musée. `None` : rien à accrocher, ou aucun mur libre.
    pub fn new<T, D: Deref<Target = [Door]>>(
        rooms: &[Room<T, D>],
        tableaux: &[Tableau],
        statues: &[Statue],
        works: usize,
    ) -> Option<Wing> {
        if works == 0 {
            return None;
        }
        let count = works.div_ceil(PER_ROOM);
        // Une porte large si un mur le permet ; sinon plus étroite, entre deux tableaux.
        let (width, (room, side, position)) = [(DOOR, 0.5), (2.2, 0.3), (1.6, 0.2), (1.2, 0.12)]
            .into_iter()
            .find_map(|(door, margin)| doorway(rooms, tableaux, statues, count, door, margin).map(|found| (door, found)))?;
        let (x, z) = rooms[room].point_on(side, position);
        let number = rooms.iter().map(|r| r.number).max().unwrap_or(0);
        let galleries = galleries(x, z, side, count).enumerate().map(|(k, (x, z, w, depth))| {
            let mut doors = vec![Door { side: side.opposite(), position: 0.0, width: if k == 0 { width } else { DOOR } }];
            if k + 1 < count {
                doors.push(Door { side, position: 0.0, width: DOOR });
            }
            Room {
                name: (),
                theme: (),
                walls: rooms[room].walls,
                x,
                z,
                width: w,
                depth,
                height: WING_HEIGHT,
                corridor: false,
                number: number + k + 1,
                doors,
            }
        });
        Some(Wing { room, door: Door { side, position, width }, galleries: galleries.collect(), first: rooms.len() })
    }

    /// Où accrocher l'œuvre `n` de l'aile : six sur chacun des deux grands murs d'une galerie. Rend aussi
    /// sa place sur le mur, à partir de un.
    pub fn hang(&self, n: usize, ratio: f32) -> (Tableau, u8) {
        let walls = match self.door.side {
            Side::North | Side::South => [Side::West, Side::East],
            Side::East | Side::West => [Side::North, Side::South],
        };
        let (place, slot) = (n % PER_ROOM, n % PER_WALL);
        let (width, height) = wing_size(ratio);
        let tableau = Tableau {
            room: self.first + n / PER_ROOM,
            side: walls[place / PER_WALL],
            position: -LENGTH / 2.0 + LENGTH * (slot as f32 + 0.5) / PER_WALL as f32,
            center: 1.8f32.max(0.5 + height / 2.0),
            width,
            height,
        };
        (tableau, slot as u8 + 1)
    }
}

/// Une œuvre à accrocher dans l'aile : son cartel, son image et les proportions de celle-ci.
#[derive(Clone, Debug)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
pub struct Invitee {
    pub slug: String,
    pub titre: String,
    pub artiste: String,
    pub annee: String,
    pub image: String,
    /// Largeur / hauteur.
    pub proportions: f32,
}

impl Musee {
    /// Ajoute au musée une aile où sont accrochées `invitees`, à la suite de ses œuvres. `nom` : le nom de
    /// la galerie `n` (à partir de un). Faux, et rien ne change, s'il n'y a rien à accrocher ou aucun mur
    /// libre.
    pub fn agrandir(&mut self, invitees: Vec<Invitee>, nom: impl Fn(usize) -> String) -> bool {
        let tableaux: Vec<Tableau> = self.oeuvres.iter().map(|o| o.tableau).collect();
        let statues: Vec<Statue> = self.sculptures.iter().map(|s| s.statue).collect();
        let Some(aile) = Wing::new(&self.salles, &tableaux, &statues, invitees.len()) else { return false };
        let cadre = self.oeuvres.first().map_or(crate::Frame::Wood, |o| o.cadre);
        self.oeuvres.extend(invitees.into_iter().enumerate().map(|(n, o)| Accrochee {
            slug: o.slug,
            titre: o.titre,
            artiste: o.artiste,
            annee: o.annee,
            image: o.image,
            tableau: aile.hang(n, o.proportions).0,
            cadre,
        }));
        self.salles[aile.room].doors.push(aile.door);
        self.salles.extend(aile.galleries.into_iter().enumerate().map(|(k, g)| Room {
            name: nom(k + 1),
            theme: String::new(),
            walls: g.walls,
            x: g.x,
            z: g.z,
            width: g.width,
            depth: g.depth,
            height: g.height,
            corridor: g.corridor,
            number: g.number,
            doors: g.doors,
        }));
        true
    }
}
