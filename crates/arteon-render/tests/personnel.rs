//! Le musée personnel : un hall vide, où l'application accroche les œuvres préférées du visiteur.

use arteon_render::{Decor, Modele};
use arteon_scene::{Focus, Invitee, Mode, Moves, Musee, Screen, Visitor};

/// Le hall de `ios/ARTEON.swiftpm/PersonalMuseum.swift`.
fn hall() -> Musee {
    let swift = include_str!("../../../ios/ARTEON.swiftpm/PersonalMuseum.swift");
    let json = swift.split("\"\"\"").nth(1).expect("le hall est entre trois guillemets");
    serde_json::from_str(json).expect("le hall est un musée")
}

fn invitee(i: usize) -> Invitee {
    let vide = String::new;
    Invitee { slug: format!("favori-{i}"), titre: vide(), artiste: vide(), annee: vide(), image: vide(), proportions: [0.6, 1.0, 1.9][i % 3] }
}

#[test]
fn an_empty_hall_can_be_visited_then_filled() {
    let vide = hall();
    let scene = vide.scene();
    assert!(!Modele::new(&scene, &Decor { cadres: Vec::new() }).indices.is_empty());
    // Avant l'arrivée des œuvres, le visiteur est dans le hall, et rien ne casse.
    let mut visiteur = Visitor::new(&scene);
    for jump in [0, 1, -1, 0] {
        let pose = visiteur.advance(&scene, Moves { jump, ..Default::default() }, 0.05, Screen::PLAN);
        assert!(pose.eye.iter().chain(&pose.look).all(|v| v.is_finite()), "{pose:?}");
        assert!(pose.eye[0].abs() < 6.0 && pose.eye[2].abs() < 6.0 && pose.focus.is_none(), "{pose:?}");
    }
    for combien in [1, 12, 13, 60] {
        let mut musee = hall();
        assert!(musee.agrandir((0..combien).map(invitee).collect(), |n| n.to_string()), "{combien}");
        let scene = musee.scene();
        assert_eq!(musee.salles.len(), 1 + combien.div_ceil(12));
        assert!((0..combien).all(|i| scene.time_of(Focus::Art(i)).is_some()), "la visite passe devant chaque œuvre");
        let mut libre = Visitor::new(&scene);
        let pose = libre.advance(&scene, Moves { mode: Mode::Free, go_to: Some(Focus::Art(combien - 1)), ..Default::default() }, 0.05, Screen::PLAN);
        assert_eq!(pose.focus, Some(Focus::Art(combien - 1)));
    }
}
