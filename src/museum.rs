//! Le musée d'une exposition du site, avec la géométrie d'`arteon-scene` : ses salles, ses
//! sculptures et ses tableaux, mis en place une fois.

use crate::artworks::{Artwork, Door, Exhibition, Hook, Side};

pub use arteon_scene::{
    BASEBOARD, Block, CEILING, FLOOR, GOLD, Passage, lamp_intensity, lamps, push_out, room_blocks,
};

/// La scène d'une exposition : ses obstacles et sa visite.
pub type Scene = arteon_scene::Scene<'static, &'static str, &'static [Door]>;

/// La scène de `ex`, mise en place une fois pour toutes les expositions.
pub fn scene(ex: &Exhibition) -> &'static Scene {
    static ALL: std::sync::Mutex<Vec<((usize, usize, usize), &'static [Scene])>> = std::sync::Mutex::new(Vec::new());
    &crate::artworks::once_per_exhibition(&ALL, ex, || {
        let tableaux = ex.artworks.iter().map(|a| arteon_scene::Tableau {
            room: a.hook.room,
            side: a.hook.side,
            position: a.hook.position,
            center: a.hook.center,
            width: a.width,
            height: a.height,
        });
        vec![Scene::new(ex.rooms, tableaux.collect(), statues(ex))]
    })[0]
}

/// Les sculptures de l'exposition, telles qu'elles sont posées.
fn statues(ex: &Exhibition) -> Vec<arteon_scene::Statue> {
    ex.sculptures
        .iter()
        .map(|s| arteon_scene::Statue {
            room: s.room,
            x: s.x,
            z: s.z,
            radius: s.radius,
            height: s.height,
            plinth: s.plinth,
            rotation: s.rotation,
        })
        .collect()
}

/// Le banc au centre d'une galerie, s'il y a la place (pas de sculpture tout près).
pub fn bench(ex: &Exhibition, room_index: usize) -> Option<Vec<Block>> {
    arteon_scene::bench(ex.rooms, &scene(ex).statues, room_index)
}

/// Où se trouve un point posé sur le mur d'un tableau : `u` vers la droite du visiteur
/// qui le regarde, `v` vers le haut depuis le centre du tableau, `layer` en avant du mur.
/// Renvoie la position et l'angle (autour de y) qui tourne +z vers la salle.
pub fn on_wall(ex: &Exhibition, hook: Hook, u: f32, v: f32, layer: f32) -> ([f32; 3], f32) {
    arteon_scene::on_wall(&ex.rooms[hook.room], hook.side, hook.position + u, hook.center + v, layer)
}

/// Le centre d'un tableau, sur la face du mur.
pub fn artwork_center(ex: &Exhibition, art: &Artwork) -> [f32; 3] {
    on_wall(ex, art.hook, 0.0, 0.0, 0.0).0
}

/// L'entrée du musée : la première salle (dans l'ordre du fichier) qui a une porte
/// extérieure, et cette porte.
pub fn entrance(ex: &Exhibition) -> Option<(usize, f32, f32, Side)> {
    arteon_scene::entrance(ex.rooms)
}

/// Le plus court chemin (en nombre de portes) de la salle `a` à la salle `b`.
pub fn route(ex: &Exhibition, a: usize, b: usize) -> Option<Vec<Passage>> {
    arteon_scene::route(ex.rooms, a, b)
}

/// La salle qui contient le point (x, z).
pub fn room_at(ex: &Exhibition, x: f32, z: f32) -> Option<usize> {
    arteon_scene::room_at(ex.rooms, x, z)
}
