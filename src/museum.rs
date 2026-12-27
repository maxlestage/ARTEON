//! Le musée d'une exposition du site, avec la géométrie d'`arteon-scene` : ses salles, ses
//! sculptures et ses tableaux.

use crate::artworks::{Artwork, Exhibition, Hook, Side};

pub use arteon_scene::{
    BASEBOARD, Block, CEILING, FLOOR, GOLD, Passage, Rect, lamp_intensity, lamps, push_out, room_blocks,
};

/// Les sculptures de l'exposition, vues de dessus.
fn statues(ex: &Exhibition) -> Vec<arteon_scene::Statue> {
    ex.sculptures.iter().map(|s| arteon_scene::Statue { room: s.room, x: s.x, z: s.z, radius: s.radius }).collect()
}

/// Le banc au centre d'une galerie, s'il y a la place (pas de sculpture tout près).
pub fn bench(ex: &Exhibition, room_index: usize) -> Option<Vec<Block>> {
    arteon_scene::bench(ex.rooms, &statues(ex), room_index)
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

/// Les obstacles du musée : les murs, les bancs et les socles des sculptures.
pub fn obstacles(ex: &Exhibition) -> Vec<Rect> {
    arteon_scene::obstacles(ex.rooms, &statues(ex))
}

/// Les obstacles de `ex`, calculés une fois pour toutes les expositions.
pub fn cached_obstacles(ex: &Exhibition) -> &'static [Rect] {
    static ALL: std::sync::Mutex<Vec<((usize, usize, usize), &'static [Rect])>> = std::sync::Mutex::new(Vec::new());
    crate::artworks::once_per_exhibition(&ALL, ex, || obstacles(ex))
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
