//! Écrit le musée d'une exposition du dépôt, comme le lit `arteon-web` : `musee.json` et les maillages
//! des sculptures (`sculptures/`).
//!
//!   cargo run -p arteon-render --example musee -- van-gogh <dossier>

#[path = "../tests/commun/mod.rs"]
#[allow(dead_code)]
mod commun;

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let [slug, dossier] = args.as_slice() else {
        eprintln!("musee <exposition> <dossier>");
        std::process::exit(2);
    };
    let dossier = std::path::Path::new(dossier);
    let (musee, maillages) = commun::musee(&commun::exposition(slug));
    std::fs::create_dir_all(dossier.join("sculptures")).expect("le dossier");
    std::fs::write(dossier.join("musee.json"), serde_json::to_string(&musee).expect("un musée s'écrit")).expect("musee.json");
    for (s, octets) in musee.sculptures.iter().zip(maillages) {
        std::fs::write(dossier.join(&s.maillage), octets).expect("un maillage");
    }
}
