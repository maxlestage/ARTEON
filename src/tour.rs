//! La visite guidée d'une exposition du site : celle d'`arteon-scene`, cadrée dans la part de l'image
//! que l'interface laisse libre.

use arteon_scene::Screen;

use crate::artworks::Exhibition;
use crate::museum::scene;

pub use arteon_scene::{EYE, Focus, HALF_FOV_TAN, Pose, Stop, distance_for, heading};

thread_local! {
    /// La part de l'image cachée en haut et en bas par l'interface (la barre de visite, le
    /// cartel) : le tableau regardé est cadré dans ce qui reste.
    static INSETS: std::cell::Cell<(f32, f32)> = const { std::cell::Cell::new((0.0, 0.0)) };
}

/// Dit à la visite quelle part de l'image l'interface couvre, en haut et en bas (de 0 à 1) :
/// les tableaux se cadrent entre les deux, sans passer sous le cartel.
pub fn set_insets(top: f32, bottom: f32) {
    INSETS.with(|i| i.set((top.clamp(0.0, 0.45), bottom.clamp(0.0, 0.45))));
}

/// Le parcours de `ex`.
pub fn stops(ex: &Exhibition) -> &'static [Stop] {
    &scene(ex).stops
}

/// La durée d'un tour complet, en secondes.
pub fn tour_duration(ex: &Exhibition) -> f32 {
    scene(ex).duration()
}

/// Ce que voit le visiteur au temps `t` de la visite (en boucle), sur un écran de
/// proportions `aspect` (largeur / hauteur).
pub fn tour_pose(ex: &Exhibition, t: f32, aspect: f32) -> Pose {
    scene(ex).tour_pose(t, screen(aspect))
}

/// L'écran de proportions `aspect`, avec ce que l'interface en couvre.
pub fn screen(aspect: f32) -> Screen {
    let (top, bottom) = INSETS.with(std::cell::Cell::get);
    Screen { aspect, top, bottom }
}

/// Le moment où l'on arrive devant l'œuvre suivante (`step` > 0) ou précédente
/// (`step` < 0), à partir du temps `t`.
pub fn jump_time(ex: &Exhibition, t: f32, step: i32) -> f32 {
    scene(ex).jump_time(t, step)
}

/// Le moment de la visite où l'on arrive devant `focus`.
pub fn time_of(ex: &Exhibition, focus: Focus) -> Option<f32> {
    scene(ex).time_of(focus)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::artworks::EXHIBITIONS;
    use crate::museum;

    /// Un téléphone en portrait, un écran carré, un écran large.
    const ASPECTS: [f32; 3] = [0.46, 1.0, 16.0 / 9.0];

    #[test]
    fn the_tour_starts_at_the_entrance_and_loops() {
        for ex in EXHIBITIONS {
            assert_eq!(tour_pose(ex, 0.0, 1.5).eye, stops(ex)[0].eye);
            assert_eq!(tour_pose(ex, tour_duration(ex), 1.5).eye, stops(ex)[0].eye);
        }
    }

    #[test]
    fn the_tour_visits_every_work() {
        for ex in EXHIBITIONS {
            for i in 0..ex.artworks.len() {
                assert!(
                    time_of(ex, Focus::Art(i)).is_some(),
                    "{} : {}",
                    ex.slug,
                    ex.artworks[i].title
                );
            }
            for i in 0..ex.sculptures.len() {
                assert!(
                    time_of(ex, Focus::Sculpture(i)).is_some(),
                    "{} : {}",
                    ex.slug,
                    ex.sculptures[i].title
                );
            }
        }
    }

    /// « Suivante » et « précédente » passent d'une œuvre à l'autre, dans l'ordre de la
    /// visite, en boucle.
    #[test]
    fn next_and_previous_go_from_work_to_work() {
        for ex in EXHIBITIONS {
            let order: Vec<Option<Focus>> = stops(ex)
                .iter()
                .filter(|s| s.focus.is_some())
                .map(|s| s.focus)
                .collect();
            let mut t = 0.0;
            for expected in order.iter().chain(order.iter().take(1)) {
                t = jump_time(ex, t, 1);
                assert_eq!(tour_pose(ex, t + 0.01, 1.5).focus, *expected, "{}", ex.slug);
            }
            let back = jump_time(ex, t, -1);
            assert_eq!(
                tour_pose(ex, back + 0.01, 1.5).focus,
                *order.last().unwrap(),
                "{}",
                ex.slug
            );
        }
    }

    /// Le visiteur reste toujours dans une salle, ne traverse jamais un mur ni un socle, et
    /// regarde à peu près à l'horizontale, sur tous les écrans.
    #[test]
    fn the_visitor_never_goes_through_walls() {
        crate::artworks::on_every_exhibition(never_through_walls);
    }

    fn never_through_walls(ex: &Exhibition) {
        let walls = &museum::scene(ex).walls;
        for aspect in ASPECTS {
            let mut t = 0.0;
            while t < tour_duration(ex) {
                let Pose { eye, look, .. } = tour_pose(ex, t, aspect);
                let [x, y, z] = eye;
                assert!(
                    museum::room_at(ex, x, z).is_some(),
                    "{} t = {t} : ({x}, {z}) hors du musée",
                    ex.slug
                );
                assert!(y > 0.5 && y < 3.0, "{} t = {t}", ex.slug);
                let hit = walls.iter().find(|&&(x0, x1, z0, z1)| {
                    x > x0 + 0.05 && x < x1 - 0.05 && z > z0 + 0.05 && z < z1 - 0.05
                });
                assert!(
                    hit.is_none(),
                    "{} t = {t} : ({x:.2}, {z:.2}) dans un obstacle {hit:?}",
                    ex.slug
                );
                let (_, pitch) = heading(eye, look);
                assert!(
                    pitch.to_degrees().abs() < 30.0,
                    "{} t = {t} : inclinaison {:.0}°",
                    ex.slug,
                    pitch.to_degrees()
                );
                t += 0.05;
            }
        }
    }
}
