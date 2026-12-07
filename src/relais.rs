//! Le relais vers Nuage, pour GitHub Actions, sans aucun secret dans GitHub.
//!
//! Chaque semaine, le workflow `.github/workflows/nuage.yml` fait les collections du monde,
//! Explorer, Musées et les catalogues des artistes, et les range sur Nuage (src/nuage.rs les
//! sert). Pour écrire sur Nuage, il faut un jeton lecture-écriture de l'application ARTEON :
//! il est dans la configuration Heroku (`NUAGE_WRITE_TOKEN`, sinon `NUAGE_TOKEN`, qui peut
//! n'être qu'en lecture) et n'en sort pas. Le workflow présente à la place
//! le jeton d'identité que GitHub signe pour chaque construction (OIDC, audience
//! `arteon`) ; le serveur vérifie la signature de GitHub, le dépôt, la branche et le
//! workflow, puis demande lui-même à Nuage :
//!
//! - `POST /nuage/liste` : les fichiers déjà sur Nuage (nom, taille, empreinte) ;
//! - `POST /nuage/lien?nom=site/…` : un lien signé pour envoyer un fichier, directement au
//!   stockage de Nuage. Seuls les noms sous `site/` sont permis ;
//! - `POST /nuage/liens` (`{"noms": [...]}`, 50 au plus) : les liens de plusieurs fichiers
//!   d'un coup (le bouclier de Paquets limite chaque adresse à 20 demandes par seconde).

use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

use jsonwebtoken::jwk::JwkSet;
use jsonwebtoken::{Algorithm, DecodingKey, Validation, decode, decode_header};
use paquets::prelude::*;
use paquets::serde_json::{self, Value, json};

const EMETTEUR: &str = "https://token.actions.githubusercontent.com";
const AUDIENCE: &str = "arteon";
/// Le seul workflow admis : celui des collections, sur la branche par défaut de ce dépôt.
const DEPOT: &str = "maxlestage/arteon";
const BRANCHE: &str = "refs/heads/master";
const WORKFLOW: &str = "maxlestage/arteon/.github/workflows/nuage.yml@refs/heads/master";

/// Les clés publiques de GitHub (gardées une heure).
fn cles() -> Option<JwkSet> {
    static CLES: OnceLock<Mutex<Option<(Instant, JwkSet)>>> = OnceLock::new();
    let garde = CLES.get_or_init(Default::default);
    if let Ok(g) = garde.lock() {
        if let Some((quand, cles)) = g.as_ref() {
            if quand.elapsed() < Duration::from_secs(3600) {
                return Some(cles.clone());
            }
        }
    }
    let texte = crate::api::client()
        .get(&format!("{EMETTEUR}/.well-known/jwks"))
        .call()
        .ok()?
        .into_body()
        .read_to_string()
        .ok()?;
    let cles: JwkSet = serde_json::from_str(&texte).ok()?;
    if let Ok(mut g) = garde.lock() {
        *g = Some((Instant::now(), cles.clone()));
    }
    Some(cles)
}

/// Le jeton présenté est-il celui du workflow des collections de ce dépôt ?
pub fn verifier(jeton: &str, cles: &JwkSet) -> Result<(), String> {
    let entete = decode_header(jeton).map_err(|e| format!("jeton illisible ({e})"))?;
    let kid = entete.kid.ok_or("jeton sans clé")?;
    let cle = cles.find(&kid).ok_or("clé inconnue de GitHub")?;
    let cle = DecodingKey::from_jwk(cle).map_err(|e| format!("clé illisible ({e})"))?;
    let mut validation = Validation::new(Algorithm::RS256);
    validation.set_audience(&[AUDIENCE]);
    validation.set_issuer(&[EMETTEUR]);
    let donnees = decode::<Value>(jeton, &cle, &validation).map_err(|e| format!("jeton refusé ({e})"))?;
    let c = &donnees.claims;
    let champ = |nom: &str| c[nom].as_str().unwrap_or("").to_ascii_lowercase();
    if champ("repository") != DEPOT || champ("ref") != BRANCHE || champ("job_workflow_ref") != WORKFLOW {
        return Err("ce jeton n'est pas celui du workflow des collections".into());
    }
    Ok(())
}

fn refus(code: u16, message: &str) -> Response {
    Response::new()
        .status(code)
        .content_type("application/json; charset=utf-8")
        .send(json!({ "erreur": message }).to_string())
}

/// Le jeton de la demande vérifié, puis l'appel à Nuage (dans un fil à part : ureq attend).
async fn relayer(req: Request, appel: impl FnOnce(&str, &str) -> Result<String, String> + Send + 'static) -> Response {
    let Some(jeton) = req
        .header("authorization")
        .and_then(|h| h.strip_prefix("Bearer ").or_else(|| h.strip_prefix("bearer ")))
        .map(str::to_owned)
    else {
        return refus(401, "il faut le jeton OIDC de GitHub Actions (audience arteon)");
    };
    let Some(nuage) = ["NUAGE_WRITE_TOKEN", "NUAGE_TOKEN"]
        .iter()
        .find_map(|v| std::env::var(v).ok().filter(|t| !t.trim().is_empty()))
    else {
        return refus(503, "pas de NUAGE_WRITE_TOKEN dans la configuration de l'application");
    };
    let base = std::env::var("ARTEON_NUAGE_URL")
        .unwrap_or_else(|_| "https://nuage-f48a8945f31c.herokuapp.com".to_owned())
        .trim_end_matches('/')
        .to_owned();
    let resultat = tokio::task::spawn_blocking(move || {
        let cles = cles().ok_or((503, "les clés de GitHub ne répondent pas".to_owned()))?;
        verifier(&jeton, &cles).map_err(|e| (403, e))?;
        appel(&base, &nuage).map_err(|e| (502, e))
    })
    .await;
    match resultat {
        Ok(Ok(corps)) => Response::new().content_type("application/json; charset=utf-8").send(corps),
        Ok(Err((code, message))) => refus(code, &message),
        Err(_) => refus(500, "le relais a échoué"),
    }
}

/// Une réponse de Nuage, ou son refus (avec ce que Nuage en dit, aussi dans le journal).
fn nuage(requete: Result<ureq::http::Response<ureq::Body>, ureq::Error>) -> Result<String, String> {
    match requete {
        Ok(r) if r.status().is_success() => {
            r.into_body().with_config().limit(256 << 20).read_to_string().map_err(|e| e.to_string())
        }
        Ok(r) => {
            let code = r.status().as_u16();
            let texte = r.into_body().read_to_string().unwrap_or_default();
            let message = format!("Nuage {code} : {}", texte.chars().take(300).collect::<String>());
            eprintln!("relais : {message}");
            Err(message)
        }
        Err(e) => {
            eprintln!("relais : Nuage : {e}");
            Err(format!("Nuage : {e}"))
        }
    }
}

/// Un nom permis : sous `site/`, sans détour.
fn permis(nom: &str) -> bool {
    nom.starts_with("site/") && !nom.contains("..") && !nom.contains("//")
}

/// Le lien signé de Nuage pour envoyer un fichier.
fn lien(base: &str, jeton: &str, nom: &str) -> Result<String, String> {
    let chemin: Vec<String> = nom.split('/').map(crate::api::encoder).collect();
    nuage(
        crate::api::client()
            .post(&format!("{base}/v1/files/{}", chemin.join("/")))
            .config()
            .http_status_as_error(false)
            .build()
            .header("Authorization", &format!("Bearer {jeton}"))
            .send_empty(),
    )
}

/// Les routes du relais.
pub fn routes(app: &mut App) {
    app.post("/nuage/liste", |req: Request| async move {
        // Un préfixe (`?prefix=site/monde/v/`) : la liste entière ne tient plus dans les
        // trente secondes que Heroku laisse à une réponse.
        let prefixe = req.query("prefix").map(|p| p.into_owned()).unwrap_or_default();
        if !prefixe.is_empty() && !permis(&prefixe) {
            return refus(400, "seuls les préfixes sous site/ sont permis");
        }
        relayer(req, move |base, jeton| {
            let filtre = if prefixe.is_empty() { String::new() } else { format!("?prefix={}", crate::api::encoder(&prefixe)) };
            nuage(
                crate::api::client()
                    .get(&format!("{base}/v1/files{filtre}"))
                    .config()
                    .http_status_as_error(false)
                    .build()
                    .header("Authorization", &format!("Bearer {jeton}"))
                    .call(),
            )
        })
        .await
    });
    app.post("/nuage/lien", |req: Request| async move {
        let nom = req.query("nom").map(|n| n.into_owned()).unwrap_or_default();
        if !permis(&nom) {
            return refus(400, "seuls les fichiers sous site/ sont permis");
        }
        relayer(req, move |base, jeton| lien(base, jeton, &nom)).await
    });
    app.post("/nuage/liens", |req: Request| async move {
        let noms: Vec<String> = match req.bytes().await.ok().and_then(|b| serde_json::from_slice::<Value>(&b).ok()) {
            Some(v) => v["noms"].as_array().into_iter().flatten().filter_map(|n| n.as_str().map(str::to_owned)).collect(),
            None => return refus(400, "il faut {\"noms\": [...]}"),
        };
        if noms.is_empty() || noms.len() > 50 || !noms.iter().all(|n| permis(n)) {
            return refus(400, "de 1 à 50 noms, tous sous site/");
        }
        relayer(req, move |base, jeton| {
            // Huit à la fois : Nuage répond vite, et la demande tient sous les 30 secondes de Heroku.
            let mut liens = serde_json::Map::new();
            for paquet in noms.chunks(8) {
                let resultats: Vec<(String, Result<String, String>)> = std::thread::scope(|s| {
                    let fils: Vec<_> = paquet
                        .iter()
                        .map(|nom| (nom.clone(), s.spawn(move || lien(base, jeton, nom))))
                        .collect();
                    fils.into_iter()
                        .map(|(nom, f)| (nom, f.join().unwrap_or_else(|_| Err("fil arrêté".into()))))
                        .collect()
                });
                for (nom, r) in resultats {
                    let valeur = r.and_then(|t| serde_json::from_str::<Value>(&t).map_err(|e| e.to_string()))?;
                    liens.insert(nom, valeur);
                }
            }
            Ok(json!({ "liens": liens }).to_string())
        })
        .await
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_token_not_signed_by_github_is_refused() {
        let cles: JwkSet = serde_json::from_str(r#"{"keys":[]}"#).unwrap();
        assert!(verifier("pas.un.jeton", &cles).is_err());
        // Un vrai format de jeton, mais une clé que GitHub n'a pas.
        let faux = "eyJhbGciOiJSUzI1NiIsImtpZCI6ImluY29ubnVlIn0.eyJyZXBvc2l0b3J5IjoibWF4bGVzdGFnZS9BUlRFT04ifQ.c2lnbmF0dXJl";
        assert_eq!(verifier(faux, &cles), Err("clé inconnue de GitHub".to_owned()));
    }
}
