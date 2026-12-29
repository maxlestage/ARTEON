//! Le regard du visiteur : d'un point de la salle à l'image, sur un écran ou dans un casque.

use arteon_scene::{HALF_FOV_TAN, Pose};

/// Le plus près et le plus loin de ce qui se voit, en mètres.
const PRES: f32 = 0.05;
const LOIN: f32 = 200.0;

/// L'œil du visiteur et le point qu'il regarde.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Regard {
    pub oeil: [f32; 3],
    pub vers: [f32; 3],
}

impl From<Pose> for Regard {
    fn from(pose: Pose) -> Regard {
        Regard { oeil: pose.eye, vers: pose.look }
    }
}

impl Regard {
    /// La matrice, colonne par colonne, qui place un point de la salle dans l'image (profondeur de 0
    /// à 1), pour un écran de proportions `aspect` (largeur / hauteur).
    pub fn matrice(&self, aspect: f32) -> [[f32; 4]; 4] {
        // La base de la caméra : à droite, en haut, et en arrière.
        let arriere = norme(moins(self.oeil, self.vers), [0.0, 0.0, 1.0]);
        let droite = norme(croix([0.0, 1.0, 0.0], arriere), [1.0, 0.0, 0.0]);
        let haut = croix(arriere, droite);
        let (sx, sy) = (1.0 / (HALF_FOV_TAN * aspect.max(0.01)), 1.0 / HALF_FOV_TAN);
        let (a, b) = (LOIN / (PRES - LOIN), PRES * LOIN / (PRES - LOIN));
        let colonne = |i: usize| [droite[i] * sx, haut[i] * sy, arriere[i] * a, -arriere[i]];
        let e = self.oeil;
        let z = scalaire(arriere, e);
        let origine = [-scalaire(droite, e) * sx, -scalaire(haut, e) * sy, -z * a + b, z];
        [colonne(0), colonne(1), colonne(2), origine]
    }
}

/// Ce que voit un œil : sa place, la matrice qui met la salle dans son image (profondeur de 0 à 1), et où
/// est cette image sur l'écran (x, y depuis le haut, largeur, hauteur, en pixels).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Oeil {
    pub place: [f32; 3],
    pub matrice: [[f32; 4]; 4],
    pub fenetre: [u32; 4],
}

/// Où est posé l'espace du casque dans le musée : le point du sol où il commence, et le cap de qui
/// regarde droit devant (vers sin, cos).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Ancrage {
    pub x: f32,
    pub z: f32,
    pub cap: f32,
}

type Matrice = [[f32; 4]; 4];

impl Ancrage {
    /// La matrice qui mène de l'espace du casque (devant : -z) au musée.
    fn matrice(self) -> Matrice {
        let (s, c) = self.cap.sin_cos();
        [[-c, 0.0, s, 0.0], [0.0, 1.0, 0.0, 0.0], [-s, 0.0, -c, 0.0], [self.x, 0.0, self.z, 1.0]]
    }

    /// Son inverse : du musée à l'espace du casque.
    fn inverse(self) -> Matrice {
        let (s, c) = self.cap.sin_cos();
        [[-c, 0.0, -s, 0.0], [0.0, 1.0, 0.0, 0.0], [s, 0.0, -c, 0.0], [self.x * c - self.z * s, 0.0, self.x * s + self.z * c, 1.0]]
    }

    /// Un œil du casque, d'après ce qu'en dit WebXR : `projection` (profondeur de -1 à 1) et `pose`, la
    /// matrice qui mène de l'œil à l'espace du casque.
    pub fn oeil(self, projection: &Matrice, pose: &Matrice, fenetre: [u32; 4]) -> Oeil {
        // De la profondeur d'OpenGL (-1 à 1) à celle de wgpu (0 à 1).
        const PROFONDEUR: Matrice = [[1.0, 0.0, 0.0, 0.0], [0.0, 1.0, 0.0, 0.0], [0.0, 0.0, 0.5, 0.0], [0.0, 0.0, 0.5, 1.0]];
        let place = fois(&self.matrice(), pose)[3];
        let vue = fois(&rigide(pose), &self.inverse());
        Oeil { place: [place[0], place[1], place[2]], matrice: fois(&fois(&PROFONDEUR, projection), &vue), fenetre }
    }

    /// Le cap, dans le musée, de qui regarde comme `pose` ; celui de l'ancrage s'il regarde droit en l'air.
    pub fn cap(self, pose: &Matrice) -> f32 {
        let devant = fois(&self.matrice(), pose)[2].map(|v| -v);
        if devant[0].hypot(devant[2]) < 1e-3 { self.cap } else { devant[0].atan2(devant[2]) }
    }
}

/// Le produit de deux matrices, colonne par colonne.
fn fois(a: &Matrice, b: &Matrice) -> Matrice {
    std::array::from_fn(|c| std::array::from_fn(|l| (0..4).map(|k| a[k][l] * b[c][k]).sum()))
}

/// L'inverse d'une matrice qui ne fait que tourner et déplacer.
fn rigide(m: &Matrice) -> Matrice {
    let axe = |i: usize| [m[i][0], m[i][1], m[i][2]];
    let t = [m[3][0], m[3][1], m[3][2]];
    let [a, b, c] = [axe(0), axe(1), axe(2)];
    [
        [a[0], b[0], c[0], 0.0],
        [a[1], b[1], c[1], 0.0],
        [a[2], b[2], c[2], 0.0],
        [-scalaire(a, t), -scalaire(b, t), -scalaire(c, t), 1.0],
    ]
}

fn moins(a: [f32; 3], b: [f32; 3]) -> [f32; 3] {
    [a[0] - b[0], a[1] - b[1], a[2] - b[2]]
}

fn scalaire(a: [f32; 3], b: [f32; 3]) -> f32 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}

fn croix(a: [f32; 3], b: [f32; 3]) -> [f32; 3] {
    [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]
}

/// `v` ramené à une longueur de 1, ou `sinon` s'il est nul (regarder droit en l'air, ou nulle part).
fn norme(v: [f32; 3], sinon: [f32; 3]) -> [f32; 3] {
    let n = scalaire(v, v).sqrt();
    if n < 1e-6 { sinon } else { v.map(|c| c / n) }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn image(regard: Regard, aspect: f32, p: [f32; 3]) -> [f32; 3] {
        let m = regard.matrice(aspect);
        let c: [f32; 4] = std::array::from_fn(|i| m[0][i] * p[0] + m[1][i] * p[1] + m[2][i] * p[2] + m[3][i]);
        [c[0] / c[3], c[1] / c[3], c[2] / c[3]]
    }

    #[test]
    fn the_point_looked_at_is_in_the_middle() {
        for vers in [[0.0, 1.6, -5.0], [4.0, 1.0, 2.0], [-3.0, 2.5, 0.1]] {
            let [x, y, z] = image(Regard { oeil: [1.0, 1.65, 2.0], vers }, 1.6, vers);
            assert!(x.abs() < 1e-5 && y.abs() < 1e-5 && (0.0..1.0).contains(&z), "{x} {y} {z}");
        }
    }

    #[test]
    fn a_headset_sees_like_a_screen() {
        // Le même œil, une fois sur l'écran et une fois dans le casque : la même image.
        let pose = [[1.0, 0.0, 0.0, 0.0], [0.0, 1.0, 0.0, 0.0], [0.0, 0.0, 1.0, 0.0], [0.0, 1.65, 0.0, 1.0]];
        let sy = 1.0 / HALF_FOV_TAN;
        let (a, b) = ((LOIN + PRES) / (PRES - LOIN), 2.0 * PRES * LOIN / (PRES - LOIN));
        let projection = [[sy, 0.0, 0.0, 0.0], [0.0, sy, 0.0, 0.0], [0.0, 0.0, a, -1.0], [0.0, 0.0, b, 0.0]];
        for cap in [0.0f32, 0.7, 2.0, -2.5] {
            let ancrage = Ancrage { x: 3.0, z: -2.0, cap };
            let oeil = ancrage.oeil(&projection, &pose, [0; 4]);
            let regard = Regard { oeil: [3.0, 1.65, -2.0], vers: [3.0 + cap.sin(), 1.65, -2.0 + cap.cos()] };
            assert!(oeil.place.iter().zip(regard.oeil).all(|(a, b)| (a - b).abs() < 1e-5), "{:?}", oeil.place);
            for (c, attendue) in oeil.matrice.iter().zip(regard.matrice(1.0)) {
                assert!(c.iter().zip(attendue).all(|(a, b)| (a - b).abs() < 1e-3), "{cap} : {c:?} au lieu de {attendue:?}");
            }
            assert!((ancrage.cap(&pose) - cap).abs() < 1e-5);
            // La tête tournée d'un quart de tour vers la gauche regarde à gauche.
            let gauche = [[0.0, 0.0, -1.0, 0.0], [0.0, 1.0, 0.0, 0.0], [1.0, 0.0, 0.0, 0.0], [0.0, 1.65, 0.0, 1.0]];
            let tourne = (ancrage.cap(&gauche) - cap + std::f32::consts::PI).rem_euclid(std::f32::consts::TAU) - std::f32::consts::PI;
            assert!((tourne - std::f32::consts::FRAC_PI_2).abs() < 1e-4, "{tourne}");
        }
    }

    #[test]
    fn right_is_right_and_up_is_up() {
        // Le visiteur regarde le nord (-z) : l'est (+x) est à sa droite.
        let nord = Regard { oeil: [0.0, 1.65, 0.0], vers: [0.0, 1.65, -5.0] };
        assert!(image(nord, 1.0, [1.0, 1.65, -5.0])[0] > 0.0);
        assert!(image(nord, 1.0, [0.0, 2.65, -5.0])[1] > 0.0);
        // Le bord de l'image est à la moitié du champ de vision.
        let bord = image(nord, 2.0, [10.0 * HALF_FOV_TAN, 1.65 + 5.0 * HALF_FOV_TAN, -5.0]);
        assert!((bord[0] - 1.0).abs() < 1e-4 && (bord[1] - 1.0).abs() < 1e-4, "{bord:?}");
        // Plus loin, plus profond.
        assert!(image(nord, 1.0, [0.0, 1.0, -9.0])[2] > image(nord, 1.0, [0.0, 1.0, -2.0])[2]);
    }
}
