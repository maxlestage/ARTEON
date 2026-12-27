//! Dessine un musée du dépôt dans une image, sans fenêtre :
//!
//!   cargo run -p arteon-render --example capture -- van-gogh 12 capture.png [largeur] [hauteur]
//!
//! Le deuxième argument est l'instant de la visite guidée, en secondes.

#[path = "../tests/commun/mod.rs"]
mod commun;

use arteon_scene::Screen;

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let [slug, instant, sortie, reste @ ..] = args.as_slice() else {
        eprintln!("capture <exposition> <seconde de la visite> <image.png> [largeur] [hauteur]");
        std::process::exit(2);
    };
    let nombre = |i: usize, sinon: u32| reste.get(i).and_then(|v| v.parse().ok()).unwrap_or(sinon);
    let (w, h) = (nombre(0, 1280), nombre(1, 720));
    let musee = commun::musee(&commun::exposition(slug));
    let carte = commun::carte().expect("une carte graphique (ou un Vulkan simulé)");
    let (scene, mut rendu) = commun::preparer(&carte, &musee);
    for (i, oeuvre) in musee.oeuvres.iter().enumerate() {
        let image = image::open(commun::racine().join("public").join(&oeuvre.image)).expect("une image").thumbnail(1024, 1024).to_rgba8();
        rendu.image(&carte.0, &carte.1, i, image.width(), image.height(), &image);
    }
    let screen = Screen { aspect: w as f32 / h as f32, ..Screen::PLAN };
    let pose = scene.tour_pose(instant.parse().expect("un nombre de secondes"), screen);
    let debut = std::time::Instant::now();
    let rgba = commun::dessiner(&carte, &mut rendu, (w, h), pose.into());
    println!("{slug}, {instant} s sur {:.0} : dessiné en {:?}", scene.duration(), debut.elapsed());
    image::save_buffer(sortie, &rgba, w, h, image::ColorType::Rgba8).expect("écriture de l'image");
}
