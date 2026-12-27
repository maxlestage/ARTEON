//! Le catalogue complet en JSON (`/catalogue.json`) : toutes les expositions, leurs salles,
//! leurs artistes et leurs œuvres avec leur notice, pour les applications (l'application
//! iPad en Flutter, dans `flutter/`). Les images sont des chemins relatifs au site
//! (`tableaux/van-gogh/iris.jpg`), à résoudre contre son adresse : le même catalogue sert
//! sur GitHub Pages (`/ARTEON/`) et sur Heroku (`/`).
//!
//! Le plan de chaque bâtiment y est aussi, en mètres (x vers l'est, z vers le sud) : les
//! salles (`x`, `z`, `width`, `depth`, couleur des murs, numéro dans le parcours), leurs
//! portes (segments), la place de chaque œuvre (`spot` : le segment d'un tableau le long
//! de son mur, ou le cercle du socle d'une sculpture) et l'entrée. L'application iOS le
//! dessine.

use paquets::serde_json::{Value, json};

use arteon::artworks::{Artist, Artwork, Credit, EXHIBITIONS, Exhibition, Notice, Sculpture};

/// Arrondi au centimètre (le JSON reste lisible et léger).
fn cm(v: f32) -> f64 {
    (f64::from(v) * 100.0).round() / 100.0
}

/// La version du format : l'application la vérifie.
pub const VERSION: u32 = 1;

fn hex([r, g, b]: [u8; 3]) -> String {
    format!("#{r:02x}{g:02x}{b:02x}")
}

fn notice(n: &Notice) -> Value {
    json!({
        "description": n.description,
        "evocation": n.evocation,
        "story": n.story,
        "manner": n.manner,
        "details": n.details,
        "themes": n.themes,
        "anecdote": n.anecdote,
    })
}

fn credit(c: &Credit) -> Value {
    json!({
        "author": arteon::langue::credit_author(c.author),
        "licence": arteon::langue::licence(c.licence),
        "source": c.source,
    })
}

fn artist(a: &Artist, name: &str) -> Value {
    json!({
        "name": name,
        // Le nom à afficher dans la langue du catalogue, quand il diffère (« Caravaggio »).
        "name_label": Some(a.name).filter(|l| *l != name),
        "life": a.life,
        "biography": a.biography,
        "style": a.style,
    })
}

fn artwork(ex: &Exhibition, a: &Artwork, artist: Option<&str>) -> Value {
    // Le tableau sur le plan : le long de son mur, un peu en retrait (comme le plan du site).
    let r = &ex.rooms[a.hook.room];
    let (ix, iz) = a.hook.side.inward();
    let (ax, az) = r.point_on(a.hook.side, a.hook.position - a.width / 2.0);
    let (bx, bz) = r.point_on(a.hook.side, a.hook.position + a.width / 2.0);
    let spot = [
        cm(ax + ix * 0.35),
        cm(az + iz * 0.35),
        cm(bx + ix * 0.35),
        cm(bz + iz * 0.35),
    ];
    json!({
        "spot": spot,
        "kind": "painting",
        "slug": a.slug,
        "title": a.title,
        "artist": artist.unwrap_or(ex.artist),
        // Le nom à afficher dans la langue du catalogue, quand il diffère du nom français
        // (« Caravaggio ») : les cartes de partage et le cartel de l'application.
        "artist_label": Some(a.artist_in(ex)).filter(|l| *l != artist.unwrap_or(ex.artist)),
        "year": a.year,
        "technique": a.technique,
        "collection": a.collection,
        "note": a.note,
        "image": a.image_url().trim_start_matches('/'),
        "room": a.hook.room,
        "width": a.width,
        "height": a.height,
        "credit": credit(&a.credit),
        "notice": notice(&a.notice),
    })
}

fn sculpture(s: &Sculpture, artist: &str) -> Value {
    json!({
        "spot": [cm(s.x), cm(s.z), cm(s.radius.max(0.5))],
        "kind": "sculpture",
        "slug": s.slug,
        "title": s.title,
        "artist": artist,
        "artist_label": Some(s.artist).filter(|l| *l != artist),
        "year": s.year,
        "technique": s.technique,
        "collection": s.collection,
        "note": s.note,
        "image": s.image_url().trim_start_matches('/'),
        "room": s.room,
        "width": s.radius * 2.0,
        "height": s.height,
        // Les sculptures sont des scans 3D du Smithsonian, publiés en CC0.
        "credit": json!({ "author": arteon::langue::t("Smithsonian Institution (scan 3D)", "Smithsonian Institution (3D scan)", "Smithsonian Institution (escaneo 3D)"), "licence": "CC0", "source": "https://3d.si.edu/" }),
        "notice": notice(&s.notice),
    })
}

fn exhibition(ex: &Exhibition) -> Value {
    // Les noms d'artistes restent ceux du français (« Le Caravage », « Inde du Sud, époque
    // chola ») : l'application range les artistes et interroge l'API ARTEON sous ce nom. Les
    // pages traduites les affichent dans leur langue (expositions/traductions/<langue>/noms.toml).
    let fr = EXHIBITIONS.iter().find(|f| f.slug == ex.slug).unwrap_or(ex);
    let works: Vec<Value> = ex
        .artworks
        .iter()
        .enumerate()
        .map(|(i, a)| artwork(ex, a, fr.artworks.get(i).and_then(|f| f.artist).or(a.artist)))
        .chain(ex.sculptures.iter().enumerate().map(|(i, s)| {
            sculpture(s, fr.sculptures.get(i).map_or(s.artist, |f| f.artist))
        }))
        .collect();
    // Les numéros des salles dans le parcours (les couloirs n'en ont pas).
    let numbers: Vec<usize> = ex.galleries().map(|(i, _)| i).collect();
    json!({
        "slug": ex.slug,
        "title": ex.title,
        "short_name": ex.short_name,
        "kicker": ex.kicker,
        "artist": ex.artist,
        "artist_dates": ex.artist_dates,
        "movement": ex.movement,
        "ephemeral": ex.ephemeral,
        "introduction": ex.introduction,
        "accent": hex(ex.accent),
        "cover": ex.cover().map(|a| a.image_url().trim_start_matches('/').to_owned()),
        "gallery": format!("{}/galerie", ex.slug),
        "museum": ex.museum.as_ref().map(|m| json!({
            "name": m.name,
            "city": m.city,
            "architect": m.architect,
            "built": m.built,
            "presentation": m.presentation,
            "here": m.here,
        })),
        "rooms": ex.rooms.iter().enumerate().map(|(i, r)| json!({
            "name": r.name,
            "theme": r.theme,
            "corridor": r.corridor,
            "x": cm(r.x),
            "z": cm(r.z),
            "width": cm(r.width),
            "depth": cm(r.depth),
            "walls": hex(r.walls),
            "number": numbers.iter().position(|&n| n == i).map(|n| n + 1),
            "doors": r.doors.iter().map(|d| {
                let (ax, az) = r.point_on(d.side, d.position - d.width / 2.0);
                let (bx, bz) = r.point_on(d.side, d.position + d.width / 2.0);
                [cm(ax), cm(az), cm(bx), cm(bz)]
            }).collect::<Vec<_>>(),
        })).collect::<Vec<_>>(),
        "entrance": arteon::museum::entrance(ex).map(|(_, x, z, side)| {
            let (ix, iz) = side.inward();
            [cm(x), cm(z), cm(ix), cm(iz)]
        }),
        "artists": ex
            .artists
            .iter()
            .enumerate()
            .map(|(i, a)| artist(a, fr.artists.get(i).map_or(a.name, |f| f.name)))
            .collect::<Vec<_>>(),
        "works": works,
    })
}

/// Tout le catalogue.
pub fn catalogue() -> Value {
    json!({
        "version": VERSION,
        "name": "ARTEON",
        "exhibitions": arteon::langue::exhibitions(arteon::langue::lang()).iter().map(exhibition).collect::<Vec<_>>(),
        "language": arteon::langue::lang().code(),
    })
}

/// Le catalogue en texte, compact.
pub fn catalogue_json() -> String {
    catalogue().to_string()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_exhibition_and_work_is_in_the_catalogue() {
        let c = catalogue();
        let list = c["exhibitions"].as_array().expect("des expositions");
        assert_eq!(list.len(), EXHIBITIONS.len());
        for (json, ex) in list.iter().zip(EXHIBITIONS) {
            assert_eq!(json["slug"], ex.slug);
            let works = json["works"].as_array().expect("des œuvres");
            assert_eq!(works.len(), ex.artworks.len() + ex.sculptures.len());
            for w in works {
                let image = w["image"].as_str().expect("une image");
                assert!(!image.starts_with('/'), "{image} : relatif au site");
                assert!(w["title"].as_str().is_some_and(|t| !t.is_empty()));
                let room = w["room"].as_u64().expect("une salle") as usize;
                assert!(room < ex.rooms.len());
                let spot = w["spot"].as_array().expect("une place sur le plan");
                assert!(spot.len() == 3 || spot.len() == 4, "{spot:?}");
            }
            assert!(json["accent"].as_str().is_some_and(|a| a.len() == 7));
            // Le plan : chaque salle a sa place, l'entrée existe, les salles sont numérotées.
            for r in json["rooms"].as_array().expect("des salles") {
                assert!(r["width"].as_f64().is_some_and(|w| w > 0.0), "{r}");
                assert!(r["depth"].as_f64().is_some_and(|d| d > 0.0), "{r}");
                assert!(r["doors"].as_array().is_some());
            }
            assert!(json["entrance"].as_array().is_some_and(|e| e.len() == 4), "{}", ex.slug);
            assert_eq!(
                json["rooms"].as_array().unwrap().iter().filter(|r| r["number"].is_u64()).count(),
                ex.galleries().count()
            );
        }
        // Les textes longs sont bien là (ils ne manquent qu'au WebAssembly).
        let iris = &list[0]["works"][0]["notice"]["description"];
        assert!(iris.as_str().is_some_and(|d| d.len() > 40), "{iris}");
    }

    /// `arteon-catalogue`, qui lit les fichiers sans rien compiler, écrit le même catalogue que le
    /// site, dans les six langues. Les mesures des images et des modèles viennent du site.
    #[test]
    fn the_catalogue_crate_writes_the_same_catalogue() {
        use arteon_catalogue as neuf;
        let racine = std::path::Path::new(env!("CARGO_MANIFEST_DIR"));
        let dossier = racine.join("expositions");
        let lues = neuf::lire(&dossier).unwrap_or_else(|e| panic!("{e}"));
        let trouver = |slug: &str| EXHIBITIONS.iter().find(|e| e.slug == slug).ok_or("exposition inconnue");
        let hauteur = |slug: &str, o: &neuf::Oeuvre| {
            let image = format!("{slug}/{}", o.image);
            let a = trouver(slug)?.artworks.iter().find(|a| a.image == image);
            a.map(|a| a.height).ok_or(format!("{image} manque"))
        };
        let emprise = |slug: &str, s: &neuf::SculptureToml| {
            let nom = neuf::work_slug(&s.modele);
            let b = trouver(slug)?.sculptures.iter().find(|x| x.slug == nom).ok_or(format!("{nom} manque"))?.mesh.bounds;
            Ok((b[3] - b[0]).max(b[5] - b[2]))
        };
        let mesures = neuf::Mesures { hauteur: &hauteur, emprise: &emprise };
        for langue in arteon::langue::Lang::ALL {
            arteon::langue::set_lang(langue);
            let interface = neuf::Interface::lire(&racine.join("traductions"), langue).unwrap_or_else(|e| panic!("{e}"));
            let traductions = neuf::LANGUES
                .iter()
                .find(|l| **l == langue.code())
                .map(|l| neuf::Traductions::lire(&dossier, l, &mut Vec::new()));
            let json = neuf::catalogue(&lues, langue, traductions.as_ref(), &interface, &mesures).unwrap_or_else(|e| panic!("{e}"));
            let ecarts = neuf::differences(&catalogue(), &json, 12);
            assert!(ecarts.is_empty(), "{langue:?} :\n{}", ecarts.join("\n"));
            assert_eq!(catalogue_json(), json.to_string(), "{langue:?}");
        }
        arteon::langue::set_lang(arteon::langue::Lang::Fr);
    }

    #[test]
    fn translated_catalogues_keep_the_french_artist_names() {
        // Les pages anglaises disent « Caravaggio » ; l'application range les artistes (et
        // interroge l'API) sous le nom français, dans toutes les langues.
        let fr = catalogue();
        for l in [arteon::langue::Lang::En, arteon::langue::Lang::Es] {
            arteon::langue::set_lang(l);
            let tr = catalogue();
            for (a, b) in fr["exhibitions"].as_array().unwrap().iter().zip(tr["exhibitions"].as_array().unwrap()) {
                for (x, y) in a["works"].as_array().unwrap().iter().zip(b["works"].as_array().unwrap()) {
                    if x["artist"] != a["artist"] {
                        assert_eq!(x["artist"], y["artist"], "{} ({:?})", a["slug"], l);
                    }
                }
                for (x, y) in a["artists"].as_array().unwrap().iter().zip(b["artists"].as_array().unwrap()) {
                    assert_eq!(x["name"], y["name"], "{} ({:?})", a["slug"], l);
                }
            }
        }
        arteon::langue::set_lang(arteon::langue::Lang::Fr);
        assert!(
            arteon::langue::exhibitions(arteon::langue::Lang::En).iter().flat_map(|e| e.artists).any(|a| a.name == "Caravaggio"),
            "les pages anglaises traduisent les noms (expositions/traductions/en/noms.toml)"
        );
    }
}
