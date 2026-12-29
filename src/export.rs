//! `cargo run --release -- export dist` : tout le site en fichiers statiques, pour
//! GitHub Pages ou n'importe quel hébergeur statique.
//!
//! Chaque page est rendue par l'application elle-même, à travers le client de test en
//! mémoire de Paquets (`app.test()`) : le site exporté est identique au serveur.
//! `BASE_PATH` (par exemple `/ARTEON`) préfixe tous les liens absolus, car un site de
//! projet GitHub Pages est servi sous `https://<compte>.github.io/<dépôt>/`.

use std::io;
use std::path::{Path, PathBuf};

use arteon::langue::Lang;
use paquets::App;

use crate::routes;

/// Écrit le site dans `out`, avec les liens derrière `base` (`""` ou `/ARTEON`).
/// Renvoie le nombre de fichiers écrits.
pub async fn export(mut app: App, out: &Path, base: &str) -> io::Result<usize> {
    let base = normalize_base(base);
    let out = std::path::absolute(out)?;
    if !Path::new("pkg").is_dir() {
        return Err(io::Error::other(
            "pkg/ est absent : compiler d'abord les îlots WebAssembly (voir le README), \
             sinon la galerie 3D ne s'afficherait pas",
        ));
    }
    // Des fichiers statiques n'ont pas de serveur à protéger, et l'export demande toutes
    // les pages d'un coup (la limite de débit l'arrêterait).
    app.security(None);
    let client = app.test().await;

    let mut written = 0;
    let mut write = |path: &str, bytes: &[u8]| -> io::Result<()> {
        let file = out.join(path.trim_start_matches('/'));
        if let Some(parent) = file.parent() {
            std::fs::create_dir_all(parent)?;
        }
        std::fs::write(file, bytes)?;
        written += 1;
        Ok(())
    };

    let pages = routes();
    for route in &pages {
        let route = route.as_str();
        let res = client.get(route).await;
        if res.status() != 200 {
            return Err(io::Error::other(format!(
                "GET {route} : {} au lieu de 200",
                res.status()
            )));
        }
        let html = res.text();
        // La présentation et la galerie de chaque exposition contiennent une scène 3D :
        // sans le bundle, elles resteraient vides.
        let is_scene = route.ends_with("/editeur")
            || (route.ends_with("/galerie") && !crate::visite_prete())
            || arteon::artworks::EXHIBITIONS
                .iter()
                .any(|e| route == format!("/{}", e.slug));
        if is_scene && !html.contains("/pkg/") {
            return Err(io::Error::other(format!(
                "GET {route} : la page ne charge pas les îlots"
            )));
        }
        let file = if route == "/" {
            "index.html".to_owned()
        } else {
            format!("{route}/index.html")
        };
        write(&file, with_base(&html, &base, &pages).as_bytes())?;
    }

    // La page « introuvable », servie par GitHub Pages pour toute adresse inconnue.
    let res = client.get("/cette-page-n-existe-pas").await;
    if res.status() != 404 {
        return Err(io::Error::other(format!(
            "la page 404 répond {}",
            res.status()
        )));
    }
    // GitHub Pages ne sert qu'un 404.html, quelle que soit la langue de l'adresse : celui du
    // français, qui se remplace lui-même par celui de la langue quand l'adresse commence par
    // /en/, /es/, /de/… (l'adresse reste celle que le visiteur a demandée).
    let autres: Vec<&str> = Lang::ALL.iter().filter(|l| !l.prefix().is_empty()).map(|l| l.code()).collect();
    for lang in &autres {
        let page = client.get(&format!("/{lang}/cette-page-n-existe-pas")).await;
        if page.status() == 404 {
            write(&format!("{lang}/404.html"), with_base(&page.text(), &base, &pages).as_bytes())?;
        }
    }
    let script = format!(
        "<script>(function(){{var m=location.pathname.slice({len}).match(/^\\/({codes})\\//);\
         if(m&&document.documentElement.lang!==m[1])fetch(\"{base}/\"+m[1]+\"/404.html\").then(function(r){{return r.ok?r.text():null}})\
         .then(function(h){{if(h){{document.open();document.write(h);document.close()}}}})}})();</script></head>",
        len = base.len(),
        codes = autres.join("|")
    );
    let html = with_base(&res.text(), &base, &pages).replacen("</head>", &script, 1);
    write("404.html", html.as_bytes())?;

    // Les fichiers statiques (`public/` : les images des tableaux, servies à `/…`), le
    // bundle du navigateur (`pkg/` : les îlots compilés en WebAssembly).
    // Et les données des expositions (`donnees/` : mosaïques, sculptures, vignettes).
    for (folder, prefix) in [
        ("public", ""),
        ("pkg", "pkg/"),
        (arteon::artworks::DATA_DIR, "donnees/"),
        // La galerie du nouveau moteur (outils/visite.sh), si elle a été préparée.
        ("visite", "visite/"),
    ] {
        if folder == "visite" && !crate::visite_prete() {
            continue;
        }
        let root = std::path::absolute(folder)?;
        for file in files(&root) {
            let relative = file.strip_prefix(&root).map_err(io::Error::other)?;
            let url = relative.to_string_lossy().replace('\\', "/");
            // Les fichiers annexes de wasm-bindgen, inutiles pour lancer le bundle.
            if url.ends_with(".gitignore")
                || url.ends_with("package.json")
                || url.ends_with(".d.ts")
            {
                continue;
            }
            write(&format!("{prefix}{url}"), &std::fs::read(&file)?)?;
        }
    }
    // L'application installable : le manifeste et le service worker, dont les adresses
    // (page de départ, icônes, fichiers gardés hors ligne) prennent le préfixe du site.
    for path in ["/manifest.webmanifest", "/sw.js"] {
        let res = client.get(path).await;
        if res.status() == 200 {
            let mut text = prefix_urls(&res.text(), &base);
            if path == "/sw.js" {
                text = fresh_code(&network_only(&text, &base));
            }
            write(path, text.as_bytes())?;
        }
    }
    // Le catalogue de l'application iPhone et iPad, dans chaque langue : ses chemins sont
    // relatifs, il est écrit tel quel. Et la feuille de style, commune à toutes les pages.
    let catalogues: Vec<String> = Lang::ALL.iter().map(|l| format!("{}/catalogue.json", l.prefix())).collect();
    for path in catalogues.iter().map(String::as_str).chain(["/style.css"]) {
        let res = client.get(path).await;
        if res.status() == 200 {
            write(path, res.text().as_bytes())?;
        }
    }
    // Les fichiers sont servis tels quels : pas de traitement Jekyll sur GitHub Pages.
    write(".nojekyll", b"")?;
    Ok(written)
}

/// Préfixe les adresses du site écrites comme des chaînes JSON ou JavaScript (`"/…"`) :
/// celles du manifeste et du service worker.
fn prefix_urls(text: &str, base: &str) -> String {
    if base.is_empty() {
        text.to_owned()
    } else {
        text.replace("\"/", &format!("\"{base}/"))
    }
}

/// Ce que le service worker ne garde jamais : les données et les scripts des collections, de
/// Musées et d'Explorer (`/monde/`), l'API des artistes (`/api/`) et le catalogue. Ces
/// fichiers vont ensemble et changent à chaque mise en ligne : servis depuis une vieille
/// copie, le titre d'une œuvre se retrouverait sous l'image d'une autre. Ils ont leur
/// propre mémoire, qui suit la version du site (outils/monde/memoire.js).
fn network_only(worker: &str, base: &str) -> String {
    let prefixes: Vec<String> = ["/monde/".to_owned(), "/api/".to_owned()]
        .into_iter()
        .chain(Lang::ALL.iter().map(|l| format!("{}/catalogue.json", l.prefix())))
        .map(|p| format!("\"{base}{p}\""))
        .collect();
    worker.replace(
        "const NETWORK_ONLY = [];",
        &format!("const NETWORK_ONLY = [{}];", prefixes.join(",")),
    )
}

/// `"ARTEON/"` → `"/ARTEON"`, `"/"` → `""`.
/// Le code et les données d'abord par le réseau. Le service worker rendait tout de suite ce
/// qu'il avait en cache (et se mettait à jour pour la fois suivante) : après une mise en
/// ligne, la première visite recevait la nouvelle page avec l'ancien moteur 3D ou d'anciennes
/// données. Les images, elles, ne changent pas : le cache d'abord, comme avant. Hors ligne
/// (ou si le réseau met plus de quatre secondes), le cache sert toujours.
fn fresh_code(worker: &str) -> String {
    let before = "if (cached) {\n        event.waitUntil(network.catch(() => {}));\n        return cached;\n      }";
    let after = "if (cached) {\n        \
        if (/\\.(jpe?g|png|webp|gif|svg|ico|woff2?)$/.test(url.pathname)) {\n          \
        event.waitUntil(network.catch(() => {}));\n          return cached;\n        }\n        \
        return Promise.race([network, new Promise((resolve) => setTimeout(() => resolve(cached), 4000))])\n          \
        .catch(() => cached);\n      }";
    if !worker.contains(before) {
        eprintln!("⚠ le service worker a changé de forme : il garde sa mise à jour différée");
    }
    worker.replace(before, after)
}

fn normalize_base(base: &str) -> String {
    let trimmed = base.trim().trim_matches('/');
    if trimmed.is_empty() {
        String::new()
    } else {
        format!("/{trimmed}")
    }
}

/// Place les URL absolues de la page (`"/…"`) derrière `base`. Les liens vers une page
/// (`/galerie`) prennent la forme d'un dossier (`/ARTEON/galerie/`), comme les fichiers
/// exportés : GitHub Pages n'a pas à les rediriger.
pub fn with_base(html: &str, base: &str, pages: &[String]) -> String {
    let mut out = String::with_capacity(html.len() + 256);
    let mut rest = html;
    while let Some(i) = rest.find("=\"/") {
        out.push_str(&rest[..i + 2]);
        rest = &rest[i + 2..]; // commence par '/'
        let end = rest.find('"').unwrap_or(rest.len());
        let url = &rest[..end];
        // `//hôte/…` est une URL externe : on n'y touche pas.
        if url.starts_with("//") {
            out.push_str(url);
        } else {
            out.push_str(&rewrite(url, base, pages));
        }
        rest = &rest[end..];
    }
    out.push_str(rest);
    // Le chargeur des îlots écrit aussi `import init from "/pkg/…"` et
    // `module_or_path:"/pkg/…"`.
    // Et l'inscription du service worker de l'application installable.
    out.replace(":\"/pkg/", &format!(":\"{base}/pkg/"))
        .replace("from \"/pkg/", &format!("from \"{base}/pkg/"))
        .replace(
            "register(\"/sw.js\")",
            &format!("register(\"{base}/sw.js\")"),
        )
}

fn rewrite(url: &str, base: &str, pages: &[String]) -> String {
    let (path, suffix) = match url.find(['#', '?']) {
        Some(i) => (&url[..i], &url[i..]),
        None => (url, ""),
    };
    let is_page = path != "/" && pages.iter().any(|p| p == path);
    let path = if is_page {
        format!("{path}/")
    } else {
        path.to_owned()
    };
    format!("{base}{path}{suffix}")
}

/// Tous les fichiers sous `dir`, récursivement.
fn files(dir: &Path) -> Vec<PathBuf> {
    let mut found = Vec::new();
    let Ok(entries) = std::fs::read_dir(dir) else {
        return found;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        if path.is_dir() {
            found.extend(files(&path));
        } else {
            found.push(path);
        }
    }
    found.sort();
    found
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn prefixes_links_and_the_islands_loader() {
        let html = r##"<a href="/">a</a><a href="/van-gogh/galerie">b</a><a href="/van-gogh/oeuvres#x">c</a><img src="/tableaux/van-gogh/iris.jpg"/><a href="#top">d</a><a href="https://github.com/x">e</a><link rel="modulepreload" href="/pkg/a.js"/><script type="module">import init from "/pkg/a.js";init({module_or_path:"/pkg/a_bg.wasm"});</script>"##;
        let pages = vec![
            "/".to_owned(),
            "/van-gogh/galerie".to_owned(),
            "/van-gogh/oeuvres".to_owned(),
        ];
        let out = with_base(html, "/ARTEON", &pages);
        assert!(out.contains(r#"href="/ARTEON/""#), "{out}");
        assert!(out.contains(r#"href="/ARTEON/van-gogh/galerie/""#), "{out}");
        assert!(
            out.contains(r#"href="/ARTEON/van-gogh/oeuvres/#x""#),
            "{out}"
        );
        assert!(
            out.contains(r#"src="/ARTEON/tableaux/van-gogh/iris.jpg""#),
            "{out}"
        );
        assert!(out.contains(r##"href="#top""##), "{out}");
        assert!(out.contains(r#"href="https://github.com/x""#), "{out}");
        assert_eq!(out.matches("\"/ARTEON/pkg/").count(), 3, "{out}");
    }

    #[test]
    fn without_base_only_pages_become_folders() {
        let pages = vec!["/".to_owned(), "/van-gogh/galerie".to_owned()];
        let out = with_base(
            r#"<a href="/van-gogh/galerie">g</a><a href="/">h</a>"#,
            "",
            &pages,
        );
        assert_eq!(
            out,
            r#"<a href="/van-gogh/galerie/">g</a><a href="/">h</a>"#
        );
    }

    #[test]
    fn prefixes_the_installable_app() {
        let html = r#"<link rel="manifest" href="/manifest.webmanifest"/><script>navigator.serviceWorker.register("/sw.js")</script>"#;
        let out = with_base(html, "/ARTEON", &[]);
        assert!(
            out.contains(r#"href="/ARTEON/manifest.webmanifest""#),
            "{out}"
        );
        assert!(out.contains(r#"register("/ARTEON/sw.js")"#), "{out}");
        let worker = r##"const PRECACHE = ["/","/pkg/a.js","/icons/i.png"];const OFFLINE = "/";"##;
        assert_eq!(
            prefix_urls(worker, "/ARTEON"),
            r##"const PRECACHE = ["/ARTEON/","/ARTEON/pkg/a.js","/ARTEON/icons/i.png"];const OFFLINE = "/ARTEON/";"##
        );
        assert_eq!(prefix_urls(worker, ""), worker);
    }

    #[test]
    fn the_worker_never_keeps_the_collections_data() {
        let worker = "const NETWORK_ONLY = [];const OFFLINE = \"/\";";
        assert_eq!(
            network_only(worker, "/ARTEON"),
            "const NETWORK_ONLY = [\"/ARTEON/monde/\",\"/ARTEON/api/\",\"/ARTEON/catalogue.json\",\"/ARTEON/en/catalogue.json\",\"/ARTEON/es/catalogue.json\",\"/ARTEON/de/catalogue.json\",\"/ARTEON/it/catalogue.json\",\"/ARTEON/pt/catalogue.json\"];const OFFLINE = \"/\";"
        );
    }

    #[test]
    fn the_worker_asks_the_network_first_for_code_and_data() {
        let worker = "    caches.match(request).then((cached) => {\n      const network = fetch(request).then((response) => keep(request, response));\n      if (cached) {\n        event.waitUntil(network.catch(() => {}));\n        return cached;\n      }\n      return network;\n    }),";
        let out = fresh_code(worker);
        assert!(out.contains("Promise.race([network"), "{out}");
        assert!(out.contains(r"/\.(jpe?g|png|webp|gif|svg|ico|woff2?)$/.test(url.pathname)"), "{out}");
        assert!(out.ends_with("return network;\n    }),"), "{out}");
        // Une autre forme de worker reste telle quelle.
        assert_eq!(fresh_code("autre"), "autre");
    }

    #[test]
    fn normalizes_the_base() {
        assert_eq!(normalize_base(""), "");
        assert_eq!(normalize_base("/"), "");
        assert_eq!(normalize_base("ARTEON/"), "/ARTEON");
        assert_eq!(normalize_base("/ARTEON"), "/ARTEON");
    }
}
