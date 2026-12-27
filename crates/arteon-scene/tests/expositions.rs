//! Les musées de toutes les expositions du dépôt : on y entre, et on en fait le tour.

use std::path::Path;

use arteon_catalogue::{lire, plan};
use arteon_scene::{entrance, obstacles, passages, room_at, room_blocks, route};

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
