//! L'accrochage : la place de chaque tableau sur son mur et de chaque sculpture dans sa salle,
//! vérifiée. Les dimensions viennent de l'appelant, qui lit les images et les modèles.

use std::f32::consts::SQRT_2;

use arteon_core::plan::{Room, Side, WALL};

use crate::fichier::{File, Oeuvre, SculptureToml, work_slug};
use crate::plan::{couleur, plan};

/// La largeur d'un tableau, au moins.
const LARGEUR_MIN: f32 = 0.3;
/// Les licences qui n'obligent pas à citer l'auteur de la photographie.
const SANS_CREDIT: [&str; 4] = ["", "CC0", "Domaine public", "PD"];

/// La place d'un tableau : l'index de sa salle dans le plan, son mur, la position de son milieu le
/// long du mur et sa hauteur ; `place` est le numéro de la place (0 pour une position en mètres).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Crochet {
    pub room: usize,
    pub side: Side,
    pub position: f32,
    pub center: f32,
    pub place: u8,
}

/// La place d'une sculpture : l'index de sa salle, son milieu sur le plan, la hauteur de son socle
/// et le rayon qu'elle occupe au sol, socle compris.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Pose {
    pub room: usize,
    pub x: f32,
    pub z: f32,
    pub plinth: f32,
    pub radius: f32,
}

/// La matière d'une sculpture : sa couleur, sa rugosité et son éclat métallique.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Matiere {
    pub color: [u8; 3],
    pub roughness: f32,
    pub metallic: f32,
}

/// Le musée d'une exposition, que l'on remplit œuvre par œuvre : une place déjà prise est refusée.
pub struct Accrochage<'a> {
    file: &'a File,
    rooms: Vec<Room>,
    /// L'index, dans `rooms`, de chaque salle du fichier.
    index: Vec<usize>,
    /// Ce qui occupe les murs : (salle, mur, début, fin, titre).
    murs: Vec<(usize, Side, f32, f32, &'a str)>,
    /// Ce qui occupe les sols : (place, titre).
    sols: Vec<(Pose, &'a str)>,
}

impl<'a> Accrochage<'a> {
    /// Le musée vide d'une exposition.
    pub fn new(file: &'a File) -> Result<Accrochage<'a>, String> {
        if file.salles.is_empty() {
            return Err("il faut au moins une salle ([[salles]])".into());
        }
        let (rooms, index) = plan(file)?;
        Ok(Accrochage { file, rooms, index, murs: Vec::new(), sols: Vec::new() })
    }

    /// Les salles, dans l'ordre de la visite (couloirs compris).
    pub fn rooms(&self) -> &[Room] {
        &self.rooms
    }

    fn salle(&self, numero: usize, qui: &str) -> Result<usize, String> {
        let trouvee = numero.checked_sub(1).and_then(|i| self.index.get(i).copied());
        trouvee.ok_or_else(|| format!("{qui} : salle = {numero}, mais les salles vont de 1 à {}", self.file.salles.len()))
    }

    /// Accroche un tableau haut de `hauteur` mètres.
    pub fn tableau(&mut self, art: &'a Oeuvre, hauteur: f32) -> Result<Crochet, String> {
        let qui = format!("l'œuvre « {} »", art.titre);
        let r = self.salle(art.salle, &qui)?;
        let room = &self.rooms[r];
        let side = Side::parse(&art.mur)
            .ok_or_else(|| format!("{qui} : mur = \"{}\", il faut nord, sud, est ou ouest (ou gauche, droite, fond)", art.mur))?;
        let (mur, places) = (side.french(), room.places(side));
        let (position, place) = match (art.position, art.place) {
            (Some(p), _) => (p, 0),
            (None, Some(p)) if (1..=places).contains(&p) => (room.place_position(side, p), p),
            (None, Some(p)) => return Err(format!("{qui} : place = {p}, mais le mur {mur} de cette salle a {places} place(s)")),
            (None, None) => return Err(format!("{qui} : il faut une place (1 à {places}) ou une position en mètres")),
        };
        let center = 1.8f32.max(0.5 + hauteur / 2.0);
        if art.largeur < LARGEUR_MIN || center + hauteur / 2.0 > room.height - 0.25 {
            return Err(format!(
                "{qui} : avec largeur = {}, le tableau ({:.2} × {hauteur:.2} m) ne tient pas dans la hauteur de la salle ({} m)",
                art.largeur, art.largeur, room.height
            ));
        }
        // Le tableau, son cadre et son cartel à droite doivent tenir sur le mur, hors des portes.
        let (debut, fin) = (position - art.largeur / 2.0 - 0.1, position + art.largeur / 2.0 + 0.5);
        let demi = room.wall_length(side) / 2.0 - WALL;
        if debut < -demi || fin > demi {
            return Err(format!("{qui} : le tableau dépasse du mur {mur} de « {} » (place ou position trop près du bord)", room.name));
        }
        if room.door_spans(side).iter().any(|&(a, b)| debut < b && a < fin) {
            return Err(format!("{qui} : le tableau est accroché sur une porte du mur {mur} de « {} »", room.name));
        }
        if let Some((.., autre)) = self.murs.iter().find(|(rr, s, a, b, _)| *rr == r && *s == side && debut < *b && *a < fin) {
            return Err(format!("« {autre} » et « {} » se chevauchent sur le mur {mur} de « {} »", art.titre, room.name));
        }
        self.murs.push((r, side, debut, fin, &art.titre));
        Ok(Crochet { room: r, side, position, center, place })
    }

    /// Pose une sculpture ; `emprise` est le plus grand côté de sa base, pour une hauteur de 1 mètre.
    pub fn sculpture(&mut self, sc: &'a SculptureToml, emprise: f32) -> Result<Pose, String> {
        let qui = format!("la sculpture « {} »", sc.titre);
        let r = self.salle(sc.salle, &qui)?;
        let room = &self.rooms[r];
        let plinth = sc.socle.unwrap_or(if sc.hauteur < 1.2 { 0.9 } else { 0.4 });
        if !(0.1..=8.0).contains(&sc.hauteur) || !(0.0..=1.5).contains(&plinth) {
            return Err(format!("{qui} : hauteur de 0,1 à 8 m, socle de 0 à 1,5 m"));
        }
        if plinth + sc.hauteur > room.height - 0.2 {
            return Err(format!("{qui} : avec son socle, elle touche le plafond de « {} »", room.name));
        }
        let radius = emprise * sc.hauteur / 2.0 * SQRT_2 + 0.15;
        let dedans = (sc.x.abs() + radius) < room.width / 2.0 - WALL - 0.3 && (sc.z.abs() + radius) < room.depth / 2.0 - WALL - 0.3;
        if !dedans {
            return Err(format!(
                "{qui} : trop près d'un mur de « {} » (x et z sont comptés depuis le centre de la salle)",
                room.name
            ));
        }
        let pose = Pose { room: r, x: room.x + sc.x, z: room.z + sc.z, plinth, radius };
        let distance = |x: f32, z: f32| ((x - pose.x).powi(2) + (z - pose.z).powi(2)).sqrt();
        if room.doors.iter().map(|d| room.point_on(d.side, d.position)).any(|(x, z)| distance(x, z) < radius + 1.6) {
            return Err(format!("{qui} : elle bloque une porte de « {} »", room.name));
        }
        if let Some((_, autre)) = self.sols.iter().find(|(p, _)| p.room == r && distance(p.x, p.z) < p.radius + radius + 0.6) {
            return Err(format!("« {autre} » et « {} » sont trop proches", sc.titre));
        }
        self.sols.push((pose, &sc.titre));
        Ok(pose)
    }
}

/// La matière d'une sculpture : un nom connu, ou une couleur `#rrggbb`.
pub fn matiere(sc: &SculptureToml) -> Result<Matiere, String> {
    let (color, roughness, metallic) = match sc.matiere.trim() {
        "marbre" => ([222, 217, 206], 0.45, 0.0),
        "platre" | "plâtre" => ([214, 207, 192], 0.85, 0.0),
        "pierre" => ([176, 166, 148], 0.9, 0.0),
        "bronze" => ([122, 86, 52], 0.4, 0.7),
        "or" => ([212, 175, 55], 0.3, 0.9),
        autre if autre.starts_with('#') => (couleur(autre, &format!("la sculpture « {} »", sc.titre))?, 0.6, 0.0),
        autre => {
            return Err(format!(
                "la sculpture « {} » : matiere = \"{autre}\" : marbre, platre, pierre, bronze, or ou une couleur #rrggbb",
                sc.titre
            ));
        }
    };
    Ok(Matiere { color, roughness, metallic })
}

/// L'index de l'œuvre montrée sur le chevalet de la présentation (`vitrine = "iris.jpg"`).
pub fn vitrine(file: &File) -> Result<Option<usize>, String> {
    let Some(image) = &file.exposition.vitrine else { return Ok(None) };
    let trouvee = file.oeuvres.iter().position(|o| o.image == *image);
    trouvee.map(Some).ok_or_else(|| format!("vitrine = \"{image}\" : aucune œuvre n'utilise cette image"))
}

/// Ce qui se vérifie sans placer les œuvres : les crédits des photographies, une page par œuvre et
/// une biographie par artiste exposé.
pub fn verifier(file: &File) -> Result<(), String> {
    for o in &file.oeuvres {
        if !SANS_CREDIT.contains(&o.licence.trim()) && (o.credit.trim().is_empty() || o.source.trim().is_empty()) {
            return Err(format!(
                "l'œuvre « {} » : licence = \"{}\" : il faut aussi credit (l'auteur de la photo) et source (l'adresse du fichier)",
                o.titre, o.licence
            ));
        }
    }
    // Chaque œuvre a sa page (/<exposition>/oeuvres/<nom>) : les noms sont uniques.
    let mut pages: Vec<(String, &str)> = Vec::new();
    let oeuvres = file.oeuvres.iter().map(|o| (work_slug(&o.image), o.titre.as_str()));
    for (page, titre) in oeuvres.chain(file.sculptures.iter().map(|s| (work_slug(&s.modele), s.titre.as_str()))) {
        if let Some((_, autre)) = pages.iter().find(|(p, _)| *p == page) {
            return Err(format!(
                "« {autre} » et « {titre} » auraient la même page « {page} » : renommez l'image ou le modèle de l'une des deux"
            ));
        }
        pages.push((page, titre));
    }
    // Un bloc [[artistes]] par nom, et chacun pour un artiste de l'exposition.
    let peintres = file.oeuvres.iter().map(|o| o.artiste.as_deref().unwrap_or(&file.exposition.artiste).trim());
    let exposes: Vec<&str> = peintres.chain(file.sculptures.iter().map(|s| s.artiste.trim())).collect();
    for (i, a) in file.artistes.iter().enumerate() {
        let nom = a.nom.trim();
        if file.artistes[..i].iter().any(|b| b.nom.trim() == nom) {
            return Err(format!("l'artiste « {nom} » a deux blocs [[artistes]]"));
        }
        if !exposes.contains(&nom) {
            return Err(format!(
                "le bloc [[artistes]] « {nom} » ne correspond à aucune œuvre : son nom doit être celui du champ artiste des œuvres"
            ));
        }
    }
    Ok(())
}
