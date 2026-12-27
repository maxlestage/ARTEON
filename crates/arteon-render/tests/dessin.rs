//! Les musées du dépôt, mis en triangles puis dessinés.

mod commun;

use arteon_render::{Matiere, Modele, Regard};
use arteon_scene::{Focus, Invitee, Screen};

/// Quelques musées très différents : un peintre, des estampes, des sculptures, un grand bâtiment.
const MUSEES: [&str; 4] = ["van-gogh", "estampes-japonaises", "sculpture", "geants-xxe"];

#[test]
fn a_museum_becomes_sound_triangles() {
    for slug in MUSEES {
        let (musee, _) = commun::musee(&commun::exposition(slug));
        let scene = musee.scene();
        let m = Modele::new(&scene, &commun::decor(&musee));
        assert_eq!((m.toiles.len(), m.cartels.len()), (scene.tableaux.len(), scene.tableaux.len()), "{slug}");
        assert!(m.lampes.len() >= musee.salles.len(), "{slug} : une salle sans lampe");
        assert!(m.indices.iter().all(|&i| (i as usize) < m.sommets.len()), "{slug}");
        for t in m.indices.chunks_exact(3) {
            let [a, b, c] = [t[0], t[1], t[2]].map(|i| m.sommets[i as usize]);
            let (u, v): ([f32; 3], [f32; 3]) =
                (std::array::from_fn(|i| b.position[i] - a.position[i]), std::array::from_fn(|i| c.position[i] - a.position[i]));
            // Chaque triangle se voit du côté de sa normale : sinon la carte ne le dessine pas.
            let n = [u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]];
            let cote: f32 = (0..3).map(|i| n[i] * a.normale[i]).sum();
            assert!(cote > 0.0, "{slug} : un triangle à l'envers en {:?}", a.position);
        }
    }
}

/// Chaque tableau se voit, à sa place, dans ses couleurs, et le mur autour n'est pas brûlé.
#[test]
fn every_painting_shows_its_colours() {
    let Some(carte) = commun::carte() else {
        eprintln!("aucune carte graphique : rien n'est dessiné");
        return;
    };
    let (musee, _) = commun::musee(&commun::exposition("van-gogh"));
    let (scene, mut rendu) = commun::preparer(&carte, &musee);
    let (w, h) = (192, 108);
    let au_milieu = |rgba: &[u8]| -> [u8; 3] {
        let i = ((h / 2 * w + w / 2) * 4) as usize;
        [rgba[i], rgba[i + 1], rgba[i + 2]]
    };
    for i in 0..scene.tableaux.len() {
        // Une couleur à chacun : un tableau pris pour un autre se verrait.
        let peinte = [40 + (i * 53 % 180) as u8, 40 + (i * 97 % 180) as u8, 40 + (i * 31 % 180) as u8];
        let [r, g, b] = peinte;
        let points: Vec<u8> = [r, g, b, 255].repeat(8 * 8);
        rendu.image(&carte.0, &carte.1, i, 8, 8, &points);
        let arrivee = scene.time_of(Focus::Art(i)).expect("la visite passe devant chaque œuvre");
        let regard: Regard = scene.tour_pose(arrivee + 1.0, Screen::PLAN).into();
        let rgba = commun::dessiner(&carte, &mut rendu, (w, h), regard);
        let vue = au_milieu(&rgba);
        assert!((0..3).all(|c| vue[c].abs_diff(peinte[c]) <= 26), "tableau {i} : {vue:?} au lieu de {peinte:?}");
        let brules = rgba.chunks_exact(4).filter(|p| p[..3] == [255; 3]).count();
        assert!(brules * 50 < rgba.len() / 4, "tableau {i} : {brules} points tout blancs");
    }
    // Le cartel, à droite du tableau, reçoit son texte.
    let bleus = |rgba: &[u8]| rgba.chunks_exact(4).filter(|p| p[2] > 90 && p[2] / 2 > p[0] && p[2] / 2 > p[1]).count();
    let regard: Regard = scene.tour_pose(scene.time_of(Focus::Art(0)).unwrap() + 1.0, Screen::PLAN).into();
    let avant = bleus(&commun::dessiner(&carte, &mut rendu, (w, h), regard));
    rendu.cartel(&carte.0, &carte.1, 0, 8, 5, &[20, 20, 230, 255].repeat(40));
    let apres = bleus(&commun::dessiner(&carte, &mut rendu, (w, h), regard));
    assert!(apres > avant + 40, "le cartel ne se voit pas : {avant}, puis {apres}");
    rendu.cartel(&carte.0, &carte.1, 10_000, 1, 1, &[0; 4]);
    // Une image de la mauvaise taille est refusée, sans rien casser.
    rendu.image(&carte.0, &carte.1, 0, 8, 8, &[0; 5]);
    rendu.image(&carte.0, &carte.1, 10_000, 1, 1, &[0; 4]);
}

/// Une aile s'ajoute pendant la visite : ce qui est arrivé reste, et ses œuvres reçoivent leur image.
#[test]
fn a_wing_is_added_during_the_visit() {
    let Some(carte) = commun::carte() else {
        eprintln!("aucune carte graphique : rien n'est dessiné");
        return;
    };
    let (mut musee, _) = commun::musee(&commun::exposition("van-gogh"));
    let (_, mut rendu) = commun::preparer(&carte, &musee);
    let avant = musee.oeuvres.len();
    let taille = (192, 108);
    let peindre = |rendu: &mut arteon_render::Rendu, i, [r, g, b]: [u8; 3]| rendu.image(&carte.0, &carte.1, i, 8, 8, &[r, g, b, 255].repeat(64));
    peindre(&mut rendu, 0, [200, 60, 60]);
    let invitee = |i| Invitee {
        slug: format!("essai-{i}"),
        titre: String::new(),
        artiste: String::new(),
        annee: String::new(),
        image: String::new(),
        proportions: 1.3,
    };
    assert!(musee.agrandir((0..14).map(invitee).collect(), |_| String::new()));
    let scene = musee.scene();
    rendu.agrandir(&carte.0, Modele::new(&scene, &commun::decor(&musee)));
    peindre(&mut rendu, avant + 13, [60, 60, 200]);
    for (i, peinte) in [(0, [200, 60, 60]), (avant + 13, [60, 60, 200])] {
        let regard: Regard = scene.tour_pose(scene.time_of(Focus::Art(i)).unwrap() + 1.0, Screen::PLAN).into();
        let rgba = commun::dessiner(&carte, &mut rendu, taille, regard);
        let milieu = ((taille.1 / 2 * taille.0 + taille.0 / 2) * 4) as usize;
        assert!((0..3).all(|c| rgba[milieu + c].abs_diff(peinte[c]) <= 26), "œuvre {i} : {:?}", &rgba[milieu..milieu + 3]);
    }
}

/// Une sculpture arrive après l'ouverture du musée et prend sa place, dans sa couleur.
#[test]
fn a_sculpture_stands_on_its_plinth() {
    let Some(carte) = commun::carte() else {
        eprintln!("aucune carte graphique : rien n'est dessiné");
        return;
    };
    let (musee, maillages) = commun::musee(&commun::exposition("smithsonian"));
    let (scene, mut rendu) = commun::preparer(&carte, &musee);
    let taille = (192, 108);
    let vert = |rgba: &[u8]| rgba.chunks_exact(4).filter(|p| p[1] > 60 && p[1] / 2 > p[0] && p[1] / 2 > p[2]).count();
    for (i, (s, octets)) in musee.sculptures.iter().zip(&maillages).enumerate() {
        let arrivee = scene.time_of(Focus::Sculpture(i)).expect("la visite passe devant chaque sculpture");
        let regard: Regard = scene.tour_pose(arrivee + 1.0, Screen::PLAN).into();
        assert_eq!(vert(&commun::dessiner(&carte, &mut rendu, taille, regard)), 0, "{}", s.titre);
        let mut volume = commun::volume(s, octets);
        volume.matiere = Matiere { couleur: [20, 220, 20], rugosite: 0.9, metal: 0.0 };
        rendu.sculpture(&carte.0, i, &volume);
        let vus = vert(&commun::dessiner(&carte, &mut rendu, taille, regard));
        assert!(vus > 150, "{} : {vus} points seulement", s.titre);
        volume.matiere.couleur = [200, 200, 200];
        rendu.sculpture(&carte.0, i, &volume);
    }
    rendu.sculpture(&carte.0, 10_000, &commun::volume(&musee.sculptures[0], &maillages[0]));
}
