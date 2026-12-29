//! Écrit les textes des expositions pour la page du nouveau moteur (`arteon-web`) : un fichier
//! `textes/<langue>/<exposition>.json` par exposition et par langue, tel que l'exposition est dans
//! `catalogue.json`. À lancer depuis la racine du dépôt.
//!
//!   cargo run --release -p arteon-catalogue --example textes -- <dossier> [exposition…]

use std::path::Path;

use arteon_catalogue::{catalogues, lire};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let [dossier, choisies @ ..] = args.as_slice() else {
        return Err("textes <dossier> [exposition…]".into());
    };
    let mut lues = lire(Path::new("expositions"))?;
    lues.retain(|lue| choisies.is_empty() || choisies.contains(&lue.slug));
    for (langue, json) in catalogues(Path::new("."), &lues)? {
        let dossier = Path::new(dossier).join("textes").join(langue.code());
        std::fs::create_dir_all(&dossier)?;
        let catalogue: serde_json::Value = serde_json::from_str(&json)?;
        for exposition in catalogue["exhibitions"].as_array().ok_or("pas d'expositions")? {
            let slug = exposition["slug"].as_str().ok_or("une exposition sans nom")?;
            std::fs::write(dossier.join(format!("{slug}.json")), exposition.to_string())?;
        }
    }
    println!("✓ les textes de {} expositions, en six langues", lues.len());
    Ok(())
}
