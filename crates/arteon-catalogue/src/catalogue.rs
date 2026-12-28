//! Le catalogue d'ARTEON (`catalogue.json`) : toutes les expositions, leurs salles, leurs artistes et
//! leurs œuvres avec leur notice, pour les applications. Les images sont des chemins relatifs au
//! site (`tableaux/van-gogh/iris.jpg`).
//!
//! Le plan de chaque bâtiment y est aussi, en mètres (x vers l'est, z vers le sud) : les salles, leurs
//! portes (segments), la place de chaque œuvre (`spot` : le segment d'un tableau le long de son mur,
//! ou le cercle du socle d'une sculpture) et l'entrée.

use std::collections::BTreeMap;
use std::path::Path;

use arteon_core::Lang;
use arteon_core::plan::Room;
use serde_json::{Map, Value, json};

use crate::musee::modele_du_disque;
use crate::{
    Accrochage, Erreur, File, LANGUES, Lue, Oeuvre, SculptureToml, Traductions, couleur, hauteur,
    verifier, vitrine, work_slug,
};

/// La version du format : l'application la vérifie.
pub const VERSION: u32 = 1;

/// Ce que mesure l'appelant, qui lit les images et les modèles.
pub struct Mesures<'a> {
    /// La hauteur d'un tableau d'une exposition (son adresse), en mètres.
    pub hauteur: &'a dyn Fn(&str, &Oeuvre) -> Result<f32, String>,
    /// Le plus grand côté de la base d'une sculpture, pour une hauteur de 1 mètre.
    pub emprise: &'a dyn Fn(&str, &SculptureToml) -> Result<f32, String>,
}

/// Les textes de l'interface dans une langue, d'après le français.
pub struct Interface(BTreeMap<String, String>);

impl Interface {
    /// Les textes de `langue`, lus dans le dossier `traductions/` : l'anglais et l'espagnol dans
    /// `textes.json`, les langues ajoutées dans leur fichier, et sinon en anglais.
    pub fn lire(dossier: &Path, langue: Lang) -> Result<Interface, Erreur> {
        fn table<T: serde::de::DeserializeOwned>(
            chemin: &Path,
        ) -> Result<BTreeMap<String, T>, Erreur> {
            let erreur = |message: String| Erreur {
                fichier: chemin.display().to_string(),
                message,
            };
            let texte = std::fs::read_to_string(chemin)
                .map_err(|e| erreur(format!("fichier illisible ({e})")))?;
            serde_json::from_str(&texte).map_err(|e| erreur(format!("table mal écrite ({e})")))
        }
        if langue == Lang::Fr {
            return Ok(Interface(BTreeMap::new()));
        }
        let origine = if langue == Lang::Es { "es" } else { "en" };
        let textes: BTreeMap<String, Value> = table(&dossier.join("textes.json"))?;
        let mut choisis: BTreeMap<String, String> = textes
            .into_iter()
            .filter_map(|(fr, t)| Some((fr, t.get(origine)?.as_str()?.to_owned())))
            .collect();
        if langue.is_added() {
            choisis.extend(table::<String>(
                &dossier.join(format!("{}.json", langue.code())),
            )?);
        }
        Ok(Interface(choisis))
    }

    fn t<'a>(&'a self, fr: &'a str) -> &'a str {
        self.0.get(fr).map_or(fr, String::as_str)
    }

    fn licence<'a>(&'a self, licence: &'a str) -> &'a str {
        self.t(if licence.is_empty() {
            "Domaine public"
        } else {
            licence
        })
    }

    /// L'auteur d'une reproduction (« Photo : … » → « Photo: … »).
    fn credit(&self, auteur: &str) -> String {
        match auteur.strip_prefix("Photo : ") {
            Some(qui) => self.t("Photo : {}").replacen("{}", qui, 1),
            None => auteur.to_owned(),
        }
    }
}

/// Le catalogue des expositions, dans une langue ; `traductions` est vide pour le français. Une
/// exposition qui n'est pas traduite reste en français.
pub fn catalogue(
    lues: &[Lue],
    langue: Lang,
    traductions: Option<&Traductions>,
    interface: &Interface,
    mesures: &Mesures,
) -> Result<Value, Erreur> {
    let mut expositions = Vec::new();
    for lue in lues {
        let traduite =
            traductions.and_then(|t| t.exposition(&lue.slug, &lue.file, &mut Vec::new()));
        let file = traduite.as_ref().unwrap_or(&lue.file);
        let json = exposition(&lue.slug, file, &lue.file, interface, mesures);
        expositions.push(json.map_err(|message| Erreur {
            fichier: lue.chemin.clone(),
            message,
        })?);
    }
    Ok(
        json!({ "version": VERSION, "name": "ARTEON", "exhibitions": expositions, "language": langue.code() }),
    )
}

/// Le catalogue publié (`catalogue.json`) dans les six langues, le français d'abord, d'après les fichiers
/// du dépôt (`racine`) : expositions, traductions, images et modèles.
pub fn catalogues(racine: &Path, lues: &[Lue]) -> Result<Vec<(Lang, String)>, Erreur> {
    let mut emprises = BTreeMap::new();
    for lue in lues {
        for s in &lue.file.sculptures {
            let modele = modele_du_disque(racine, s).map_err(|message| Erreur {
                fichier: lue.chemin.clone(),
                message,
            })?;
            emprises.insert((s.modele.clone(), s.haut.trim().to_owned()), modele.emprise());
        }
    }
    let tableaux = racine.join("public/tableaux");
    let mesures = Mesures {
        hauteur: &|slug, o| hauteur(&tableaux, slug, o),
        emprise: &|_, s| {
            let cle = (s.modele.clone(), s.haut.trim().to_owned());
            emprises.get(&cle).copied().ok_or_else(|| format!("{} n'est pas mesuré", s.modele))
        },
    };
    Lang::ALL
        .into_iter()
        .map(|langue| {
            let interface = Interface::lire(&racine.join("traductions"), langue)?;
            let traductions = LANGUES
                .contains(&langue.code())
                .then(|| Traductions::lire(&racine.join("expositions"), langue.code(), &mut Vec::new()));
            let json = catalogue(lues, langue, traductions.as_ref(), &interface, &mesures)?;
            Ok((langue, json.to_string()))
        })
        .collect()
}

/// Arrondi au centimètre (le JSON reste lisible et léger).
fn cm(v: f32) -> f64 {
    (f64::from(v) * 100.0).round() / 100.0
}

fn hex([r, g, b]: [u8; 3]) -> String {
    format!("#{r:02x}{g:02x}{b:02x}")
}

/// Les textes d'une notice, communs aux tableaux et aux sculptures.
macro_rules! notice {
    ($o:expr) => {
        json!({
            "description": $o.description.trim(),
            "evocation": $o.evocation.trim(),
            "story": $o.histoire.trim(),
            "manner": $o.facture.trim(),
            "details": $o.details.iter().map(|t| t.trim()).collect::<Vec<_>>(),
            "themes": $o.themes.iter().map(|t| t.trim()).collect::<Vec<_>>(),
            "anecdote": $o.anecdote.trim(),
        })
    };
}

/// Une exposition dans la langue de `file` ; `fr` est son fichier français, dont les noms d'artistes
/// restent ceux du catalogue (« Le Caravage ») : l'application range les artistes sous ce nom, et
/// `artist_label` donne celui à afficher quand il diffère (« Caravaggio »).
fn exposition(
    slug: &str,
    file: &File,
    fr: &File,
    interface: &Interface,
    mesures: &Mesures,
) -> Result<Value, String> {
    verifier(file)?;
    let e = &file.exposition;
    let mut accrochage = Accrochage::new(file)?;
    let mut works = Vec::new();
    let peintre = |o: &Oeuvre| {
        o.artiste
            .as_deref()
            .map(str::trim)
            .filter(|a| !a.is_empty())
            .map(str::to_owned)
    };
    for (o, o_fr) in file.oeuvres.iter().zip(&fr.oeuvres) {
        let hauteur = (mesures.hauteur)(slug, o)?;
        let crochet = accrochage.tableau(o, hauteur)?;
        let nom = peintre(o_fr)
            .or(peintre(o))
            .unwrap_or_else(|| e.artiste.trim().to_owned());
        let affiche = peintre(o).unwrap_or_else(|| e.artiste.trim().to_owned());
        // Le tableau sur le plan : le long de son mur, un peu en retrait.
        let room = &accrochage.rooms()[crochet.room];
        let (ix, iz) = crochet.side.inward();
        let bout = |d: f32| {
            let (x, z) = room.point_on(crochet.side, crochet.position + d);
            [cm(x + ix * 0.35), cm(z + iz * 0.35)]
        };
        let spot = [bout(-o.largeur / 2.0), bout(o.largeur / 2.0)].concat();
        works.push(json!({
            "spot": spot,
            "kind": "painting",
            "slug": work_slug(&o.image),
            "title": o.titre.trim(),
            "artist": nom,
            "artist_label": Some(&affiche).filter(|a| **a != nom),
            "year": o.annee.trim(),
            "technique": o.technique.trim(),
            "collection": o.collection.trim(),
            "note": o.note.trim(),
            "image": format!("tableaux/{slug}/{}", o.image),
            "room": crochet.room,
            "width": o.largeur,
            "height": (hauteur * 1000.0).round() / 1000.0,
            "credit": json!({
                "author": interface.credit(o.credit.trim()),
                "licence": interface.licence(o.licence.trim()),
                "source": o.source.trim(),
            }),
            "notice": notice!(o),
        }));
    }
    for (i, (s, s_fr)) in file.sculptures.iter().zip(&fr.sculptures).enumerate() {
        let pose = accrochage.sculpture(s, (mesures.emprise)(slug, s)?)?;
        let (nom, affiche) = (s_fr.artiste.trim(), s.artiste.trim());
        works.push(json!({
            "spot": [cm(pose.x), cm(pose.z), cm(pose.radius.max(0.5))],
            "kind": "sculpture",
            "slug": work_slug(&s.modele),
            "title": s.titre.trim(),
            "artist": nom,
            "artist_label": Some(affiche).filter(|a| *a != nom),
            "year": s.annee.trim(),
            "technique": s.technique.trim(),
            "collection": s.collection.trim(),
            "note": s.note.trim(),
            "image": format!("donnees/{slug}-sculpture-{}.png", i + 1),
            "room": pose.room,
            "width": pose.radius * 2.0,
            "height": s.hauteur,
            // Les sculptures sont des scans 3D du Smithsonian, publiés en CC0.
            "credit": json!({
                "author": interface.t("Smithsonian Institution (scan 3D)"),
                "licence": "CC0",
                "source": "https://3d.si.edu/",
            }),
            "notice": notice!(s),
        }));
    }
    let couverture = vitrine(file)?.or((!file.oeuvres.is_empty()).then_some(0));
    let artists: Vec<Value> = file
        .artistes
        .iter()
        .zip(&fr.artistes)
        .map(|(a, a_fr)| {
            let (nom, affiche) = (a_fr.nom.trim(), a.nom.trim());
            json!({
                "name": nom,
                "name_label": Some(affiche).filter(|a| *a != nom),
                "life": a.vie.trim(),
                "biography": a.biographie.trim(),
                "style": a.style.trim(),
            })
        })
        .collect();
    Ok(json!({
        "slug": slug,
        "title": e.titre.trim(),
        "short_name": e.nom_court.trim(),
        "kicker": e.accroche.trim(),
        "artist": e.artiste.trim(),
        "artist_dates": e.dates.trim(),
        "movement": e.mouvement.trim(),
        "ephemeral": e.ephemere,
        "introduction": e.introduction.trim(),
        "accent": hex(couleur(&e.couleur, "couleur")?),
        "cover": couverture.map(|i| format!("tableaux/{slug}/{}", file.oeuvres[i].image)),
        "gallery": format!("{slug}/galerie"),
        "museum": file.musee.as_ref().map(|m| json!({
            "name": m.nom.trim(),
            "city": m.ville.trim(),
            "architect": m.architecte.trim(),
            "built": m.construction.trim(),
            "presentation": m.presentation.trim(),
            "here": m.ici.trim(),
        })),
        "rooms": salles(accrochage.rooms()),
        "entrance": arteon_scene::entrance(accrochage.rooms()).map(|(_, x, z, side)| {
            let (ix, iz) = side.inward();
            [cm(x), cm(z), cm(ix), cm(iz)]
        }),
        "artists": artists,
        "works": works,
    }))
}

/// Le plan des salles ; les couloirs n'ont pas de numéro dans le parcours.
fn salles(rooms: &[Room]) -> Vec<Value> {
    let mut numero = 0;
    rooms
        .iter()
        .map(|r| {
            numero += usize::from(!r.corridor);
            let doors: Vec<[f64; 4]> = r
                .doors
                .iter()
                .map(|d| {
                    let (ax, az) = r.point_on(d.side, d.position - d.width / 2.0);
                    let (bx, bz) = r.point_on(d.side, d.position + d.width / 2.0);
                    [cm(ax), cm(az), cm(bx), cm(bz)]
                })
                .collect();
            json!({
                "name": r.name.trim(),
                "theme": r.theme.trim(),
                "corridor": r.corridor,
                "x": cm(r.x),
                "z": cm(r.z),
                "width": cm(r.width),
                "depth": cm(r.depth),
                "walls": hex(r.walls),
                "number": (!r.corridor).then_some(numero),
                "doors": doors,
            })
        })
        .collect()
}

/// Où deux catalogues diffèrent (« exhibitions/3/works/0/title »), au plus `combien` endroits.
pub fn differences(a: &Value, b: &Value, combien: usize) -> Vec<String> {
    fn comparer(chemin: &str, a: &Value, b: &Value, combien: usize, vues: &mut Vec<String>) {
        if a == b || vues.len() >= combien {
            return;
        }
        let manque = Value::Object(Map::new());
        match (a, b) {
            (Value::Object(x), Value::Object(y)) => {
                for cle in x.keys().chain(y.keys().filter(|k| !x.contains_key(*k))) {
                    comparer(
                        &format!("{chemin}/{cle}"),
                        x.get(cle).unwrap_or(&manque),
                        y.get(cle).unwrap_or(&manque),
                        combien,
                        vues,
                    );
                }
            }
            (Value::Array(x), Value::Array(y)) if x.len() == y.len() => {
                for (i, (x, y)) in x.iter().zip(y).enumerate() {
                    comparer(&format!("{chemin}/{i}"), x, y, combien, vues);
                }
            }
            _ => vues.push(format!("{} : {a} ≠ {b}", chemin.trim_start_matches('/'))),
        }
    }
    let mut vues = Vec::new();
    comparer("", a, b, combien, &mut vues);
    vues
}
