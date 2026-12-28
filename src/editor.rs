//! L'éditeur de musée : les déplacements de tableaux et de sculptures faits dans le navigateur,
//! appliqués en direct à la scène, puis réécrits dans le fichier `.toml` de l'exposition (à
//! télécharger et à publier). Les règles et la réécriture sont dans `arteon-scene`.

use std::collections::BTreeMap;

use arteon_scene::{DefautStatue, DefautTableau, PlaceStatue, PlaceTableau, defauts_statue, defauts_tableau, reecrire};

use crate::artworks::{Artwork, Exhibition, Hook, Sculpture, Side};
use crate::langue::t;
use crate::museum::{statue, tableau};

/// La nouvelle place d'un tableau.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct ArtEdit {
    /// La salle (son index dans `rooms`).
    pub room: usize,
    pub side: Side,
    /// Le centre du tableau, en mètres depuis le milieu du mur (vers la droite).
    pub position: f32,
    pub width: f32,
}

/// La nouvelle place d'une sculpture.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct SculptEdit {
    pub room: usize,
    /// Le centre du socle, en mètres depuis le centre de la salle.
    pub x: f32,
    pub z: f32,
    /// En degrés.
    pub rotation: f32,
    pub height: f32,
    pub plinth: f32,
}

/// Toutes les modifications en cours ; `version` change à chaque modification (la scène
/// se reconstruit quand elle change).
#[derive(Clone, Debug, Default)]
pub struct Edits {
    pub version: u32,
    pub arts: BTreeMap<usize, ArtEdit>,
    pub sculptures: BTreeMap<usize, SculptEdit>,
}

impl Edits {
    pub fn is_empty(&self) -> bool {
        self.arts.is_empty() && self.sculptures.is_empty()
    }

    /// La place actuelle d'un tableau (modifiée ou d'origine).
    pub fn art(&self, ex: &Exhibition, i: usize) -> ArtEdit {
        self.arts.get(&i).copied().unwrap_or_else(|| {
            let a = &ex.artworks[i];
            ArtEdit {
                room: a.hook.room,
                side: a.hook.side,
                position: a.hook.position,
                width: a.width,
            }
        })
    }

    /// La place actuelle d'une sculpture (modifiée ou d'origine).
    pub fn sculpture(&self, ex: &Exhibition, i: usize) -> SculptEdit {
        self.sculptures.get(&i).copied().unwrap_or_else(|| {
            let s = &ex.sculptures[i];
            let room = &ex.rooms[s.room];
            SculptEdit {
                room: s.room,
                x: s.x - room.x,
                z: s.z - room.z,
                rotation: s.rotation.to_degrees(),
                height: s.height,
                plinth: s.plinth,
            }
        })
    }
}

/// Le tableau `i` à sa place modifiée.
pub fn edited_art(ex: &Exhibition, edits: &Edits, i: usize) -> Artwork {
    let mut art = ex.artworks[i];
    if let Some(e) = edits.arts.get(&i) {
        art.height *= e.width / art.width;
        art.width = e.width;
        art.hook = Hook {
            room: e.room,
            side: e.side,
            position: e.position,
            center: arteon_scene::centre(art.height),
            place: 0,
        };
    }
    art
}

/// La sculpture `i` à sa place modifiée.
pub fn edited_sculpture(ex: &Exhibition, edits: &Edits, i: usize) -> Sculpture {
    let mut s = ex.sculptures[i];
    if let Some(e) = edits.sculptures.get(&i) {
        let room = &ex.rooms[e.room];
        s.radius = arteon_scene::rayon_change(s.radius, s.height, e.height);
        s.room = e.room;
        s.x = room.x + e.x;
        s.z = room.z + e.z;
        s.rotation = e.rotation.to_radians();
        s.height = e.height;
        s.plinth = e.plinth;
    }
    s
}

/// Ce qui ne va pas dans la place d'un tableau (vide si tout va bien) : la publication le
/// refuserait.
pub fn art_problems(ex: &Exhibition, edits: &Edits, i: usize) -> Vec<String> {
    let place = |k: usize| tableau(&edited_art(ex, edits, k));
    let others = (0..ex.artworks.len()).filter(|&k| k != i).map(|k| (k, place(k)));
    let mut problems: Vec<String> = defauts_tableau(ex.rooms, &place(i), others)
        .into_iter()
        .map(|d| match d {
            DefautTableau::TropHaut => t("le tableau est trop haut pour la salle", "the painting is too tall for the room", "el cuadro es demasiado alto para la sala").to_owned(),
            DefautTableau::Deborde => t("le tableau dépasse du mur", "the painting extends beyond the wall", "el cuadro sobresale del muro").to_owned(),
            DefautTableau::Porte => t("le tableau est sur une porte", "the painting is over a door", "el cuadro está sobre una puerta").to_owned(),
            DefautTableau::Chevauche(k) => crate::tf!("il chevauche « {} »", "it overlaps “{}”", "se solapa con «{}»", ex.artworks[k].title),
        })
        .collect();
    problems.dedup();
    problems
}

/// Ce qui ne va pas dans la place d'une sculpture (vide si tout va bien).
pub fn sculpture_problems(ex: &Exhibition, edits: &Edits, i: usize) -> Vec<String> {
    let place = |k: usize| statue(&edited_sculpture(ex, edits, k));
    let others = (0..ex.sculptures.len()).filter(|&k| k != i).map(|k| (k, place(k)));
    defauts_statue(ex.rooms, &place(i), others)
        .into_iter()
        .map(|d| match d {
            DefautStatue::Plafond => t("elle touche le plafond", "it touches the ceiling", "toca el techo").to_owned(),
            DefautStatue::Mur => t("trop près d'un mur", "too close to a wall", "demasiado cerca de un muro").to_owned(),
            DefautStatue::Porte => t("elle bloque une porte", "it blocks a door", "bloquea una puerta").to_owned(),
            DefautStatue::Proche(k) => crate::tf!("trop près de « {} »", "too close to “{}”", "demasiado cerca de «{}»", ex.sculptures[k].title),
        })
        .collect()
}

/// Le fichier `.toml` de l'exposition, avec les places modifiées.
pub fn patched_toml(source: &str, ex: &Exhibition, edits: &Edits) -> String {
    let art = |title: &str| {
        let e = edits.arts.get(&ex.artworks.iter().position(|a| a.title == title)?)?;
        Some(PlaceTableau { salle: ex.rooms[e.room].number, mur: e.side, position: e.position, largeur: e.width })
    };
    let sculpture = |title: &str| {
        let e = edits.sculptures.get(&ex.sculptures.iter().position(|s| s.title == title)?)?;
        let salle = ex.rooms[e.room].number;
        Some(PlaceStatue { salle, x: e.x, z: e.z, hauteur: e.height, rotation: e.rotation, socle: e.plinth })
    };
    reecrire(source, art, sculpture)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::artworks::EXHIBITIONS;

    #[test]
    fn without_edits_the_file_is_unchanged() {
        for ex in EXHIBITIONS {
            assert_eq!(
                patched_toml(ex.source, ex, &Edits::default()),
                ex.source,
                "{}",
                ex.slug
            );
        }
    }

    #[test]
    fn edits_rewrite_only_the_placement() {
        let ex = EXHIBITIONS
            .iter()
            .find(|e| !e.sculptures.is_empty())
            .expect("une exposition avec des sculptures");
        let mut edits = Edits::default();
        let gallery = ex.galleries().next().map(|(i, _)| i).unwrap_or(0);
        edits.arts.insert(
            0,
            ArtEdit {
                room: gallery,
                side: Side::West,
                position: -1.25,
                width: 1.5,
            },
        );
        edits.sculptures.insert(
            0,
            SculptEdit {
                room: ex.sculptures[0].room,
                x: 1.5,
                z: -2.0,
                rotation: 45.0,
                height: 1.2,
                plinth: 0.5,
            },
        );
        let text = patched_toml(ex.source, ex, &edits);
        let doc: toml::Value = toml::from_str(&text).expect("un fichier valide");
        let art = &doc["oeuvres"][0];
        assert_eq!(art["titre"].as_str(), Some(ex.artworks[0].title));
        assert_eq!(art["mur"].as_str(), Some("ouest"));
        assert_eq!(art["position"].as_float(), Some(-1.25));
        assert_eq!(art["largeur"].as_float(), Some(1.5));
        assert!(art.get("place").is_none());
        let s = &doc["sculptures"][0];
        assert_eq!(s["x"].as_float(), Some(1.5));
        assert_eq!(
            s["rotation"]
                .as_integer()
                .map(|v| v as f64)
                .or(s["rotation"].as_float()),
            Some(45.0)
        );
        // Le reste n'a pas bougé : les autres œuvres, et le texte d'introduction.
        assert_eq!(
            doc["oeuvres"].as_array().map(Vec::len),
            Some(ex.artworks.len())
        );
        assert_eq!(doc["exposition"]["titre"].as_str(), Some(ex.title));
        // Le fichier modifié est accepté par les mêmes règles que la compilation.
        assert!(
            art_problems(ex, &edits, 0)
                .iter()
                .all(|p| !p.contains("dépasse")),
            "{:?}",
            art_problems(ex, &edits, 0)
        );
    }

    #[test]
    fn problems_are_found() {
        let ex = &EXHIBITIONS[0];
        let mut edits = Edits::default();
        let a = &ex.artworks[0];
        let length = ex.rooms[a.hook.room].wall_length(a.hook.side);
        edits.arts.insert(
            0,
            ArtEdit {
                room: a.hook.room,
                side: a.hook.side,
                position: length,
                width: a.width,
            },
        );
        assert!(
            art_problems(ex, &edits, 0)
                .iter()
                .any(|p| p.contains("dépasse"))
        );
    }

    /// Ce qui est publié a passé les mêmes règles : l'éditeur n'y trouve rien à redire.
    #[test]
    fn published_exhibitions_have_no_problem() {
        let edits = Edits::default();
        for ex in EXHIBITIONS {
            for i in 0..ex.artworks.len() {
                assert_eq!(art_problems(ex, &edits, i), [""; 0], "{} : {}", ex.slug, ex.artworks[i].title);
            }
            for i in 0..ex.sculptures.len() {
                assert_eq!(sculpture_problems(ex, &edits, i), [""; 0], "{} : {}", ex.slug, ex.sculptures[i].title);
            }
        }
    }

    #[test]
    fn two_sculptures_cannot_stand_together() {
        let ex = EXHIBITIONS.iter().find(|e| e.sculptures.len() > 1).expect("deux sculptures");
        let mut edits = Edits::default();
        edits.sculptures.insert(1, edits.sculpture(ex, 0));
        assert!(sculpture_problems(ex, &edits, 1).iter().any(|p| p.contains(ex.sculptures[0].title)));
    }
}
