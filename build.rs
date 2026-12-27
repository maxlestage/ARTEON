//! Lit les expositions (`expositions/<nom>.toml`), les images de leurs tableaux
//! (`public/tableaux/<nom>/`) et les modèles 3D de leurs sculptures (`modeles/`),
//! vérifie tout, puis écrit :
//!
//! - le catalogue en Rust (`$OUT_DIR/expositions.rs`, inclus par `src/artworks.rs`) :
//!   les textes, le plan du musée, la place de chaque œuvre ;
//! - un fichier de données par exposition (`$OUT_DIR/donnees/<nom>.bin`) : les
//!   mosaïques des tableaux et les maillages des sculptures. Le navigateur ne le
//!   télécharge que pour l'exposition visitée.
//!
//! Une erreur dans un fichier arrête la compilation avec un message qui dit quoi
//! corriger : le site publié n'est jamais cassé.

#[path = "build/mesh.rs"]
mod mesh;
#[path = "build/mosaic.rs"]
mod mosaic;

use std::collections::HashMap;
use std::fmt::Write as _;
use std::path::{Path, PathBuf};
use std::rc::Rc;

use arteon_catalogue::{AJOUTEES, File, LANGUES, Lue, Traductions, couleur, work_slug};
use arteon_core::plan::{Side, WALL};

const MIN_WIDTH: f32 = 0.3;
/// Le nombre de triangles d'une sculpture dans le navigateur, au plus.
const SCULPTURE_TRIANGLES: usize = 20_000;

/// Les styles de cadre, et leur nom dans le code.
const FRAMES: [(&str, &str); 9] = [
    ("vitrine", "Showcase"),
    ("dore", "Gilded"),
    ("baroque", "Baroque"),
    ("ebene", "Ebony"),
    ("bois", "Wood"),
    ("blanc", "White"),
    ("noir", "Black"),
    ("estampe", "Print"),
    ("aucun", "Bare"),
];

fn frame_code(file: &str, value: &str, who: &str) -> &'static str {
    FRAMES
        .iter()
        .find(|(name, _)| *name == value)
        .map(|(_, code)| *code)
        .unwrap_or_else(|| {
            fail(
                file,
                format!(
                    "{who} : cadre = \"{value}\" : dore, baroque, ebene, bois, blanc, noir, estampe, vitrine ou aucun"
                ),
            )
        })
}

/// Le code Rust d'une notice.
fn notice_code(
    description: &str,
    evocation: &str,
    histoire: &str,
    facture: &str,
    details: &[String],
    themes: &[String],
    anecdote: &str,
) -> String {
    let list = |items: &[String]| {
        items
            .iter()
            .map(|t| format!("{:?}", t.trim()))
            .collect::<Vec<_>>()
            .join(", ")
    };
    format!(
        "Notice {{ description: text!({:?}), evocation: text!({:?}), story: text!({:?}), manner: text!({:?}), details: texts!(&[{}]), themes: &[{}], anecdote: text!({:?}) }}",
        description.trim(),
        evocation.trim(),
        histoire.trim(),
        facture.trim(),
        list(details),
        list(themes),
        anecdote.trim(),
    )
}

// ─── Le cache des expositions ────────────────────────────────────────────────

/// Le dossier du cache : à côté des compilations (`CARGO_TARGET_DIR` ou `target/`), pour
/// qu'il serve aux deux cibles (serveur et WebAssembly) et d'un déploiement à l'autre.
fn cache_root() -> PathBuf {
    std::env::var_os("CARGO_TARGET_DIR")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("target"))
        .join("arteon-cache")
}

/// L'empreinte de tout ce qui fait une exposition : le code qui la lit, ses fichiers .toml,
/// et le contenu de ses images et de ses modèles.
fn cache_key(sources: &[PathBuf], slug: &str, file: &File) -> u64 {
    use std::hash::{Hash, Hasher};
    let mut h = std::collections::hash_map::DefaultHasher::new();
    for code in [
        include_str!("build.rs"),
        include_str!("build/mosaic.rs"),
        include_str!("build/mesh.rs"),
        include_str!("crates/arteon-catalogue/src/lib.rs"),
        include_str!("crates/arteon-catalogue/src/fichier.rs"),
        include_str!("crates/arteon-catalogue/src/plan.rs"),
        include_str!("crates/arteon-catalogue/src/traductions.rs"),
        include_str!("crates/arteon-core/src/plan.rs"),
    ] {
        code.hash(&mut h);
    }
    for source in sources {
        std::fs::read(source).unwrap_or_default().hash(&mut h);
    }
    for o in &file.oeuvres {
        let path = Path::new("public/tableaux").join(slug).join(&o.image);
        std::fs::read(path).unwrap_or_default().hash(&mut h);
    }
    for s in &file.sculptures {
        std::fs::read(Path::new("modeles").join(&s.modele))
            .unwrap_or_default()
            .hash(&mut h);
    }
    h.finish()
}

/// Range le résultat d'une exposition dans le cache : son code, ses données, ses textes
/// et les vignettes de ses sculptures ; les versions précédentes sont effacées.
fn save_to_cache(cache: &Path, slug: &str, code: &str, data_dir: &Path) {
    let files = cache.join("files");
    let saved = (|| -> std::io::Result<()> {
        if let Some(parent) = cache.parent() {
            for entry in std::fs::read_dir(parent).into_iter().flatten().flatten() {
                let n = entry.file_name().to_string_lossy().to_string();
                let stale = n
                    .strip_prefix(&format!("{slug}-"))
                    .is_some_and(|k| k.len() == 16 && k.chars().all(|c| c.is_ascii_hexdigit()));
                if stale && entry.path() != cache {
                    let _ = std::fs::remove_dir_all(entry.path());
                }
            }
        }
        std::fs::create_dir_all(&files)?;
        for entry in std::fs::read_dir(data_dir)?.flatten() {
            let n = entry.file_name().to_string_lossy().to_string();
            if n == format!("{slug}.bin")
                || n == format!("{slug}.json")
                || n.starts_with(&format!("{slug}-sculpture-"))
            {
                std::fs::copy(entry.path(), files.join(&n))?;
            }
        }
        // Le code en dernier : sa présence dit que le cache est complet.
        std::fs::write(cache.join("code.rs"), code)
    })();
    if saved.is_err() {
        let _ = std::fs::remove_dir_all(cache);
    }
}

/// Les textes longs d'une exposition, en JSON : `works` (par nom de page), `artists`
/// (par nom), `museum` et `source` (le fichier .toml, pour l'éditeur du musée).
fn texts_json(name: &str, file: &File) -> String {
    let notice = |d: &str, e: &str, h: &str, f: &str, details: &[String], a: &str| {
        serde_json::json!({
            "description": d.trim(), "evocation": e.trim(), "story": h.trim(), "manner": f.trim(),
            "details": details.iter().map(|t| t.trim()).collect::<Vec<_>>(), "anecdote": a.trim(),
        })
    };
    let mut works = serde_json::Map::new();
    for o in &file.oeuvres {
        works.insert(
            work_slug(&o.image),
            notice(
                &o.description,
                &o.evocation,
                &o.histoire,
                &o.facture,
                &o.details,
                &o.anecdote,
            ),
        );
    }
    for s in &file.sculptures {
        works.insert(
            work_slug(&s.modele),
            notice(
                &s.description,
                &s.evocation,
                &s.histoire,
                &s.facture,
                &s.details,
                &s.anecdote,
            ),
        );
    }
    let artists: serde_json::Map<String, serde_json::Value> = file
        .artistes
        .iter()
        .map(|a| {
            (
                a.nom.trim().to_owned(),
                serde_json::json!({ "life": a.vie.trim(), "biography": a.biographie.trim(), "style": a.style.trim() }),
            )
        })
        .collect();
    let museum = file.musee.as_ref().map(
        |m| serde_json::json!({ "presentation": m.presentation.trim(), "here": m.ici.trim() }),
    );
    let source = std::fs::read_to_string(name).unwrap_or_default();
    serde_json::json!({ "works": works, "artists": artists, "museum": museum, "source": source })
        .to_string()
}

fn fail(file: &str, message: String) -> ! {
    eprintln!("\n\n  ✖ {file} : {message}\n\n");
    panic!("{file} : {message}");
}

fn main() {
    println!("cargo::rerun-if-changed=expositions");
    println!("cargo::rerun-if-changed=public/tableaux");
    println!("cargo::rerun-if-changed=modeles");
    println!("cargo::rerun-if-changed=build");
    let out_dir = PathBuf::from(std::env::var("OUT_DIR").expect("OUT_DIR"));
    interface(&out_dir);
    let data_dir = out_dir.join("donnees");
    let _ = std::fs::remove_dir_all(&data_dir);
    std::fs::create_dir_all(&data_dir).expect("dossier des données");

    let dossier = Path::new("expositions");
    let lues = arteon_catalogue::lire(dossier).unwrap_or_else(|e| fail(&e.fichier, e.message));

    let mut out = String::from(
        "// Écrit par build.rs à partir de expositions/*.toml : ne pas modifier.\n\n\
         /// Les expositions, dans l'ordre de l'accueil.\npub static EXHIBITIONS: &[Exhibition] = &[\n",
    );
    // Les mêmes expositions dans les autres langues (expositions/traductions/<langue>/) : les
    // textes traduits, tout le reste identique ; sans traduction, le français.
    let mut avis = Vec::new();
    let traductions: Vec<Traductions> = LANGUES.iter().map(|l| Traductions::lire(dossier, l, &mut avis)).collect();
    let mut traduites = vec![String::new(); LANGUES.len()];
    for ecrite in en_parallele(&lues, |lue| ecrire(&data_dir, lue, &traductions)) {
        out.push_str(&ecrite.francais);
        for (code, traduit) in traduites.iter_mut().zip(&ecrite.traduits) {
            code.push_str(traduit);
        }
        avis.extend(ecrite.avis);
    }
    out.push_str("];\n");
    for ligne in &avis {
        println!("cargo::warning={ligne}");
    }
    for (langue, code) in LANGUES.iter().zip(&traduites) {
        out.push_str(&format!(
            "\n/// Les expositions en {} (les textes longs restent hors du WebAssembly, comme en français).\npub static EXHIBITIONS_{}: &[Exhibition] = &[\n{code}];\n",
            match *langue {
                "en" => "anglais",
                "es" => "espagnol",
                "de" => "allemand",
                "it" => "italien",
                _ => "portugais",
            },
            langue.to_uppercase()
        ));
    }
    std::fs::write(out_dir.join("expositions.rs"), out).expect("écriture de expositions.rs");
}

/// Les tables de l'interface des langues ajoutées (traductions/<langue>.json : le texte
/// français → sa traduction), en paires triées pour `langue::translated` (une recherche
/// dichotomique, rien à lire au lancement, ni dans le navigateur).
fn interface(out_dir: &Path) {
    let mut code = String::from("// Écrit par build.rs d'après traductions/<langue>.json : ne pas modifier.\n");
    for langue in AJOUTEES {
        let chemin = format!("traductions/{langue}.json");
        println!("cargo::rerun-if-changed={chemin}");
        let table: std::collections::BTreeMap<String, String> = std::fs::read_to_string(&chemin)
            .ok()
            .and_then(|t| match serde_json::from_str(&t) {
                Ok(table) => Some(table),
                Err(e) => {
                    println!("cargo::warning={chemin} : table mal écrite, ignorée ({e})");
                    None
                }
            })
            .unwrap_or_default();
        let _ = write!(code, "\n/// L'interface en {langue}.\npub static INTERFACE_{}: &[(&str, &str)] = &[\n", langue.to_uppercase());
        // L'ordre des octets, comme `str::cmp` (BTreeMap<String> trie déjà ainsi).
        for (fr, tr) in &table {
            let _ = writeln!(code, "    ({fr:?}, {tr:?}),");
        }
        code.push_str("];\n");
    }
    std::fs::write(out_dir.join("interface.rs"), code).expect("écriture de interface.rs");
}

/// `f` sur chaque élément, avec tous les cœurs ; les résultats dans l'ordre des éléments.
fn en_parallele<T: Sync, R: Send>(elements: &[T], f: impl Fn(&T) -> R + Sync) -> Vec<R> {
    use std::sync::Mutex;
    use std::sync::atomic::{AtomicUsize, Ordering};
    let coeurs = std::thread::available_parallelism().map_or(1, |n| n.get());
    let suivant = AtomicUsize::new(0);
    let resultats: Vec<Mutex<Option<R>>> = elements.iter().map(|_| Mutex::new(None)).collect();
    // Une erreur (`fail`) dans un fil arrête aussi la compilation, une fois les autres finis.
    std::thread::scope(|fils| {
        for _ in 0..coeurs.min(elements.len()) {
            fils.spawn(|| {
                while let Some((element, place)) = {
                    let i = suivant.fetch_add(1, Ordering::Relaxed);
                    elements.get(i).zip(resultats.get(i))
                } {
                    *place.lock().unwrap() = Some(f(element));
                }
            });
        }
    });
    resultats.into_iter().map(|r| r.into_inner().unwrap().expect("un résultat")).collect()
}

/// Une exposition écrite : son code dans chaque langue, et ce qu'il y a à signaler.
struct Ecrite {
    francais: String,
    traduits: Vec<String>,
    avis: Vec<String>,
}

/// Ce qui est long à calculer et ne dépend pas de la langue : gardé d'une langue à l'autre.
#[derive(Default)]
struct Calculs {
    mosaiques: HashMap<(PathBuf, u32), Rc<Mosaique>>,
    modeles: HashMap<(PathBuf, String), Rc<Modele>>,
}

/// La mosaïque d'une image, pour un tableau d'une largeur donnée.
struct Mosaique {
    hauteur: f32,
    cols: u32,
    rows: u32,
    palette: Vec<[u8; 3]>,
    cells: Vec<u8>,
}

/// Un modèle 3D mis debout et simplifié, et ce qu'en reçoit le navigateur.
struct Modele {
    maillage: mesh::Mesh,
    octets: Vec<u8>,
    bornes: [f32; 6],
}

impl Calculs {
    fn mosaique(&mut self, image: &Path, largeur: f32) -> Result<Rc<Mosaique>, String> {
        let cle = (image.to_owned(), largeur.to_bits());
        if let Some(m) = self.mosaiques.get(&cle) {
            return Ok(m.clone());
        }
        let image = image::open(image).map_err(|e| e.to_string())?.to_rgb8();
        let hauteur = largeur * image.height() as f32 / image.width().max(1) as f32;
        let (cols, rows, palette, cells) = mosaic::mosaic(&image, largeur, hauteur);
        let m = Rc::new(Mosaique { hauteur, cols, rows, palette, cells });
        self.mosaiques.insert(cle, m.clone());
        Ok(m)
    }

    fn modele(&mut self, chemin: &Path, haut: &str) -> Result<Rc<Modele>, String> {
        let cle = (chemin.to_owned(), haut.to_owned());
        if let Some(m) = self.modeles.get(&cle) {
            return Ok(m.clone());
        }
        let mut maillage = mesh::read(chemin)?;
        maillage.stand_up(haut);
        maillage.normalize();
        maillage.simplify(SCULPTURE_TRIANGLES);
        let (octets, bornes) = maillage.encode();
        let m = Rc::new(Modele { maillage, octets, bornes });
        self.modeles.insert(cle, m.clone());
        Ok(m)
    }
}

/// Une exposition en français et dans chaque langue de [`LANGUES`], dans cet ordre.
fn ecrire(data_dir: &Path, lue: &Lue, traductions: &[Traductions]) -> Ecrite {
    use std::hash::{Hash, Hasher};
    let Lue { chemin: name, slug, file } = lue;
    let mut calculs = Calculs::default();
    let mut avis = Vec::new();
    let sources = vec![PathBuf::from(name)];
    let francais = du_cache(data_dir, slug, cache_key(&sources, slug, file), |code| {
        let data = exhibition(code, &mut calculs, data_dir, name, slug, file);
        std::fs::write(data_dir.join(format!("{slug}.bin")), &data).expect("écriture des données");
        // Les textes longs, que le navigateur télécharge à la demande (ils ne sont pas
        // compilés dans le WebAssembly) : notices, artistes, bâtiment, fichier source.
        std::fs::write(data_dir.join(format!("{slug}.json")), texts_json(name, file)).expect("écriture des textes");
    });
    let mut traduits = Vec::new();
    for (langue, traductions) in LANGUES.iter().zip(traductions) {
        let Some(tr) = traductions.exposition(slug, file, &mut avis) else {
            traduits.push(francais.clone());
            continue;
        };
        let nom = format!("{slug}.{langue}");
        // Le fichier français compte aussi : l'éditeur du musée le reçoit dans toutes les langues.
        let sources = [sources.clone(), traductions.sources(slug)].concat();
        let mut noms = std::collections::hash_map::DefaultHasher::new();
        traductions.texte_noms.hash(&mut noms);
        traduits.push(du_cache(data_dir, &nom, cache_key(&sources, slug, &tr) ^ noms.finish(), |code| {
            exhibition(code, &mut calculs, data_dir, &traductions.chemin(slug), slug, &tr);
            std::fs::write(data_dir.join(format!("{nom}.json")), texts_json(name, &tr))
                .expect("écriture des textes traduits");
        }));
    }
    Ecrite { francais, traduits, avis }
}

/// Le code d'une exposition : repris du cache si elle a déjà été calculée avec exactement les
/// mêmes fichiers (pour l'autre cible, ou lors d'un déploiement précédent), sinon écrit par `calcul`.
fn du_cache(data_dir: &Path, nom: &str, cle: u64, calcul: impl FnOnce(&mut String)) -> String {
    let cache = cache_root().join(format!("{nom}-{cle:016x}"));
    if let Ok(code) = std::fs::read_to_string(cache.join("code.rs")) {
        for entry in std::fs::read_dir(cache.join("files")).into_iter().flatten().flatten() {
            std::fs::copy(entry.path(), data_dir.join(entry.file_name())).expect("copie depuis le cache");
        }
        return code;
    }
    let mut code = String::new();
    calcul(&mut code);
    save_to_cache(&cache, nom, &code, data_dir);
    code
}

/// Vérifie une exposition et écrit son code et ses données.
fn exhibition(
    out: &mut String,
    calculs: &mut Calculs,
    data_dir: &Path,
    name: &str,
    slug: &str,
    file: &File,
) -> Vec<u8> {
    let mut data = b"ARTN\x01\0\0\0".to_vec();
    if file.salles.is_empty() {
        fail(name, "il faut au moins une salle ([[salles]])".into());
    }
    let (rooms, index_of) = arteon_catalogue::plan(file).unwrap_or_else(|e| fail(name, e));
    let room_index = |salle: usize| salle.checked_sub(1).and_then(|i| index_of.get(i).copied());
    let mut artworks = String::new();
    let mut showcase = None;
    // Ce qui occupe chaque mur : (salle, mur, début, fin, titre).
    let mut spans: Vec<(usize, Side, f32, f32, String)> = Vec::new();
    for (index, art) in file.oeuvres.iter().enumerate() {
        let who = format!("l'œuvre « {} »", art.titre);
        let r = room_index(art.salle).unwrap_or_else(|| {
            fail(
                name,
                format!(
                    "{who} : salle = {}, mais les salles vont de 1 à {}",
                    art.salle,
                    file.salles.len()
                ),
            )
        });
        let room = &rooms[r];
        let side = Side::parse(&art.mur)
            .unwrap_or_else(|| fail(name, format!("{who} : mur = \"{}\", il faut nord, sud, est ou ouest (ou gauche, droite, fond)", art.mur)));
        let places = room.places(side);
        let (position, place) = match (art.position, art.place) {
            (Some(p), _) => (p, 0),
            (None, Some(p)) if (1..=places).contains(&p) => (room.place_position(side, p), p),
            (None, Some(p)) => fail(
                name,
                format!(
                    "{who} : place = {p}, mais le mur {} de cette salle a {places} place(s)",
                    side.french()
                ),
            ),
            (None, None) => fail(
                name,
                format!("{who} : il faut une place (1 à {places}) ou une position en mètres"),
            ),
        };

        let free = ["", "CC0", "Domaine public", "PD"];
        if !free.contains(&art.licence.trim())
            && (art.credit.trim().is_empty() || art.source.trim().is_empty())
        {
            fail(
                name,
                format!(
                    "{who} : licence = \"{}\" : il faut aussi credit (l'auteur de la photo) et source (l'adresse du fichier)",
                    art.licence
                ),
            );
        }
        let folder = format!("public/tableaux/{slug}");
        let path = Path::new(&folder).join(&art.image);
        if art.image.contains('/') || art.image.contains('\\') || !path.is_file() {
            fail(
                name,
                format!(
                    "{who} : l'image « {} » est introuvable dans {folder}/",
                    art.image
                ),
            );
        }
        let mosaique = calculs
            .mosaique(&path, art.largeur)
            .unwrap_or_else(|e| fail(name, format!("{who} : l'image « {} » ne peut pas être lue ({e})", art.image)));
        let height = mosaique.hauteur;
        let center = 1.8f32.max(0.5 + height / 2.0);
        if art.largeur < MIN_WIDTH || center + height / 2.0 > room.height - 0.25 {
            fail(
                name,
                format!(
                    "{who} : avec largeur = {}, le tableau ({:.2} × {height:.2} m) ne tient pas dans la hauteur de la salle ({} m)",
                    art.largeur, art.largeur, room.height
                ),
            );
        }
        // Le tableau, son cadre et son cartel à droite doivent tenir sur le mur, hors des portes.
        let (start, end) = (
            position - art.largeur / 2.0 - 0.1,
            position + art.largeur / 2.0 + 0.5,
        );
        let half = room.wall_length(side) / 2.0 - WALL;
        if start < -half || end > half {
            fail(
                name,
                format!(
                    "{who} : le tableau dépasse du mur {} de « {} » (place ou position trop près du bord)",
                    side.french(),
                    room.name
                ),
            );
        }
        if room
            .door_spans(side)
            .iter()
            .any(|&(a, b)| start < b && a < end)
        {
            fail(
                name,
                format!(
                    "{who} : le tableau est accroché sur une porte du mur {} de « {} »",
                    side.french(),
                    room.name
                ),
            );
        }
        if let Some((.., other)) = spans
            .iter()
            .find(|(rr, s, a, b, _)| *rr == r && *s == side && start < *b && *a < end)
        {
            fail(
                name,
                format!(
                    "« {other} » et « {} » se chevauchent sur le mur {} de « {} »",
                    art.titre,
                    side.french(),
                    room.name
                ),
            );
        }
        spans.push((r, side, start, end, art.titre.clone()));
        if file.exposition.vitrine.as_deref() == Some(art.image.as_str()) && showcase.is_none() {
            showcase = Some(index);
        }

        let Mosaique { cols, rows, palette, cells, .. } = &*mosaique;
        let offset = data.len();
        data.extend_from_slice(cells);
        let mut palette_code = String::new();
        for [r, g, b] in palette {
            let _ = write!(palette_code, "[{r}, {g}, {b}], ");
        }
        let _ = writeln!(
            artworks,
            "            Artwork {{ title: {:?}, slug: {:?}, artist: {:?}, year: {:?}, image: {:?}, technique: {:?}, collection: {:?}, note: {:?}, notice: {}, frame: Frame::{}, credit: Credit {{ author: {:?}, licence: {:?}, source: {:?} }}, \
             width: {:?}, height: {:?}, hook: Hook {{ room: {r}, side: Side::{:?}, position: {position:?}, center: {center:?}, place: {place} }}, \
             mosaic: Mosaic {{ cols: {cols}, rows: {rows}, palette: &[{palette_code}], offset: {offset} }} }},",
            art.titre.trim(),
            work_slug(&art.image),
            art.artiste
                .as_deref()
                .map(str::trim)
                .filter(|a| !a.is_empty()),
            art.annee.trim(),
            format!("{slug}/{}", art.image),
            art.technique.trim(),
            art.collection.trim(),
            art.note.trim(),
            notice_code(
                &art.description,
                &art.evocation,
                &art.histoire,
                &art.facture,
                &art.details,
                &art.themes,
                &art.anecdote
            ),
            frame_code(
                name,
                art.cadre.as_deref().unwrap_or(&file.exposition.cadre),
                &who
            ),
            art.credit.trim(),
            art.licence.trim(),
            art.source.trim(),
            art.largeur,
            (height * 1000.0).round() / 1000.0,
            side,
        );
    }
    if let Some(vitrine) = &file.exposition.vitrine
        && showcase.is_none()
    {
        fail(
            name,
            format!("vitrine = \"{vitrine}\" : aucune œuvre n'utilise cette image"),
        );
    }

    // Les sculptures : posées sur le sol de leur salle, loin des murs et des portes.
    let mut sculptures = String::new();
    let mut footprints: Vec<(usize, f32, f32, f32, String)> = Vec::new();
    for (number, sc) in file.sculptures.iter().enumerate() {
        let who = format!("la sculpture « {} »", sc.titre);
        let r = room_index(sc.salle).unwrap_or_else(|| {
            fail(
                name,
                format!(
                    "{who} : salle = {}, mais les salles vont de 1 à {}",
                    sc.salle,
                    file.salles.len()
                ),
            )
        });
        let room = &rooms[r];
        let path = Path::new("modeles").join(&sc.modele);
        if sc.modele.contains("..") || !path.is_file() {
            fail(
                name,
                format!(
                    "{who} : le modèle « {} » est introuvable dans modeles/",
                    sc.modele
                ),
            );
        }
        let model = calculs
            .modele(&path, sc.haut.trim())
            .unwrap_or_else(|e| fail(name, format!("{who} : modèle « {} » : {e}", sc.modele)));
        let Modele { maillage, octets: bytes, bornes: bounds } = &*model;
        let plinth = sc.socle.unwrap_or(if sc.hauteur < 1.2 { 0.9 } else { 0.4 });
        if !(0.1..=8.0).contains(&sc.hauteur) || !(0.0..=1.5).contains(&plinth) {
            fail(
                name,
                format!("{who} : hauteur de 0,1 à 8 m, socle de 0 à 1,5 m"),
            );
        }
        if plinth + sc.hauteur > room.height - 0.2 {
            fail(
                name,
                format!(
                    "{who} : avec son socle, elle touche le plafond de « {} »",
                    room.name
                ),
            );
        }
        // Le rayon de l'emprise au sol (socle compris).
        let radius = (bounds[3] - bounds[0]).max(bounds[5] - bounds[2]) * sc.hauteur / 2.0
            * std::f32::consts::SQRT_2
            + 0.15;
        let (x, z) = (room.x + sc.x, room.z + sc.z);
        let inside = (sc.x.abs() + radius) < room.width / 2.0 - WALL - 0.3
            && (sc.z.abs() + radius) < room.depth / 2.0 - WALL - 0.3;
        if !inside {
            fail(
                name,
                format!(
                    "{who} : trop près d'un mur de « {} » (x et z sont comptés depuis le centre de la salle)",
                    room.name
                ),
            );
        }
        for d in &room.doors {
            let (dx, dz) = room.point_on(d.side, d.position);
            if ((dx - x).powi(2) + (dz - z).powi(2)).sqrt() < radius + 1.6 {
                fail(
                    name,
                    format!("{who} : elle bloque une porte de « {} »", room.name),
                );
            }
        }
        if let Some((.., other)) = footprints.iter().find(|(rr, ox, oz, or, _)| {
            *rr == r && ((ox - x).powi(2) + (oz - z).powi(2)).sqrt() < or + radius + 0.6
        }) {
            fail(
                name,
                format!("« {other} » et « {} » sont trop proches", sc.titre),
            );
        }
        footprints.push((r, x, z, radius, sc.titre.clone()));
        let (color, roughness, metallic) = match sc.matiere.trim() {
            "marbre" => ([222, 217, 206], 0.45, 0.0),
            "platre" | "plâtre" => ([214, 207, 192], 0.85, 0.0),
            "pierre" => ([176, 166, 148], 0.9, 0.0),
            "bronze" => ([122, 86, 52], 0.4, 0.7),
            "or" => ([212, 175, 55], 0.3, 0.9),
            other if other.starts_with('#') => (couleur(other, &who).unwrap_or_else(|e| fail(name, e)), 0.6, 0.0),
            other => fail(
                name,
                format!(
                    "{who} : matiere = \"{other}\" : marbre, platre, pierre, bronze, or ou une couleur #rrggbb"
                ),
            ),
        };
        // Une vignette pour le catalogue, servie avec les données.
        let picture = format!("{slug}-sculpture-{}.png", number + 1);
        let tint = color.map(|v| v.saturating_add(18));
        if !data_dir.join(&picture).exists() {
            maillage.thumbnail(tint, 520).save(data_dir.join(&picture)).expect("écriture d'une vignette");
        }
        let offset = data.len();
        data.extend_from_slice(bytes);
        let _ = writeln!(
            sculptures,
            "            Sculpture {{ title: {:?}, slug: {:?}, artist: {:?}, year: {:?}, technique: {:?}, collection: {:?}, note: {:?}, notice: {}, image: {picture:?}, room: {r}, \
             x: {x:?}, z: {z:?}, height: {:?}, rotation: {:?}, plinth: {plinth:?}, radius: {radius:?}, color: {color:?}, \
             roughness: {roughness:?}, metallic: {metallic:?}, mesh: MeshRef {{ offset: {offset}, size: {}, bounds: {bounds:?} }} }},",
            sc.titre.trim(),
            work_slug(&sc.modele),
            sc.artiste.trim(),
            sc.annee.trim(),
            sc.technique.trim(),
            sc.collection.trim(),
            sc.note.trim(),
            notice_code(
                &sc.description,
                &sc.evocation,
                &sc.histoire,
                &sc.facture,
                &sc.details,
                &sc.themes,
                &sc.anecdote
            ),
            sc.hauteur,
            sc.rotation.to_radians(),
            bytes.len(),
        );
    }

    // Chaque œuvre a sa page (/<exposition>/oeuvres/<nom>) : les noms sont uniques.
    let mut slugs: Vec<(String, &str)> = Vec::new();
    let works = file
        .oeuvres
        .iter()
        .map(|o| (work_slug(&o.image), o.titre.as_str()))
        .chain(
            file.sculptures
                .iter()
                .map(|s| (work_slug(&s.modele), s.titre.as_str())),
        );
    for (s, title) in works {
        if let Some((_, other)) = slugs.iter().find(|(o, _)| *o == s) {
            fail(
                name,
                format!(
                    "« {other} » et « {title} » auraient la même page « {s} » : renommez l'image ou le modèle de l'une des deux"
                ),
            );
        }
        slugs.push((s, title));
    }
    // Un bloc [[artistes]] par nom, et chacun pour un artiste de l'exposition.
    let painters: Vec<&str> = file
        .oeuvres
        .iter()
        .map(|o| {
            o.artiste
                .as_deref()
                .unwrap_or(&file.exposition.artiste)
                .trim()
        })
        .chain(file.sculptures.iter().map(|s| s.artiste.trim()))
        .collect();
    for (i, a) in file.artistes.iter().enumerate() {
        let n = a.nom.trim();
        if file.artistes[..i].iter().any(|b| b.nom.trim() == n) {
            fail(name, format!("l'artiste « {n} » a deux blocs [[artistes]]"));
        }
        if !painters.contains(&n) {
            fail(
                name,
                format!(
                    "le bloc [[artistes]] « {n} » ne correspond à aucune œuvre : son nom doit être celui du champ artiste des œuvres"
                ),
            );
        }
    }

    let e = &file.exposition;
    let [ar, ag, ab] = couleur(&e.couleur, "couleur").unwrap_or_else(|e| fail(name, e));
    let _ = writeln!(
        out,
        "    Exhibition {{\n        slug: {slug:?},\n        source: text!(include_str!(concat!(env!(\"CARGO_MANIFEST_DIR\"), \"/expositions/{slug}.toml\"))),\n        short_name: {:?},\n        title: {:?},\n        artist: {:?},\n        artist_dates: {:?},\n        movement: {:?},\n        ephemeral: {},\n        kicker: {:?},\n        introduction: {:?},\n        accent: [{ar}, {ag}, {ab}],\n        showcase: {:?},\n        museum: {},\n        data_size: {},\n        rooms: &[",
        e.nom_court.trim(),
        e.titre.trim(),
        e.artiste.trim(),
        e.dates.trim(),
        e.mouvement.trim(),
        e.ephemere,
        e.accroche.trim(),
        e.introduction.trim(),
        showcase,
        file.musee.as_ref().map_or("None".to_owned(), |m| format!(
            "Some(Museum {{ name: {:?}, city: {:?}, architect: {:?}, built: {:?}, presentation: text!({:?}), here: text!({:?}) }})",
            m.nom.trim(),
            m.ville.trim(),
            m.architecte.trim(),
            m.construction.trim(),
            m.presentation.trim(),
            m.ici.trim()
        )),
        data.len(),
    );
    for room in &rooms {
        let mut doors = String::new();
        for d in &room.doors {
            let _ = write!(
                doors,
                "Door {{ side: Side::{:?}, position: {:?}, width: {:?} }}, ",
                d.side,
                d.position,
                d.width
            );
        }
        let _ = writeln!(
            out,
            "            Room {{ name: {:?}, theme: {:?}, walls: {:?}, x: {:?}, z: {:?}, width: {:?}, depth: {:?}, height: {:?}, corridor: {}, number: {}, doors: &[{doors}] }},",
            room.name.trim(),
            room.theme.trim(),
            room.walls,
            room.x,
            room.z,
            room.width,
            room.depth,
            room.height,
            room.corridor,
            room.number,
        );
    }
    out.push_str("        ],\n        artworks: &[\n");
    out.push_str(&artworks);
    out.push_str("        ],\n        sculptures: &[\n");
    out.push_str(&sculptures);
    out.push_str("        ],\n        artists: &[\n");
    for a in &file.artistes {
        let _ = writeln!(
            out,
            "            Artist {{ name: {:?}, life: text!({:?}), biography: text!({:?}), style: text!({:?}) }},",
            a.nom.trim(),
            a.vie.trim(),
            a.biographie.trim(),
            a.style.trim(),
        );
    }
    out.push_str("        ],\n    },\n");
    data
}
