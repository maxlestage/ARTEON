//! Le regard du visiteur : d'un point de la salle à l'image.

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
