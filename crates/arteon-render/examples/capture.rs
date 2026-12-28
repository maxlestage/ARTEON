//! Dessine un musée du dépôt dans une image, sans fenêtre :
//!
//!   cargo run -p arteon-render --example capture -- van-gogh 12 capture.png [largeur] [hauteur]
//!
//! Le deuxième argument est l'instant de la visite guidée, en secondes, ou `s1`, `s2`… : la première,
//! la deuxième sculpture.

#[path = "../tests/commun/mod.rs"]
mod commun;

use arteon_scene::{Focus, Screen};

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let [slug, instant, sortie, reste @ ..] = args.as_slice() else {
        eprintln!("capture <exposition> <seconde de la visite> <image.png> [largeur] [hauteur]");
        std::process::exit(2);
    };
    let nombre = |i: usize, sinon: u32| reste.get(i).and_then(|v| v.parse().ok()).unwrap_or(sinon);
    let (w, h) = (nombre(0, 1280), nombre(1, 720));
    let (musee, maillages) = commun::musee(&commun::exposition(slug));
    let carte = commun::carte().expect("une carte graphique (ou un Vulkan simulé)");
    let (scene, mut rendu) = commun::preparer(&carte, &musee);
    for (i, oeuvre) in musee.oeuvres.iter().enumerate() {
        let image = image::open(commun::racine().join("public").join(&oeuvre.image)).expect("une image").thumbnail(1024, 1024).to_rgba8();
        rendu.image(&carte.0, &carte.1, i, image.width(), image.height(), &image);
    }
    for (i, (s, octets)) in musee.sculptures.iter().zip(&maillages).enumerate() {
        rendu.sculpture(&carte.0, i, &commun::volume(s, octets));
    }
    let screen = Screen { aspect: w as f32 / h as f32, ..Screen::PLAN };
    let t = match instant.strip_prefix('s') {
        Some(rang) => {
            let rang: usize = rang.parse().expect("le rang d'une sculpture");
            scene.time_of(Focus::Sculpture(rang.saturating_sub(1))).expect("une sculpture du musée") + 1.0
        }
        None => instant.parse().expect("un nombre de secondes"),
    };
    let pose = scene.tour_pose(t, screen);
    let rgba = commun::dessiner(&carte, &mut rendu, (w, h), pose.into());
    // La première image prépare la carte : la cadence se mesure sur les suivantes.
    let debut = std::time::Instant::now();
    for _ in 0..10 {
        commun::dessiner(&carte, &mut rendu, (w, h), pose.into());
    }
    println!("{slug}, {instant} s sur {:.0} : une image en {:?}", scene.duration(), debut.elapsed() / 10);
    image::save_buffer(sortie, &rgba, w, h, image::ColorType::Rgba8).expect("écriture de l'image");
}
