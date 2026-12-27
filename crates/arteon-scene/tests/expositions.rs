//! Les musées de toutes les expositions du dépôt : on y entre, et on en fait le tour.

use std::path::Path;

use arteon_catalogue::{Mesures, lire, musee, plan};
use arteon_core::plan::overlap;
use arteon_scene::{Focus, Invitee, Scene, Screen, entrance, obstacles, passages, room_at, room_blocks, route};

#[test]
fn every_museum_can_be_walked_through() {
    let dossier = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../expositions");
    for lue in lire(&dossier).unwrap_or_else(|e| panic!("{e}")) {
        let slug = lue.slug;
        let (rooms, _) = plan(&lue.file).unwrap_or_else(|e| panic!("{slug} : {e}"));
        let (start, x, z, side) = entrance(&rooms).unwrap_or_else(|| panic!("{slug} : le musée n'a pas d'entrée"));
        let (ix, iz) = side.inward();
        assert_eq!(room_at(&rooms, x + ix, z + iz), Some(start), "{slug}");
        for (i, room) in rooms.iter().enumerate() {
            assert!(route(&rooms, start, i).is_some(), "{slug} : « {} » est inaccessible", room.name);
            assert!(room_blocks(room).iter().all(|b| b.size.iter().all(|s| *s > 0.0)), "{slug} : un pavé vide");
        }
        // Le milieu d'une porte n'est dans aucun mur.
        let walls = obstacles(&rooms, &[]);
        for p in passages(&rooms) {
            let walled = walls.iter().any(|&(x0, x1, z0, z1)| {
                p.x > x0 + 0.01 && p.x < x1 - 0.01 && p.z > z0 + 0.01 && p.z < z1 - 0.01
            });
            assert!(!walled, "{slug} : la porte en ({}, {}) est murée", p.x, p.z);
        }
    }
}

/// Sans une œuvre, la visite fait le tour des salles et revient à l'entrée ; le visiteur libre, qui
/// marche droit devant lui dans toutes les directions, ne sort jamais du musée.
#[test]
fn the_visitor_stays_inside() {
    let dossier = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../expositions");
    for lue in lire(&dossier).unwrap_or_else(|e| panic!("{e}")) {
        let slug = lue.slug;
        let (rooms, _) = plan(&lue.file).unwrap_or_else(|e| panic!("{slug} : {e}"));
        let scene = Scene::new(&rooms, vec![], vec![]);
        assert_eq!(scene.tour_pose(scene.duration(), Screen::PLAN), scene.tour_pose(0.0, Screen::PLAN), "{slug}");
        let start = scene.stops[0].eye;
        for direction in 0..24 {
            let (dx, dz) = (direction as f32 * std::f32::consts::TAU / 24.0).sin_cos();
            let mut at = (start[0], start[2]);
            for _ in 0..1500 {
                at = scene.step(at, (at.0 + dx * 0.05, at.1 + dz * 0.05));
                assert!(room_at(&rooms, at.0, at.1).is_some(), "{slug} : {at:?} hors du musée");
            }
        }
    }
}

/// Chaque musée peut s'agrandir d'une aile : ses galeries ne recouvrent rien, on y entre par une porte, et
/// la visite s'arrête devant chaque œuvre ajoutée.
#[test]
fn every_museum_takes_a_wing() {
    let dossier = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../expositions");
    // Les tailles ne comptent pas ici : des images carrées, des statues d'un mètre.
    let mesures = Mesures { hauteur: &|_, _| Ok(1.0), emprise: &|_, _| Ok(0.3) };
    for lue in lire(&dossier).unwrap_or_else(|e| panic!("{e}")) {
        let slug = &lue.slug;
        let mut grand = musee(&lue, &mesures).unwrap_or_else(|e| panic!("{slug} : {e}"));
        let avant = (grand.salles.len(), grand.oeuvres.len());
        assert!(!grand.agrandir(vec![], |n| n.to_string()), "{slug}");
        let invitees = (0..30).map(|i| Invitee {
            slug: format!("essai-{i}"),
            titre: format!("Œuvre {i}"),
            artiste: String::new(),
            annee: String::new(),
            image: String::new(),
            proportions: [1.4, 0.7, 1.0][i % 3],
        });
        let petite = grand.clone().into_scene();
        assert!(grand.agrandir(invitees.collect(), |n| format!("Aile {n}")), "{slug} : aucun mur libre");
        assert_eq!((grand.salles.len(), grand.oeuvres.len()), (avant.0 + 3, avant.1 + 30), "{slug}");
        assert_eq!(grand.salles.last().unwrap().name, "Aile 3");
        for (i, a) in grand.salles.iter().enumerate().skip(avant.0) {
            assert!(grand.salles.iter().enumerate().all(|(k, b)| i == k || !overlap(a, b)), "{slug} : la salle {i} en recouvre une autre");
        }
        let start = entrance(&grand.salles).unwrap().0;
        assert!((avant.0..avant.0 + 3).all(|r| route(&grand.salles, start, r).is_some()), "{slug} : aile inaccessible");
        let scene = grand.scene();
        // L'aile arrive pendant la visite : jusqu'à la dernière œuvre du musée, rien ne bouge pour le visiteur.
        let derniere = petite.stops.iter().rev().find_map(|s| s.focus).unwrap();
        let fin = petite.time_of(derniere).unwrap();
        for k in 0..400 {
            let t = fin * k as f32 / 400.0;
            let (a, b) = (petite.tour_pose(t, Screen::PLAN), scene.tour_pose(t, Screen::PLAN));
            assert_eq!(a.focus, b.focus, "{slug} à {t} s");
            assert!((0..3).all(|c| (a.eye[c] - b.eye[c]).abs() < 0.02), "{slug} à {t} s : {:?} puis {:?}", a.eye, b.eye);
        }
        for i in avant.1..avant.1 + 30 {
            assert!(scene.stops.iter().any(|s| s.focus == Some(Focus::Art(i))), "{slug} : la visite oublie l'œuvre {i}");
        }
    }
}
