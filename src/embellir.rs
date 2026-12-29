//! Ce que la moisson des collections ajoute aux pages du site.
//!
//! Sur GitHub Pages, outils/monde_web.py retouchait les pages exportées : les entrées
//! Collections, Musées et Explorer de l'accueil, le nombre de toutes les œuvres de chaque
//! exposition, l'annonce et la section des œuvres liées, les puces de la visite 3D, et les
//! chiffres du musée entier (œuvres et artistes des collections compris). Sur Heroku, le
//! serveur fait ses pages lui-même : monde_web.py écrit ces mêmes ajouts en données
//! (`monde/donnees/pages.json`, rangé sur Nuage chaque semaine), et ce module les ajoute
//! aux pages au moment de les servir. Sans ces données, les pages restent telles quelles.

use std::sync::{Arc, OnceLock, RwLock};
use std::time::Duration;

use arteon::langue::Lang;
use paquets::prelude::*;
use paquets::vitesse::Middleware;
use paquets::serde_json::{self, Value};

fn donnees() -> &'static RwLock<Option<Arc<Value>>> {
    static D: OnceLock<RwLock<Option<Arc<Value>>>> = OnceLock::new();
    D.get_or_init(Default::default)
}

/// Lit `pages.json` sur Nuage au démarrage, puis toutes les dix minutes (dans un fil à part).
pub fn demarrer() {
    if crate::nuage::config().is_none() {
        return;
    }
    std::thread::spawn(|| {
        loop {
            let lu = crate::nuage::config()
                .and_then(|(base, jeton)| crate::nuage::lire(&base, &jeton, "site/monde/donnees/pages.json"))
                .and_then(|octets| serde_json::from_slice::<Value>(&octets).ok());
            let attente = match lu {
                Some(v) => {
                    if let Ok(mut d) = donnees().write() {
                        *d = Some(Arc::new(v));
                    }
                    600
                }
                // Nuage ne répond pas (le serveur démarre, Nuage s'éveille) : bientôt un autre essai.
                None => 30,
            };
            std::thread::sleep(Duration::from_secs(attente));
        }
    });
}

fn courant() -> Option<Arc<Value>> {
    donnees().read().ok()?.clone()
}

/// Les œuvres et les artistes du musée entier (collections du monde comprises), s'ils sont connus.
pub fn chiffres() -> Option<(usize, usize)> {
    let d = courant()?;
    let c = &d["chiffres"];
    Some((c["oeuvres"].as_u64()? as usize, c["artistes"].as_u64()? as usize))
}

/// Un nombre écrit à la manière de la langue : 165 671, 165,671, 165.671.
pub fn nombre(n: usize, lang: Lang) -> String {
    let chiffres = n.to_string();
    let sep = match lang {
        Lang::En => ",",
        Lang::De => ".",
        _ => "\u{202f}",
    };
    let mut out = String::new();
    for (i, c) in chiffres.chars().enumerate() {
        if i > 0 && (chiffres.len() - i) % 3 == 0 {
            out.push_str(sep);
        }
        out.push(c);
    }
    out
}

/// Le middleware : les pages HTML reçoivent les ajouts de leur langue.
pub fn middleware() -> impl Middleware {
    |req: Request, next: Next| async move {
        let path = req.path().to_owned();
        let mut res = next.run(req).await;
        let html = res.status_code() == StatusCode::OK
            && res
                .headers()
                .get("content-type")
                .and_then(|v| v.to_str().ok())
                .is_some_and(|t| t.starts_with("text/html"));
        ouvrir(&path, &mut res, html);
        let Some(d) = courant().filter(|_| html) else {
            return res;
        };
        let corps = std::mem::take(res.body_mut());
        let Ok(octets) = corps.to_bytes().await else {
            return res;
        };
        let texte = String::from_utf8_lossy(&octets).into_owned();
        let neuf = embellir(&path, texte, &d);
        res.headers_mut().remove("content-length");
        *res.body_mut() = neuf.into();
        res
    }
}

/// Les gardes du serveur, ouvertes juste ce qu'il faut (GitHub Pages n'en pose pas) : les pages en direct
/// (public/direct/) demandent elles-mêmes les listes et les fiches des musées, et la galerie (visite/) est une
/// page dans une page, avec son script et son WebAssembly.
fn ouvrir(path: &str, res: &mut Response, html: bool) {
    if path.starts_with("/visite/") {
        res.set_header("content-security-policy", "default-src 'self'; script-src 'self' 'unsafe-inline' 'wasm-unsafe-eval'; \
             style-src 'self' 'unsafe-inline'; img-src 'self' https: data: blob:; connect-src 'self' https:; object-src 'none'; \
             base-uri 'self'; frame-ancestors 'self'");
        res.set_header("x-frame-options", "SAMEORIGIN");
        res.set_header("permissions-policy", "xr-spatial-tracking=(self), fullscreen=(self)");
    } else if path.starts_with("/direct/") {
        res.set_header("content-security-policy", "default-src 'self'; connect-src 'self' https:; object-src 'none'");
    } else if html && let Some(regles) = res.get_header("content-security-policy").map(|r| r.replace("connect-src 'self'", "connect-src 'self' https:")) {
        res.set_header("content-security-policy", regles);
    }
}

/// Les ajouts d'une page, d'après son adresse.
pub fn embellir(path: &str, mut html: String, d: &Value) -> String {
    let rest = path.trim_matches('/');
    let (lang, rest) = Lang::ALL
        .iter()
        .filter(|l| !l.prefix().is_empty())
        .find_map(|l| {
            let code = l.code();
            if rest == code {
                Some((*l, ""))
            } else {
                rest.strip_prefix(code).and_then(|r| r.strip_prefix('/')).map(|r| (*l, r))
            }
        })
        .unwrap_or((Lang::Fr, rest));
    let blocs = &d["langues"][lang.code()];
    if blocs.is_null() {
        return html;
    }
    let css = r#"<link rel="stylesheet" href="/monde/app.css"/>"#;
    let expositions = &blocs["expositions"];
    let mut parts = rest.split('/');
    let (premier, second) = (parts.next().unwrap_or(""), parts.next());
    if rest.is_empty() {
        // L'accueil : les entrées des collections, et toutes les œuvres de chaque exposition.
        if let Some(entree) = blocs["accueil"].as_str() {
            if !html.contains("monde-entrees") {
                // Avant les expositions éphémères, sinon avant toutes les expositions.
                let repere = [r#"<section class="exhibitions ephemeral""#, r#"<section class="exhibitions""#]
                    .into_iter()
                    .find(|r| html.contains(r));
                if let Some(repere) = repere {
                    inserer_avant(&mut html, repere, entree);
                }
            }
        }
        if let (Some(mot), Some(en3d), Some(liste)) = (blocs["mot"].as_str(), blocs["en3d"].as_str(), expositions.as_object()) {
            for (slug, e) in liste {
                if let Some(total) = e["total"].as_str() {
                    carte(&mut html, slug, mot, en3d, total);
                }
            }
        }
    } else if let Some(e) = expositions.get(premier) {
        match second {
            None => {
                if let Some(b) = e["presentation"].as_str() {
                    if !html.contains("monde-liees") {
                        inserer_avant(&mut html, r#"<section class="building""#, b);
                    }
                }
            }
            Some("oeuvres") if parts.next().is_none() => {
                if let (Some(section), Some(annonce)) = (e["section"].as_str(), e["annonce"].as_str()) {
                    if !html.contains(r#"id="oeuvres-liees""#) {
                        inserer_avant(&mut html, "</main>", section);
                        if let Some(i) = html.find("</h1>") {
                            html.insert_str(i + 5, annonce);
                        }
                        inserer_avant(&mut html, "</body>", r#"<script type="module" src="/monde/liees.js"></script>"#);
                    }
                }
            }
            Some("galerie") => {
                let n = e["liees"].as_u64().unwrap_or(0) as usize;
                if n < 120 {
                    html = puces(&html, n);
                }
            }
            _ => {}
        }
    } else if second == Some("galerie") && arteon::langue::exhibitions(lang).iter().any(|e| e.slug == premier) {
        // Une exposition sans œuvre liée : la visite n'a que son accrochage.
        html = puces(&html, 0);
    }
    if !html.contains("/monde/app.css") && (html.contains("monde-entrees") || html.contains("monde-liees") || html.contains("oeuvres-liees")) {
        inserer_avant(&mut html, "</head>", css);
    }
    html
}

fn inserer_avant(html: &mut String, repere: &str, bloc: &str) {
    if let Some(i) = html.find(repere) {
        html.insert_str(i, bloc);
    }
}

/// La carte d'une exposition sur l'accueil : « 12 œuvres · » devient « 1 234 œuvres · 12 en 3D · ».
fn carte(html: &mut String, slug: &str, mot: &str, en3d: &str, total: &str) {
    let id = format!(r#"id="{slug}""#);
    let mut depart = 0;
    while let Some(k) = html[depart..].find(&id).map(|k| k + depart) {
        depart = k + id.len();
        let debut_balise = html[..k].rfind('<').unwrap_or(0);
        if !html[debut_balise..].starts_with(r#"<article class="ex-card"#) {
            continue;
        }
        let Some(t) = html[k..].find(r#"<p class="tag">"#).map(|t| t + k + r#"<p class="tag">"#.len()) else {
            return;
        };
        let chiffres: String = html[t..].chars().take_while(char::is_ascii_digit).collect();
        let suite = format!(" {mot} · ");
        if chiffres.is_empty() || !html[t + chiffres.len()..].starts_with(&suite) {
            return;
        }
        let neuf = format!("{total} {mot} · {chiffres} {en3d} · ");
        html.replace_range(t..t + chiffres.len() + suite.len(), &neuf);
        return;
    }
}

/// Les puces « Œuvres dans la visite » de la galerie 3D, ramenées aux œuvres liées qui
/// existent (comme `puces_de_visite` de outils/monde_web.py).
fn puces(html: &str, n: usize) -> String {
    let mut out = String::with_capacity(html.len());
    let mut vues: Vec<usize> = Vec::new();
    let mut reste = html;
    while let Some(i) = reste.find(r#"<a class="chip"#) {
        out.push_str(&reste[..i]);
        let a = &reste[i..];
        let (Some(fin), Some(ouvre)) = (a.find("</a>"), a.find('>')) else {
            out.push_str(a);
            return out;
        };
        let balise = &a[..=ouvre];
        let texte = &a[ouvre + 1..fin];
        let valeur = balise
            .split(r#"data-oeuvres=""#)
            .nth(1)
            .and_then(|v| v.split('"').next())
            .and_then(|v| v.parse::<usize>().ok());
        match valeur {
            Some(v) => {
                vues.push(v);
                if v == 0 || v <= n {
                    out.push_str(&a[..fin + 4]);
                } else {
                    let precedentes = vues[..vues.len() - 1].iter().any(|&p| p > 0 && p >= n);
                    if !(n == 0 || precedentes) {
                        out.push_str(balise);
                        out.push_str(&texte.replacen(&format!("+ {v} "), &format!("+ {n} "), 1));
                        out.push_str("</a>");
                    }
                }
            }
            None => out.push_str(&a[..fin + 4]),
        }
        reste = &a[fin + 4..];
    }
    out.push_str(reste);
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use paquets::serde_json::json;

    #[test]
    fn the_harvest_additions_reach_the_pages() {
        let d = json!({"chiffres": {"oeuvres": 165671, "artistes": 50118}, "langues": {"fr": {
            "accueil": "<div class=\"monde-entrees\">E</div>", "mot": "œuvres", "en3d": "en 3D",
            "expositions": {"monet": {"liees": 4, "total": "19", "presentation": "<section class=\"monde-liees\">P</section>",
                "section": "<section id=\"oeuvres-liees\">S</section>", "annonce": "<p>A</p>"}}}}});
        let accueil = r#"<head></head><article class="ex-card x" id="monet"><p class="tag">15 œuvres · 4 salles</p></article><section class="exhibitions ephemeral">"#;
        let a = embellir("/", accueil.into(), &d);
        assert!(a.contains("monde-entrees") && a.contains("19 œuvres · 15 en 3D · 4 salles") && a.contains("/monde/app.css"));
        let p = embellir("/monet", "<head></head><section class=\"building\">".into(), &d);
        assert!(p.contains("monde-liees\">P</section><section class=\"building\""));
        let o = embellir("/monet/oeuvres", "<head></head><h1>T</h1><main></main></body>".into(), &d);
        assert!(o.contains("<h1>T</h1><p>A</p>") && o.contains("S</section></main>") && o.contains("liees.js"));
        let g = r##"<a class="chip" href="#" data-oeuvres="0">10</a><a class="chip" href="#" data-oeuvres="12">10 + 12 des collections</a><a class="chip" href="#" data-oeuvres="24">10 + 24 des collections</a>"##;
        let gg = embellir("/monet/galerie", g.into(), &d);
        assert_eq!(gg, r##"<a class="chip" href="#" data-oeuvres="0">10</a><a class="chip" href="#" data-oeuvres="12">10 + 4 des collections</a>"##);
        assert_eq!(nombre(165671, Lang::Fr), "165\u{202f}671");
        assert_eq!(nombre(165671, Lang::En), "165,671");
        assert_eq!(nombre(1234567, Lang::De), "1.234.567");
    }
}
