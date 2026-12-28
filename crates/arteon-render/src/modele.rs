//! Un musée en triangles : les murs, les bancs, les cadres, les socles et les toiles, prêts pour la
//! carte graphique. Rien ici ne lui parle : tout se teste sans elle.

use std::ops::{Deref, Range};

use arteon_core::plan::{Door, Room};
use arteon_scene::{Block, CANVAS_Z, CEILING, FLOOR, Frame, Scene, Shape, bench, frame_shapes, frame_width, lamp_intensity, lamps, on_wall, room_blocks};

const DOS_DE_TOILE: [u8; 3] = [92, 84, 72];
const CARTEL: [u8; 3] = [244, 240, 228];
const SOCLE: [u8; 3] = [214, 208, 196];

/// Un sommet : sa place, sa normale, sa couleur (sRGB) et sa matière.
#[repr(C)]
#[derive(Clone, Copy, Debug, bytemuck::Pod, bytemuck::Zeroable)]
pub struct Sommet {
    pub position: [f32; 3],
    pub normale: [f32; 3],
    pub couleur: [u8; 4],
    /// Le motif (voir [`Motif`]), la rugosité et l'éclat métallique (de 0 à 255).
    pub matiere: [u8; 4],
    /// La place dans l'image, pour une toile ; (0, 0) en haut à gauche.
    pub uv: [f32; 2],
}

/// La taille d'un cartel, en mètres : son image doit avoir les mêmes proportions.
pub const CARTEL_LARGEUR: f32 = 0.24;
pub const CARTEL_HAUTEUR: f32 = 0.15;

/// Ce que le shader dessine sur une surface.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Motif {
    Uni = 0,
    Parquet = 1,
    Platre = 2,
    Toile = 3,
}

/// La couleur d'une sculpture, sa rugosité et son éclat métallique (de 0 à 1).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Matiere {
    pub couleur: [u8; 3],
    pub rugosite: f32,
    pub metal: f32,
}

/// Le volume d'une sculpture : debout, haut comme elle, le milieu de sa base à l'origine.
pub struct Volume {
    pub matiere: Matiere,
    pub forme: Shape,
}

/// Ce que la scène ne dit pas : le cadre de chaque tableau, dans l'ordre de la scène.
#[derive(Default)]
pub struct Decor {
    pub cadres: Vec<Frame>,
}

/// Une lampe : sa place et sa puissance, en lumens.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Lampe {
    pub position: [f32; 3],
    pub puissance: f32,
}

/// Un musée prêt à dessiner.
#[derive(Default)]
pub struct Modele {
    pub sommets: Vec<Sommet>,
    pub indices: Vec<u32>,
    /// Les triangles de chaque salle, et son milieu : les plus proches se dessinent d'abord, et cachent les autres.
    pub salles: Vec<([f32; 3], Range<u32>)>,
    /// Les cadres, les cartels et les socles.
    pub objets: Range<u32>,
    /// Les triangles de chaque toile, dans l'ordre des tableaux de la scène.
    pub toiles: Vec<Range<u32>>,
    /// Le devant de chaque cartel, dans le même ordre : son texte est une image.
    pub cartels: Vec<Range<u32>>,
    pub lampes: Vec<Lampe>,
    /// Où se pose chaque sculpture, dans l'ordre de la scène.
    socles: Vec<Place>,
}

/// Une place dans la salle : un point, et l'angle autour de la verticale.
#[derive(Clone, Copy, Debug)]
struct Place([f32; 3], f32);

impl Modele {
    pub fn new<T: Clone, D: Clone + Deref<Target = [Door]>>(scene: &Scene<T, D>, decor: &Decor) -> Modele {
        let mut m = Modele::default();
        for (i, room) in scene.rooms.iter().enumerate() {
            let debut = m.indices.len() as u32;
            m.salle(room, &bench(&scene.rooms, &scene.statues, i).unwrap_or_default());
            m.salles.push(([room.x, room.height / 2.0, room.z], debut..m.indices.len() as u32));
        }
        let debut = m.indices.len() as u32;
        let mut devants = Vec::new();
        for (i, t) in scene.tableaux.iter().enumerate() {
            let cadre = decor.cadres.get(i).copied().unwrap_or(Frame::Bare);
            let au_mur = |u: f32, y: f32, avant: f32| {
                let (p, angle) = on_wall(&scene.rooms[t.room], t.side, t.position + u, y, avant);
                Place(p, angle)
            };
            let place = au_mur(0.0, t.center, 0.0);
            for (couleur, forme) in frame_shapes(cadre, t.width, t.height, false) {
                m.forme(&forme, place, couleur, Motif::Uni, 0.5, 0.0);
            }
            let mut dos = Shape::default();
            dos.rect(-t.width / 2.0, t.width / 2.0, -t.height / 2.0, t.height / 2.0, CANVAS_Z);
            m.forme(&dos, place, DOS_DE_TOILE, Motif::Uni, 0.9, 0.0);
            let (w, h) = (CARTEL_LARGEUR, CARTEL_HAUTEUR);
            let mut cartel = Shape::default();
            cartel.cuboid(-w / 2.0, w / 2.0, -h / 2.0, h / 2.0, 0.0, 0.02);
            let a_cote = t.width / 2.0 + frame_width(cadre).max(0.1) + 0.2;
            m.forme(&cartel, au_mur(a_cote, 1.45, 0.0), CARTEL, Motif::Uni, 0.7, 0.0);
            devants.push(au_mur(a_cote, 1.45, 0.0215));
        }
        for s in &scene.statues {
            m.socles.push(Place([s.x, s.plinth, s.z], s.rotation));
            if s.plinth > 0.01 {
                let demi = (s.radius * 0.62).max(0.2);
                let mut socle = Shape::default();
                socle.cuboid(-demi, demi, 0.0, s.plinth, -demi, demi);
                m.forme(&socle, Place([s.x, 0.0, s.z], s.rotation), SOCLE, Motif::Uni, 0.6, 0.0);
            }
        }
        m.objets = debut..m.indices.len() as u32;
        for t in &scene.tableaux {
            let (p, angle) = on_wall(&scene.rooms[t.room], t.side, t.position, t.center, CANVAS_Z + 0.002);
            let toile = m.toile(t.width, t.height, Place(p, angle));
            m.toiles.push(toile);
        }
        for place in devants {
            let cartel = m.toile(CARTEL_LARGEUR, CARTEL_HAUTEUR, place);
            m.cartels.push(cartel);
        }
        m
    }

    fn salle<T, D: Deref<Target = [Door]>>(&mut self, room: &Room<T, D>, banc: &[Block]) {
        for b in room_blocks(room).iter().chain(banc) {
            let [sx, sy, sz] = b.size.map(|s| s / 2.0);
            let motif = if b.color == FLOOR && b.center[1] < 0.0 {
                Motif::Parquet
            } else if b.color == CEILING || (b.size[1] >= 0.5 && b.size[0].min(b.size[2]) <= 0.6) {
                Motif::Platre
            } else {
                Motif::Uni
            };
            let rugosite = match motif {
                Motif::Parquet => 0.42,
                Motif::Platre => 0.9,
                _ => 0.55,
            };
            let mut forme = Shape::default();
            forme.cuboid(-sx, sx, -sy, sy, -sz, sz);
            self.forme(&forme, Place(b.center, 0.0), b.color, motif, rugosite, 0.0);
        }
        let puissance = lamp_intensity(room);
        self.lampes.extend(lamps(room).into_iter().map(|position| Lampe { position, puissance }));
    }

    /// Ajoute une forme à sa place.
    fn forme(&mut self, forme: &Shape, place: Place, [r, g, b]: [u8; 3], motif: Motif, rugosite: f32, metal: f32) {
        let base = self.sommets.len() as u32;
        let octet = |v: f32| (v.clamp(0.0, 1.0) * 255.0).round() as u8;
        let matiere = [motif as u8, octet(rugosite), octet(metal), 0];
        for (p, n) in forme.positions.chunks_exact(3).zip(forme.normals.chunks_exact(3)) {
            let [x, y, z] = place.tourne([p[0], p[1], p[2]]);
            let Place([px, py, pz], _) = place;
            self.sommets.push(Sommet {
                position: [px + x, py + y, pz + z],
                normale: place.tourne([n[0], n[1], n[2]]),
                couleur: [r, g, b, 255],
                matiere,
                uv: [0.0, 0.0],
            });
        }
        self.indices.extend(forme.indices.iter().map(|i| base + i));
    }

    /// Un rectangle qui montre une image.
    fn toile(&mut self, w: f32, h: f32, place: Place) -> Range<u32> {
        let (sommet, debut) = (self.sommets.len(), self.indices.len() as u32);
        let mut forme = Shape::default();
        forme.rect(-w / 2.0, w / 2.0, -h / 2.0, h / 2.0, 0.0);
        self.forme(&forme, place, [255; 3], Motif::Toile, 0.7, 0.0);
        for (s, p) in self.sommets[sommet..].iter_mut().zip(forme.positions.chunks_exact(3)) {
            s.uv = [p[0] / w + 0.5, 0.5 - p[1] / h];
        }
        debut..self.indices.len() as u32
    }

    /// Les triangles de la sculpture `i`, posée sur son socle ; `None` si elle n'est pas du musée.
    pub fn sculpture(&self, i: usize, volume: &Volume) -> Option<(Vec<Sommet>, Vec<u32>)> {
        let mut m = Modele::default();
        let Matiere { couleur, rugosite, metal } = volume.matiere;
        m.forme(&volume.forme, *self.socles.get(i)?, couleur, Motif::Uni, rugosite, metal);
        Some((m.sommets, m.indices))
    }

    /// Les triangles des salles, de la plus proche d'`oeil` à la plus lointaine.
    pub fn salles_proches(&self, oeil: [f32; 3]) -> Vec<Range<u32>> {
        let distance = |c: &[f32; 3]| (0..3).map(|i| (c[i] - oeil[i]).powi(2)).sum::<f32>();
        let mut salles: Vec<_> = self.salles.iter().map(|(c, r)| (distance(c), r.clone())).collect();
        salles.sort_by(|a, b| a.0.total_cmp(&b.0));
        salles.into_iter().map(|(_, r)| r).collect()
    }

    /// Les `combien` lampes les plus proches d'un point.
    pub fn lampes_proches(&self, oeil: [f32; 3], combien: usize) -> Vec<Lampe> {
        let distance = |l: &Lampe| (0..3).map(|i| (l.position[i] - oeil[i]).powi(2)).sum::<f32>();
        let mut proches = self.lampes.clone();
        proches.sort_by(|a, b| distance(a).total_cmp(&distance(b)));
        proches.truncate(combien);
        proches
    }
}

impl Place {
    /// `v`, tourné autour de la verticale : +z va vers la salle.
    fn tourne(self, [x, y, z]: [f32; 3]) -> [f32; 3] {
        let (sin, cos) = self.1.sin_cos();
        [x * cos + z * sin, y, z * cos - x * sin]
    }
}
