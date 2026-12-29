//! Le visiteur, dans un vrai musée : la visite guidée, la visite libre, et le passage de l'une à l'autre.

use std::path::Path;

use arteon_catalogue::{lire, plan};
use arteon_scene::{EYE, Focus, Mode, Moves, Scene, Screen, Statue, Visitor, room_at};

const DT: f32 = 1.0 / 30.0;

#[test]
fn the_visitor_follows_the_tour_then_walks() {
    let dossier = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../expositions");
    let lue = lire(&dossier).unwrap().into_iter().find(|l| l.slug == "van-gogh").unwrap();
    let (rooms, _) = plan(&lue.file).unwrap();
    let salle = rooms.iter().position(|r| !r.corridor).unwrap();
    let statue = Statue { room: salle, x: rooms[salle].x, z: rooms[salle].z, radius: 0.5, height: 1.0, plinth: 0.9, rotation: 0.0 };
    let scene = Scene::new(&rooms, vec![], vec![statue]);
    let ecran = Screen::PLAN;
    let mut v = Visitor::new(&scene);

    // La visite guidée avance avec le temps, s'arrête quand on la met en pause.
    for _ in 0..60 {
        v.advance(&scene, Moves::default(), DT, ecran);
    }
    assert!((v.t - 2.0).abs() < 1e-3);
    let pose = v.advance(&scene, Moves { paused: true, ..Default::default() }, DT, ecran);
    assert_eq!(pose, scene.tour_pose(v.t, ecran));
    assert!((v.t - 2.0).abs() < 1e-3);

    // Aller devant la sculpture.
    let devant = Moves { paused: true, go_to: Some(Focus::Sculpture(0)), ..Default::default() };
    assert_eq!(v.advance(&scene, devant, DT, ecran).focus, Some(Focus::Sculpture(0)));

    // La visite libre part de là où était la caméra.
    let avant = (v.x, v.z);
    let libre = Moves { mode: Mode::Free, ..Default::default() };
    let pose = v.advance(&scene, libre, DT, ecran);
    assert_eq!((pose.eye[0], pose.eye[1], pose.eye[2]), (avant.0, EYE, avant.1));

    // Il marche, court et tourne sans jamais traverser un mur ni la sculpture.
    for i in 0..6000 {
        let moves = Moves { forward: 1.0, run: i % 2 == 0, turn: 0.013, tilt: 0.1, ..libre };
        let pose = v.advance(&scene, moves, DT, ecran);
        assert!(room_at(&rooms, pose.eye[0], pose.eye[2]).is_some(), "hors du musée : {pose:?}");
        assert!((v.x - statue.x).hypot(v.z - statue.z) > 0.5, "dans la sculpture : {pose:?}");
        assert!(v.pitch >= -0.6);
    }

    // Poussé dans la sculpture, il se retrouve à côté.
    v.advance(&scene, Moves { teleport: Some((statue.x, statue.z)), ..libre }, DT, ecran);
    assert!((v.x - statue.x).hypot(v.z - statue.z) > 0.5);

    // De retour dans la visite guidée, il va à l'arrêt suivant.
    let t = v.t;
    v.advance(&scene, Moves { paused: true, ..Default::default() }, DT, ecran);
    assert_eq!(v.t, scene.jump_time(t, 1));
}

#[test]
fn the_tour_waits_in_front_of_a_work() {
    let lues = arteon_catalogue::lire(std::path::Path::new("../../expositions")).unwrap();
    let lue = lues.iter().find(|l| l.slug == "van-gogh").unwrap();
    let (musee, _) = arteon_catalogue::musee_du_disque(std::path::Path::new("../.."), lue).unwrap();
    let scene = musee.scene();
    let mut v = Visitor::new(&scene);
    let mut avancer = |wait, jump, secondes: f32| {
        let mut pose = v.advance(&scene, Moves { wait, jump, ..Default::default() }, 0.0, Screen::PLAN);
        for _ in 0..(secondes * 20.0) as usize {
            pose = v.advance(&scene, Moves { wait, ..Default::default() }, 0.05, Screen::PLAN);
        }
        pose
    };
    // Quoi qu'il arrive avant, elle finit par s'arrêter devant une œuvre et y reste.
    let premiere = avancer(true, 0, 120.0);
    assert!(premiere.focus.is_some());
    assert_eq!(avancer(true, 0, 300.0), premiere);
    // Passer à la suivante marche toujours ; puis, sans attendre, la visite repart.
    let suivante = avancer(true, 1, 60.0);
    assert!(suivante.focus.is_some() && suivante.focus != premiere.focus);
    assert_ne!(avancer(false, 0, 60.0).focus, suivante.focus);
}
