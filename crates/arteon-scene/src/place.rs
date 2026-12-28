//! La place d'une œuvre : les règles que doivent suivre un tableau sur son mur et une sculpture
//! dans sa salle (les mêmes à la publication et dans l'éditeur), et leur nouvelle place réécrite
//! dans le fichier `.toml` de l'exposition.

use std::f32::consts::SQRT_2;
use std::ops::Deref;

use arteon_core::plan::{Door, Room, Side, WALL};

use crate::{Statue, Tableau};

/// Ce qui ne va pas dans la place d'un tableau.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DefautTableau {
    /// Trop haut pour la salle.
    TropHaut,
    /// Il dépasse du mur, avec son cadre et son cartel.
    Deborde,
    /// Il est sur une porte.
    Porte,
    /// Il chevauche un autre tableau (son rang).
    Chevauche(usize),
}

/// Ce qui ne va pas dans la place d'une sculpture.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DefautStatue {
    /// Avec son socle, elle touche le plafond.
    Plafond,
    /// Trop près d'un mur.
    Mur,
    /// Elle bloque une porte.
    Porte,
    /// Trop près d'une autre sculpture (son rang).
    Proche(usize),
}

/// La hauteur du centre d'un tableau haut de `hauteur` mètres.
pub fn centre(hauteur: f32) -> f32 {
    1.8f32.max(0.5 + hauteur / 2.0)
}

/// Le rayon qu'occupe au sol une sculpture, socle compris ; `emprise` est le plus grand côté de sa
/// base, pour une hauteur de 1 mètre.
pub fn rayon(emprise: f32, hauteur: f32) -> f32 {
    emprise * hauteur / 2.0 * SQRT_2 + BORD
}

/// Le bord du socle autour d'une sculpture.
const BORD: f32 = 0.15;

/// Le rayon d'une sculpture dont la hauteur passe d'`avant` à `apres`.
pub fn rayon_change(rayon: f32, avant: f32, apres: f32) -> f32 {
    (rayon - BORD) * apres / avant + BORD
}

/// Ce que prend un tableau sur son mur : son cadre, et son cartel à droite.
fn sur_le_mur(t: &Tableau) -> (f32, f32) {
    (t.position - t.width / 2.0 - 0.1, t.position + t.width / 2.0 + 0.5)
}

/// Ce qui ne va pas dans la place du tableau `t` (vide si tout va bien) ; `autres`, les autres
/// tableaux du musée et leur rang.
pub fn defauts_tableau<T, D: Deref<Target = [Door]>>(
    rooms: &[Room<T, D>],
    t: &Tableau,
    autres: impl IntoIterator<Item = (usize, Tableau)>,
) -> Vec<DefautTableau> {
    let room = &rooms[t.room];
    let (debut, fin) = sur_le_mur(t);
    let demi = room.wall_length(t.side) / 2.0 - WALL;
    let mut defauts = Vec::new();
    if t.center + t.height / 2.0 > room.height - 0.25 {
        defauts.push(DefautTableau::TropHaut);
    }
    if debut < -demi || fin > demi {
        defauts.push(DefautTableau::Deborde);
    }
    if room.door_spans(t.side).iter().any(|&(a, b)| debut < b && a < fin) {
        defauts.push(DefautTableau::Porte);
    }
    defauts.extend(
        autres
            .into_iter()
            .filter(|(_, o)| (o.room, o.side) == (t.room, t.side))
            .filter(|(_, o)| matches!(sur_le_mur(o), (a, b) if debut < b && a < fin))
            .map(|(i, _)| DefautTableau::Chevauche(i)),
    );
    defauts
}

/// Ce qui ne va pas dans la place de la sculpture `s` (vide si tout va bien) ; `autres`, les autres
/// sculptures du musée et leur rang.
pub fn defauts_statue<T, D: Deref<Target = [Door]>>(
    rooms: &[Room<T, D>],
    s: &Statue,
    autres: impl IntoIterator<Item = (usize, Statue)>,
) -> Vec<DefautStatue> {
    let room = &rooms[s.room];
    let distance = |x: f32, z: f32| (x - s.x).hypot(z - s.z);
    let mut defauts = Vec::new();
    if s.plinth + s.height > room.height - 0.2 {
        defauts.push(DefautStatue::Plafond);
    }
    let bord = s.radius + WALL + 0.3;
    if (s.x - room.x).abs() + bord >= room.width / 2.0 || (s.z - room.z).abs() + bord >= room.depth / 2.0 {
        defauts.push(DefautStatue::Mur);
    }
    if room.doors.iter().map(|d| room.point_on(d.side, d.position)).any(|(x, z)| distance(x, z) < s.radius + 1.6) {
        defauts.push(DefautStatue::Porte);
    }
    defauts.extend(
        autres
            .into_iter()
            .filter(|(_, o)| o.room == s.room && distance(o.x, o.z) < o.radius + s.radius + 0.6)
            .map(|(i, _)| DefautStatue::Proche(i)),
    );
    defauts
}

/// La place d'un tableau, telle que le fichier `.toml` l'écrit : le numéro de la salle, le mur, le
/// milieu et la largeur, en mètres.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct PlaceTableau {
    pub salle: usize,
    pub mur: Side,
    pub position: f32,
    pub largeur: f32,
}

/// La place d'une sculpture, telle que le fichier `.toml` l'écrit : `x` et `z` depuis le centre de
/// la salle, la rotation en degrés.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct PlaceStatue {
    pub salle: usize,
    pub x: f32,
    pub z: f32,
    pub hauteur: f32,
    pub rotation: f32,
    pub socle: f32,
}

/// Le fichier `.toml` d'une exposition, avec les nouvelles places (cherchées par le titre de
/// l'œuvre). Tout le reste est gardé tel quel, commentaires compris.
pub fn reecrire(
    source: &str,
    tableau: impl Fn(&str) -> Option<PlaceTableau>,
    statue: impl Fn(&str) -> Option<PlaceStatue>,
) -> String {
    // Découpe en blocs, chacun commençant à une ligne `[[…]]` ou `[…]`.
    let mut debuts = vec![0];
    let mut ici = 0;
    for ligne in source.split_inclusive('\n') {
        if ici > 0 && ligne.trim_start().starts_with('[') {
            debuts.push(ici);
        }
        ici += ligne.len();
    }
    debuts.push(source.len());
    let mut texte = String::with_capacity(source.len() + 256);
    for w in debuts.windows(2) {
        let bloc = &source[w[0]..w[1]];
        let tete = bloc.trim_start();
        let nouveau = if tete.starts_with("[[oeuvres]]") {
            titre(bloc).and_then(|t| tableau(&t)).map(|p| {
                remplacer(bloc, &["salle", "mur", "place", "position", "largeur"], &[
                    format!("salle = {}", p.salle),
                    format!("mur = \"{}\"", p.mur.french()),
                    format!("position = {}", nombre(p.position)),
                    format!("largeur = {}", nombre(p.largeur)),
                ])
            })
        } else if tete.starts_with("[[sculptures]]") {
            titre(bloc).and_then(|t| statue(&t)).map(|p| {
                remplacer(bloc, &["salle", "x", "z", "hauteur", "rotation", "socle"], &[
                    format!("salle = {}", p.salle),
                    format!("x = {}", nombre(p.x)),
                    format!("z = {}", nombre(p.z)),
                    format!("hauteur = {}", nombre(p.hauteur)),
                    format!("rotation = {}", nombre(p.rotation)),
                    format!("socle = {}", nombre(p.socle)),
                ])
            })
        } else {
            None
        };
        texte.push_str(nouveau.as_deref().unwrap_or(bloc));
    }
    texte
}

/// Un nombre au centimètre près, sans zéros inutiles.
fn nombre(v: f32) -> String {
    let texte = format!("{v:.2}");
    let texte = texte.trim_end_matches('0').trim_end_matches('.');
    if texte == "-0" { "0".to_owned() } else { texte.to_owned() }
}

/// Le titre d'un bloc `[[oeuvres]]` ou `[[sculptures]]` (la valeur de `titre = "…"`).
fn titre(bloc: &str) -> Option<String> {
    bloc.lines().find_map(|ligne| {
        let valeur = ligne.trim_start().strip_prefix("titre")?.trim_start().strip_prefix('=')?.trim();
        Some(valeur.strip_prefix('"')?.rsplit_once('"')?.0.replace("\\\"", "\""))
    })
}

/// Le bloc, sans les lignes des clés `cles`, avec les nouvelles `lignes` à la fin, avant les lignes
/// vides et les commentaires qui annoncent la section suivante.
fn remplacer(bloc: &str, cles: &[&str], lignes: &[String]) -> String {
    let gardees: Vec<&str> =
        bloc.lines().filter(|l| !cles.contains(&l.split('=').next().unwrap_or("").trim())).collect();
    let fin = gardees
        .iter()
        .rposition(|l| !l.trim().is_empty() && !l.trim_start().starts_with('#'))
        .map_or(gardees.len().min(1), |i| i + 1);
    let mut texte: Vec<&str> = gardees[..fin].to_vec();
    texte.extend(lignes.iter().map(String::as_str));
    texte.extend(&gardees[fin..]);
    let mut texte = texte.join("\n");
    if bloc.ends_with('\n') {
        texte.push('\n');
    }
    texte
}
