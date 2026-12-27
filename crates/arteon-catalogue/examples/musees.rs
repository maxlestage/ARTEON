//! Écrit les musées du nouveau moteur, comme les lisent `arteon-web` et l'application iOS : un fichier
//! `moteur/<exposition>.json` par exposition, et les maillages de leurs sculptures (`sculptures/`).
//! À lancer depuis la racine du dépôt.
//!
//!   cargo run --release -p arteon-catalogue --example musees -- <dossier> [exposition…]

use std::path::Path;

use arteon_catalogue::{lire, musee_du_disque};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let [dossier, choisies @ ..] = args.as_slice() else {
        return Err("musees <dossier> [exposition…]".into());
    };
    let dossier = Path::new(dossier);
    std::fs::create_dir_all(dossier.join("moteur"))?;
    std::fs::create_dir_all(dossier.join("sculptures"))?;
    let mut combien = 0;
    for lue in lire(Path::new("expositions"))? {
        if !choisies.is_empty() && !choisies.contains(&lue.slug) {
            continue;
        }
        let (musee, maillages) = musee_du_disque(Path::new("."), &lue).map_err(|e| format!("{} : {e}", lue.slug))?;
        std::fs::write(dossier.join(format!("moteur/{}.json", lue.slug)), serde_json::to_string(&musee)?)?;
        for (s, octets) in musee.sculptures.iter().zip(maillages) {
            std::fs::write(dossier.join(&s.maillage), octets)?;
        }
        combien += 1;
    }
    if combien < choisies.len().max(1) {
        return Err("une exposition demandée n'existe pas".into());
    }
    println!("✓ {combien} musées pour le nouveau moteur");
    Ok(())
}
