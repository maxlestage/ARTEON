//! Ce que l'application Heroku ne peut pas contenir, lu sur Nuage.
//!
//! Les collections du monde (`/monde/`, des dizaines de milliers de vignettes), les pages
//! Explorer et Musées (`/explorer/`, `/musees/`, dans chaque langue) et les catalogues
//! complets des artistes (`/api/…`) pèsent près d'un gigaoctet : bien plus que les 500 Mo
//! d'une application Heroku. Ils sont faits chaque semaine par GitHub Actions
//! (`.github/workflows/nuage.yml`) et rangés sur Nuage, le stockage d'ARTEON sur Heroku,
//! sous `site/<chemin>`. Le serveur les sert à leur adresse habituelle : une adresse de ces
//! dossiers qu'aucune route ne connaît est lue sur Nuage (lien signé, puis les octets), avec
//! le jeton `NUAGE_TOKEN` de l'application Heroku. Sans jeton, rien ne change (404).

use std::collections::HashMap;
use std::sync::{Arc, Mutex, OnceLock};
use std::time::{Duration, Instant};

use arteon::langue::Lang;
use paquets::prelude::*;
use paquets::serde_json;

/// Les dossiers du site rangés sur Nuage (après la langue : `/en/explorer/`).
const DOSSIERS: [&str; 4] = ["monde", "musees", "explorer", "api"];
/// Les fichiers gardés en mémoire : au plus 8 Mo chacun, 96 Mo en tout, dix minutes.
const PETIT: usize = 8 << 20;
const MEMOIRE: usize = 96 << 20;
const DUREE: Duration = Duration::from_secs(600);

/// Le nom sur Nuage d'une adresse du site, si elle est dans un de ces dossiers ; `Err` avec
/// l'adresse à suivre pour un dossier écrit sans « / » final (`/explorer` → `/explorer/`).
pub fn name_for(path: &str) -> Option<Result<String, String>> {
    let rest = path.trim_start_matches('/');
    if rest.contains("..") || rest.contains("//") {
        return None;
    }
    let sans_langue = Lang::ALL
        .iter()
        .filter(|l| !l.prefix().is_empty())
        .find_map(|l| rest.strip_prefix(l.code()).and_then(|r| r.strip_prefix('/')))
        .unwrap_or(rest);
    let dossier = sans_langue.split('/').next().unwrap_or("");
    if !DOSSIERS.contains(&dossier) {
        return None;
    }
    if rest.ends_with('/') {
        return Some(Ok(format!("site/{rest}index.html")));
    }
    let dernier = rest.rsplit('/').next().unwrap_or("");
    if !dernier.contains('.') {
        return Some(Err(format!("{path}/")));
    }
    Some(Ok(format!("site/{rest}")))
}

/// Le type d'un fichier d'après son nom.
fn type_of(name: &str) -> &'static str {
    match name.rsplit('.').next().unwrap_or("") {
        "html" => "text/html; charset=utf-8",
        "js" | "mjs" => "text/javascript; charset=utf-8",
        "css" => "text/css; charset=utf-8",
        "json" => "application/json; charset=utf-8",
        "webp" => "image/webp",
        "jpg" | "jpeg" => "image/jpeg",
        "png" => "image/png",
        "svg" => "image/svg+xml",
        "gz" => "application/gzip",
        "txt" => "text/plain; charset=utf-8",
        _ => "application/octet-stream",
    }
}

#[derive(Default)]
struct Memoire {
    fichiers: HashMap<String, (Instant, Option<Arc<Vec<u8>>>)>,
    octets: usize,
}

fn memoire() -> &'static Mutex<Memoire> {
    static M: OnceLock<Mutex<Memoire>> = OnceLock::new();
    M.get_or_init(Default::default)
}

/// L'adresse de Nuage et le jeton de lecture de l'application, s'il y en a un.
pub(crate) fn config() -> Option<(String, String)> {
    let jeton = std::env::var("NUAGE_TOKEN").ok().filter(|t| !t.is_empty())?;
    let base = std::env::var("ARTEON_NUAGE_URL")
        .unwrap_or_else(|_| "https://nuage-f48a8945f31c.herokuapp.com".to_owned())
        .trim_end_matches('/')
        .to_owned();
    Some((base, jeton))
}

/// Les octets d'un fichier de Nuage (`None` : absent, ou Nuage n'a pas répondu).
pub(crate) fn lire(base: &str, jeton: &str, name: &str) -> Option<Arc<Vec<u8>>> {
    if let Ok(m) = memoire().lock() {
        if let Some((quand, gardé)) = m.fichiers.get(name) {
            if quand.elapsed() < DUREE {
                return gardé.clone();
            }
        }
    }
    let chemin: Vec<String> = name.split('/').map(crate::api::encoder).collect();
    let url = format!("{base}/v1/files/{}?link", chemin.join("/"));
    let reponse = crate::api::client()
        .get(&url)
        .header("Authorization", &format!("Bearer {jeton}"))
        .call();
    let lu = match reponse {
        Ok(r) => r
            .into_body()
            .read_to_string()
            .ok()
            .and_then(|texte| serde_json::from_str::<serde_json::Value>(&texte).ok())
            .and_then(|v| v["url"].as_str().map(str::to_owned))
            .and_then(|lien| {
                let mut octets = Vec::new();
                use std::io::Read;
                crate::api::client()
                    .get(&lien)
                    .call()
                    .ok()?
                    .into_body()
                    .into_reader()
                    .take(256 << 20)
                    .read_to_end(&mut octets)
                    .ok()?;
                Some(Arc::new(octets))
            }),
        // Absent : on le retient aussi, pour ne pas redemander à chaque visite.
        Err(ureq::Error::StatusCode(404)) => None,
        Err(e) => {
            eprintln!("nuage : {name} : {e}");
            return None;
        }
    };
    if let Ok(mut m) = memoire().lock() {
        let taille = lu.as_ref().map_or(0, |o| o.len());
        if taille <= PETIT {
            if m.octets + taille > MEMOIRE {
                *m = Memoire::default();
            }
            m.octets += taille;
            m.fichiers.insert(name.to_owned(), (Instant::now(), lu.clone()));
        }
    }
    lu
}

/// La réponse pour une adresse rangée sur Nuage, ou `None` si elle n'y est pas (ou si
/// l'application n'a pas de jeton) : la page « introuvable » s'affiche alors.
pub async fn serve(req: &Request) -> Option<Response> {
    if req.method() != Method::GET && req.method() != Method::HEAD {
        return None;
    }
    let (base, jeton) = config()?;
    let name = match name_for(req.path())? {
        Ok(name) => name,
        Err(suite) => {
            return Some(Response::new().status(301).header("location", suite.as_str()).send(""));
        }
    };
    let cherche = name.clone();
    let octets = tokio::task::spawn_blocking(move || lire(&base, &jeton, &cherche)).await.ok()??;
    // Les pages et les données changent chaque semaine ; les vignettes et les catalogues
    // compressés, presque jamais.
    let garder = if name.ends_with(".html") || name.ends_with(".json") || name.ends_with(".js") || name.ends_with(".css") {
        "public, max-age=600"
    } else {
        "public, max-age=86400"
    };
    Some(
        Response::new()
            .content_type(type_of(&name))
            .header("cache-control", garder)
            .send(octets.as_ref().clone()),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_big_folders_are_read_on_nuage() {
        assert_eq!(name_for("/monde/donnees/index.json"), Some(Ok("site/monde/donnees/index.json".into())));
        assert_eq!(name_for("/en/explorer/"), Some(Ok("site/en/explorer/index.html".into())));
        assert_eq!(name_for("/de/musees"), Some(Err("/de/musees/".into())));
        assert_eq!(name_for("/api/van-gogh.json.gz"), Some(Ok("site/api/van-gogh.json.gz".into())));
        assert_eq!(name_for("/van-gogh/oeuvres/iris"), None);
        assert_eq!(name_for("/monde/../secret"), None);
        assert_eq!(name_for("/mondes/x.json"), None);
    }
}
