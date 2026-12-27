//! Le plan d'un musée : les salles, leurs portes et leurs murs. Les coordonnées sont en mètres :
//! x vers l'est, z vers le sud (le visiteur entre par le sud et avance vers le nord, les z
//! négatifs).

use std::ops::Deref;

/// Un mur d'une salle.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
pub enum Side {
    North,
    South,
    East,
    West,
}

impl Side {
    /// Le mur nommé dans un fichier (`mur = "nord"`).
    pub fn parse(text: &str) -> Option<Side> {
        match text.trim() {
            "nord" | "fond" => Some(Side::North),
            "sud" | "entree" | "entrée" => Some(Side::South),
            "est" | "droite" => Some(Side::East),
            "ouest" | "gauche" => Some(Side::West),
            _ => None,
        }
    }

    /// Le mur d'en face.
    pub fn opposite(self) -> Side {
        match self {
            Side::North => Side::South,
            Side::South => Side::North,
            Side::East => Side::West,
            Side::West => Side::East,
        }
    }

    /// Son nom en français.
    pub fn french(self) -> &'static str {
        match self {
            Side::North => "nord",
            Side::South => "sud",
            Side::East => "est",
            Side::West => "ouest",
        }
    }

    /// L'ordre des murs dans la visite d'une salle (en tournant depuis l'entrée sud).
    pub fn order(self) -> u8 {
        match self {
            Side::West => 0,
            Side::North => 1,
            Side::East => 2,
            Side::South => 3,
        }
    }

    /// La direction vers la droite du visiteur qui regarde ce mur depuis la salle (x, z).
    pub fn right(self) -> (f32, f32) {
        match self {
            Side::West => (0.0, -1.0),
            Side::East => (0.0, 1.0),
            Side::North => (1.0, 0.0),
            Side::South => (-1.0, 0.0),
        }
    }

    /// La direction qui va du mur vers l'intérieur de la salle (x, z).
    pub fn inward(self) -> (f32, f32) {
        match self {
            Side::West => (1.0, 0.0),
            Side::East => (-1.0, 0.0),
            Side::North => (0.0, 1.0),
            Side::South => (0.0, -1.0),
        }
    }

    /// L'angle (autour de y) qui tourne +z vers l'intérieur de la salle.
    pub fn facing(self) -> f32 {
        use std::f32::consts::{FRAC_PI_2, PI};
        match self {
            Side::West => FRAC_PI_2,
            Side::East => -FRAC_PI_2,
            Side::North => 0.0,
            Side::South => PI,
        }
    }

    pub const ALL: [Side; 4] = [Side::West, Side::North, Side::East, Side::South];
}

/// Une porte, sur un mur, à `position` mètres du milieu du mur (vers la droite de qui
/// le regarde depuis la salle).
#[derive(Clone, Copy, Debug)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
pub struct Door {
    pub side: Side,
    pub position: f32,
    pub width: f32,
}

/// Une salle du musée, placée sur le plan.
///
/// Les textes et la liste des portes sont possédés quand le plan vient d'être lu, et des
/// références `'static` dans le site, dont les expositions sont compilées.
#[derive(Clone, Copy, Debug)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
pub struct Room<T = String, D = Vec<Door>> {
    pub name: T,
    pub theme: T,
    /// La couleur des murs.
    pub walls: [u8; 3],
    /// Le centre de la salle.
    pub x: f32,
    pub z: f32,
    /// Sa largeur (est-ouest), sa profondeur (nord-sud) et sa hauteur.
    pub width: f32,
    pub depth: f32,
    pub height: f32,
    /// Un couloir (des murs sombres, un liseré doré, pas d'arrêt de la visite).
    pub corridor: bool,
    /// Son numéro dans le fichier `.toml` (`salle = …`) ; 0 pour un couloir ajouté par
    /// l'enfilade.
    pub number: usize,
    pub doors: D,
}

/// L'épaisseur des murs, posés à l'intérieur de chaque salle contre sa limite.
pub const WALL: f32 = 0.2;
/// La largeur d'une porte, si le fichier n'en dit rien.
pub const DOOR_WIDTH: f32 = 3.0;
/// La hauteur des portes.
pub const DOOR_HEIGHT: f32 = 3.0;

impl<T, D: Deref<Target = [Door]>> Room<T, D> {
    /// La longueur d'un mur.
    pub fn wall_length(&self, side: Side) -> f32 {
        match side {
            Side::North | Side::South => self.width,
            Side::East | Side::West => self.depth,
        }
    }

    /// Le point (x, z) sur la limite de la salle, au mur `side`, à `position` mètres de
    /// son milieu.
    pub fn point_on(&self, side: Side, position: f32) -> (f32, f32) {
        let (rx, rz) = side.right();
        let (cx, cz) = match side {
            Side::North => (self.x, self.z - self.depth / 2.0),
            Side::South => (self.x, self.z + self.depth / 2.0),
            Side::East => (self.x + self.width / 2.0, self.z),
            Side::West => (self.x - self.width / 2.0, self.z),
        };
        (cx + rx * position, cz + rz * position)
    }

    /// Le nombre de places numérotées d'un mur (une tous les 3 m environ).
    pub fn places(&self, side: Side) -> u8 {
        ((self.wall_length(side) / 3.3).floor() as u8).max(1)
    }

    /// La position le long du mur `side` du point (x, z) qui est sur sa limite.
    pub fn position_of(&self, side: Side, x: f32, z: f32) -> f32 {
        let (cx, cz) = self.point_on(side, 0.0);
        let (rx, rz) = side.right();
        (x - cx) * rx + (z - cz) * rz
    }

    /// La position (le long du mur) de la place `place` (1 à `places`), de gauche à droite.
    pub fn place_position(&self, side: Side, place: u8) -> f32 {
        let n = f32::from(self.places(side));
        let l = self.wall_length(side);
        -l / 2.0 + l * (f32::from(place) - 0.5) / n
    }

    /// Les intervalles (le long du mur) occupés par les portes du mur `side`.
    pub fn door_spans(&self, side: Side) -> Vec<(f32, f32)> {
        self.doors
            .iter()
            .filter(|d| d.side == side)
            .map(|d| (d.position - d.width / 2.0, d.position + d.width / 2.0))
            .collect()
    }

    fn rect(&self) -> (f32, f32, f32, f32) {
        (
            self.x - self.width / 2.0,
            self.x + self.width / 2.0,
            self.z - self.depth / 2.0,
            self.z + self.depth / 2.0,
        )
    }

    /// Le point (x, z) est-il dans la salle, à plus de `margin` de ses limites ?
    pub fn contains(&self, x: f32, z: f32, margin: f32) -> bool {
        (x - self.x).abs() <= self.width / 2.0 - margin
            && (z - self.z).abs() <= self.depth / 2.0 - margin
    }

    /// La hauteur des portes de la salle.
    pub fn door_height(&self) -> f32 {
        DOOR_HEIGHT.min(self.height - 0.3)
    }
}

/// Deux salles se chevauchent-elles (plus que leur limite commune) ?
pub fn overlap(a: &Room, b: &Room) -> bool {
    let (ax0, ax1, az0, az1) = a.rect();
    let (bx0, bx1, bz0, bz1) = b.rect();
    ax0 < bx1 - 0.05 && bx0 < ax1 - 0.05 && az0 < bz1 - 0.05 && bz0 < az1 - 0.05
}

/// La salle (autre que `except`) dont la limite opposée passe par le point (x, z) d'une
/// porte du mur `side` : celle où mène la porte. Renvoie son index.
fn room_behind(rooms: &[Room], except: usize, side: Side, x: f32, z: f32) -> Option<usize> {
    rooms.iter().enumerate().position(|(i, r)| {
        if i == except {
            return false;
        }
        let (x0, x1, z0, z1) = r.rect();
        match side.opposite() {
            Side::North => (z - z0).abs() < 0.05 && x > x0 + 0.5 && x < x1 - 0.5,
            Side::South => (z - z1).abs() < 0.05 && x > x0 + 0.5 && x < x1 - 0.5,
            Side::East => (x - x1).abs() < 0.05 && z > z0 + 0.5 && z < z1 - 0.5,
            Side::West => (x - x0).abs() < 0.05 && z > z0 + 0.5 && z < z1 - 0.5,
        }
    })
}

/// Ajoute à chaque salle les portes qui mènent vers elle depuis ses voisines : une porte
/// se déclare d'un seul côté.
pub fn mirror_doors(rooms: &mut [Room]) {
    let mut added: Vec<(usize, Door)> = Vec::new();
    for (i, room) in rooms.iter().enumerate() {
        for door in &room.doors {
            let (x, z) = room.point_on(door.side, door.position);
            if let Some(j) = room_behind(rooms, i, door.side, x, z) {
                let side = door.side.opposite();
                let position = rooms[j].position_of(side, x, z);
                let exists = rooms[j]
                    .doors
                    .iter()
                    .any(|d| d.side == side && (d.position - position).abs() < 0.3)
                    || added.iter().any(|(k, d)| {
                        *k == j && d.side == side && (d.position - position).abs() < 0.3
                    });
                if !exists {
                    added.push((
                        j,
                        Door {
                            side,
                            position,
                            width: door.width,
                        },
                    ));
                }
            }
        }
    }
    for (j, door) in added {
        rooms[j].doors.push(door);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn salle(x: f32, z: f32, width: f32, depth: f32, doors: Vec<Door>) -> Room {
        Room {
            name: String::new(),
            theme: String::new(),
            walls: [0; 3],
            x,
            z,
            width,
            depth,
            height: 4.0,
            corridor: false,
            number: 1,
            doors,
        }
    }

    #[test]
    fn a_wall_is_measured_from_its_middle() {
        let r = salle(10.0, -4.0, 8.0, 6.0, vec![]);
        for side in Side::ALL {
            for p in [-1.5, 0.0, 2.0] {
                let (x, z) = r.point_on(side, p);
                assert!((r.position_of(side, x, z) - p).abs() < 1e-5, "{side:?}");
                assert!(r.contains(x, z, 0.0) && !r.contains(x, z, 0.1), "{side:?}");
            }
            // Les places vont de gauche à droite, à égale distance des deux bouts.
            let n = r.places(side);
            assert!((r.place_position(side, 1) + r.place_position(side, n)).abs() < 1e-5);
        }
    }

    #[test]
    fn a_door_is_declared_on_one_side_only() {
        let porte = Door { side: Side::North, position: 1.0, width: 2.0 };
        let mut rooms = [salle(0.0, 0.0, 10.0, 10.0, vec![porte]), salle(0.0, -10.0, 10.0, 10.0, vec![])];
        assert!(!overlap(&rooms[0], &rooms[1]));
        mirror_doors(&mut rooms);
        let [d] = rooms[1].doors[..] else { panic!("{:?}", rooms[1].doors) };
        assert_eq!((d.side, d.width), (Side::South, 2.0));
        assert_eq!(rooms[1].point_on(d.side, d.position), rooms[0].point_on(Side::North, 1.0));
        // Une seconde fois n'ajoute rien.
        mirror_doors(&mut rooms);
        assert_eq!((rooms[0].doors.len(), rooms[1].doors.len()), (1, 1));
        assert!(overlap(&rooms[0], &salle(4.0, 4.0, 3.0, 3.0, vec![])));
    }
}
