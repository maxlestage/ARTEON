//! Écrit le musée d'une exposition du dépôt, comme le lit `arteon-web` :
//!
//!   cargo run -p arteon-render --example musee -- van-gogh > musee.json

#[path = "../tests/commun/mod.rs"]
#[allow(dead_code)]
mod commun;

fn main() {
    let Some(slug) = std::env::args().nth(1) else {
        eprintln!("musee <exposition>");
        std::process::exit(2);
    };
    let musee = commun::musee(&commun::exposition(&slug));
    println!("{}", serde_json::to_string(&musee).expect("un musée s'écrit"));
}
