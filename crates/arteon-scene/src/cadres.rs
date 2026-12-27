//! Les cadres des tableaux : leurs moulures, coupées d'onglet aux angles, en triangles.

/// Le cadre d'un tableau.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
pub enum Frame {
    /// Doré, à moulures classiques.
    Gilded,
    /// Doré, large et sculpté.
    Baroque,
    /// Noir d'ébène, filet doré (les cadres hollandais).
    Ebony,
    /// Bois naturel, simple.
    Wood,
    /// Caisse blanche.
    White,
    /// Baguette noire, fine.
    Black,
    /// Passe-partout et baguette fine (estampes, dessins, miniatures).
    Print,
    /// Sans cadre : la toile seule.
    Bare,
    /// Vitrine murale, fond de velours (les objets).
    Showcase,
}

impl Frame {
    /// Les cadres, sous le nom que leur donnent les fichiers des expositions (`cadre = "dore"`).
    pub const NAMES: [(&'static str, Frame); 9] = [
        ("dore", Frame::Gilded),
        ("baroque", Frame::Baroque),
        ("ebene", Frame::Ebony),
        ("bois", Frame::Wood),
        ("blanc", Frame::White),
        ("noir", Frame::Black),
        ("estampe", Frame::Print),
        ("vitrine", Frame::Showcase),
        ("aucun", Frame::Bare),
    ];

    /// Le cadre d'après son nom.
    pub fn parse(name: &str) -> Option<Frame> {
        Frame::NAMES.iter().find(|(n, _)| *n == name).map(|(_, f)| *f)
    }
}

/// Les sommets, normales et triangles d'un maillage en construction.
#[derive(Clone, Debug, Default)]
pub struct Shape {
    pub positions: Vec<f32>,
    pub normals: Vec<f32>,
    pub indices: Vec<u32>,
}

impl Shape {
    /// Le maillage d'une sculpture, mis à sa hauteur (en mètres), posé sur y = 0 et centré sur
    /// l'origine ; `None` si les octets ne sont pas ceux qu'écrit `arteon_catalogue::Mesh::encode` :
    /// le nombre de sommets et de triangles (u32), la boîte englobante (6 × f32), les positions sur
    /// 16 bits dans cette boîte, les normales sur 8 bits signés, puis les index (16 bits s'il y a moins
    /// de 65 536 sommets, 32 bits sinon).
    pub fn maillage(octets: &[u8], hauteur: f32) -> Option<Shape> {
        let (tete, reste) = octets.split_at_checked(32)?;
        let mot = |i: usize| [tete[i * 4], tete[i * 4 + 1], tete[i * 4 + 2], tete[i * 4 + 3]];
        let (sommets, triangles) = (u32::from_le_bytes(mot(0)) as usize, u32::from_le_bytes(mot(1)) as usize);
        let lo = [2, 3, 4].map(|i| f32::from_le_bytes(mot(i)));
        let hi = [5, 6, 7].map(|i| f32::from_le_bytes(mot(i)));
        let petit = sommets < 65_536;
        let (positions, reste) = reste.split_at_checked(sommets.checked_mul(6)?)?;
        let (normales, reste) = reste.split_at_checked(sommets.checked_mul(3)?)?;
        let index = reste.get(..triangles.checked_mul(if petit { 6 } else { 12 })?)?;
        let positions = positions.chunks_exact(2).enumerate().map(|(i, b)| {
            let q = f32::from(u16::from_le_bytes([b[0], b[1]])) / 65535.0;
            (lo[i % 3] + q * (hi[i % 3] - lo[i % 3])) * hauteur
        });
        let indices: Vec<u32> = if petit {
            index.chunks_exact(2).map(|b| u32::from(u16::from_le_bytes([b[0], b[1]]))).collect()
        } else {
            index.chunks_exact(4).map(|b| u32::from_le_bytes([b[0], b[1], b[2], b[3]])).collect()
        };
        if indices.iter().any(|&i| i as usize >= sommets) {
            return None;
        }
        Some(Shape {
            positions: positions.collect(),
            normals: normales.iter().map(|&n| f32::from(n as i8) / 127.0).collect(),
            indices,
        })
    }

    /// Un rectangle de `x0..x1` × `y0..y1`, à la profondeur `z`, tourné vers +z.
    pub fn rect(&mut self, x0: f32, x1: f32, y0: f32, y1: f32, z: f32) {
        let base = (self.positions.len() / 3) as u32;
        for p in [[x0, y0, z], [x1, y0, z], [x1, y1, z], [x0, y1, z]] {
            self.positions.extend_from_slice(&p);
            self.normals.extend_from_slice(&[0.0, 0.0, 1.0]);
        }
        self.indices
            .extend_from_slice(&[base, base + 1, base + 2, base, base + 2, base + 3]);
    }

    /// Un quadrilatère quelconque, tourné du côté de `outward`.
    pub fn quad(&mut self, mut p: [[f32; 3]; 4], outward: [f32; 3]) {
        let sub = |a: [f32; 3], b: [f32; 3]| [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
        let (u, v) = (sub(p[1], p[0]), sub(p[3], p[0]));
        let mut n = [
            u[1] * v[2] - u[2] * v[1],
            u[2] * v[0] - u[0] * v[2],
            u[0] * v[1] - u[1] * v[0],
        ];
        if n[0] * outward[0] + n[1] * outward[1] + n[2] * outward[2] < 0.0 {
            p.swap(1, 3);
            n = [-n[0], -n[1], -n[2]];
        }
        let len = (n[0] * n[0] + n[1] * n[1] + n[2] * n[2]).sqrt();
        if len < 1e-9 {
            return;
        }
        let n = [n[0] / len, n[1] / len, n[2] / len];
        let base = (self.positions.len() / 3) as u32;
        for q in p {
            self.positions.extend_from_slice(&q);
            self.normals.extend_from_slice(&n);
        }
        self.indices
            .extend_from_slice(&[base, base + 1, base + 2, base, base + 2, base + 3]);
    }

    /// Un pavé de `x0..x1` × `y0..y1` × `z0..z1`, ses six faces vers l'extérieur.
    pub fn cuboid(&mut self, x0: f32, x1: f32, y0: f32, y1: f32, z0: f32, z1: f32) {
        self.quad(
            [[x0, y0, z1], [x1, y0, z1], [x1, y1, z1], [x0, y1, z1]],
            [0.0, 0.0, 1.0],
        );
        self.quad(
            [[x0, y0, z0], [x1, y0, z0], [x1, y1, z0], [x0, y1, z0]],
            [0.0, 0.0, -1.0],
        );
        self.quad(
            [[x0, y1, z0], [x1, y1, z0], [x1, y1, z1], [x0, y1, z1]],
            [0.0, 1.0, 0.0],
        );
        self.quad(
            [[x0, y0, z0], [x1, y0, z0], [x1, y0, z1], [x0, y0, z1]],
            [0.0, -1.0, 0.0],
        );
        self.quad(
            [[x1, y0, z0], [x1, y1, z0], [x1, y1, z1], [x1, y0, z1]],
            [1.0, 0.0, 0.0],
        );
        self.quad(
            [[x0, y0, z0], [x0, y1, z0], [x0, y1, z1], [x0, y0, z1]],
            [-1.0, 0.0, 0.0],
        );
    }
}

/// La profondeur de la toile dans son cadre : la peinture est à `CANVAS_Z` du mur, le
/// cadre monte plus haut tout autour.
pub const CANVAS_Z: f32 = 0.03;

/// Le profil d'une moulure, du bord de la toile vers l'extérieur : des points (d, z, c),
/// d la distance au bord de la toile et z la hauteur au-dessus du mur, en mètres ; le
/// segment qui mène à un point prend la couleur `c` de la palette du cadre.
type Profile = (&'static [(f32, f32, u8)], &'static [[u8; 3]]);

fn profile(frame: Frame) -> Profile {
    const GOLD: [[u8; 3]; 3] = [[198, 156, 74], [146, 104, 44], [228, 192, 108]];
    match frame {
        Frame::Gilded => (
            &[
                (0.0, 0.0, 0),
                (0.0, 0.042, 0),
                (0.012, 0.05, 2),
                (0.022, 0.05, 0),
                (0.045, 0.04, 1),
                (0.07, 0.058, 0),
                (0.085, 0.062, 2),
                (0.1, 0.05, 0),
                (0.1, 0.0, 1),
            ],
            &GOLD,
        ),
        Frame::Baroque => (
            &[
                (0.0, 0.0, 0),
                (0.0, 0.045, 0),
                (0.015, 0.056, 2),
                (0.03, 0.05, 1),
                (0.06, 0.04, 1),
                (0.09, 0.062, 0),
                (0.11, 0.076, 2),
                (0.13, 0.07, 0),
                (0.15, 0.055, 1),
                (0.17, 0.066, 2),
                (0.18, 0.05, 0),
                (0.18, 0.0, 1),
            ],
            &GOLD,
        ),
        Frame::Ebony => (
            &[
                (0.0, 0.0, 0),
                (0.0, 0.04, 1),
                (0.008, 0.046, 1),
                (0.012, 0.046, 0),
                (0.05, 0.062, 0),
                (0.09, 0.062, 0),
                (0.11, 0.05, 0),
                (0.11, 0.0, 0),
            ],
            &[[30, 26, 24], [196, 156, 76]],
        ),
        Frame::Wood => (
            &[
                (0.0, 0.0, 0),
                (0.0, 0.05, 0),
                (0.01, 0.056, 1),
                (0.06, 0.056, 0),
                (0.07, 0.046, 0),
                (0.07, 0.0, 0),
            ],
            &[[112, 76, 46], [146, 104, 66]],
        ),
        Frame::White => (
            &[
                (0.0, 0.0, 0),
                (0.0, 0.062, 0),
                (0.045, 0.062, 0),
                (0.045, 0.0, 0),
            ],
            &[[238, 236, 230]],
        ),
        Frame::Black => (
            &[
                (0.0, 0.0, 0),
                (0.0, 0.056, 0),
                (0.025, 0.056, 0),
                (0.025, 0.0, 0),
            ],
            &[[32, 32, 34]],
        ),
        Frame::Print => (
            &[
                (0.0, 0.0, 0),
                (0.0, 0.034, 0),
                (0.11, 0.034, 0),
                (0.11, 0.05, 1),
                (0.135, 0.05, 1),
                (0.135, 0.0, 1),
            ],
            &[[238, 232, 216], [36, 32, 30]],
        ),
        Frame::Bare => (&[(0.0, 0.0, 0), (0.0, CANVAS_Z, 0)], &[[214, 204, 184]]),
        Frame::Showcase => (
            &[
                (0.0, 0.0, 1),
                (0.0, CANVAS_Z, 1),
                (0.07, CANVAS_Z, 1),
                (0.07, 0.24, 1),
                (0.075, 0.25, 0),
                (0.11, 0.25, 0),
                (0.11, 0.0, 0),
            ],
            &[[196, 186, 166], [48, 42, 56]],
        ),
    }
}

/// La largeur visible d'un cadre, autour de la toile.
pub fn frame_width(frame: Frame) -> f32 {
    profile(frame).0.last().map_or(0.0, |p| p.0)
}

/// Les maillages du cadre d'une toile de `w` × `h`, centrée sur l'origine et tournée
/// vers +z (le mur en z = 0) : les moulures, coupées d'onglet aux angles, un maillage par
/// couleur ; avec `back`, le dos du cadre aussi (pour le chevalet, vu de derrière).
pub fn frame_shapes(frame: Frame, w: f32, h: f32, back: bool) -> Vec<([u8; 3], Shape)> {
    let (points, palette) = profile(frame);
    let mut parts: Vec<Shape> = palette.iter().map(|_| Shape::default()).collect();
    let (a, b) = (w / 2.0, h / 2.0);
    // Une bande de moulure entre deux points du profil, sur les quatre côtés.
    let band = |out: &mut Shape, (d0, z0): (f32, f32), (d1, z1): (f32, f32), up: Option<f32>| {
        let (dd, dz) = (d1 - d0, z1 - z0);
        // La normale de la bande : vers le centre quand elle monte, vers l'avant à plat.
        let (inward, front) = match up {
            Some(f) => (0.0, f),
            None => (dz, dd),
        };
        let (ia, ib, oa, ob) = (a + d0, b + d0, a + d1, b + d1);
        out.quad(
            [[-ia, ib, z0], [ia, ib, z0], [oa, ob, z1], [-oa, ob, z1]],
            [0.0, -inward, front],
        );
        out.quad(
            [[-ia, -ib, z0], [ia, -ib, z0], [oa, -ob, z1], [-oa, -ob, z1]],
            [0.0, inward, front],
        );
        out.quad(
            [[-ia, -ib, z0], [-ia, ib, z0], [-oa, ob, z1], [-oa, -ob, z1]],
            [inward, 0.0, front],
        );
        out.quad(
            [[ia, -ib, z0], [ia, ib, z0], [oa, ob, z1], [oa, -ob, z1]],
            [-inward, 0.0, front],
        );
    };
    for pair in points.windows(2) {
        let (p, q) = (pair[0], pair[1]);
        band(&mut parts[usize::from(q.2)], (p.0, p.1), (q.0, q.1), None);
    }
    if back {
        let outer = points.last().map_or(0.0, |p| p.0);
        band(&mut parts[0], (0.0, 0.0), (outer, 0.0), Some(-1.0));
    }
    palette
        .iter()
        .zip(parts)
        .filter(|(_, b)| !b.indices.is_empty())
        .map(|(rgb, b)| (*rgb, b))
        .collect()
}
