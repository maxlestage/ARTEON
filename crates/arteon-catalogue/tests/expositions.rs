//! Les vraies expositions du dépôt, puis ce qui arrive quand un fichier est faux.

use std::path::{Path, PathBuf};

use arteon_catalogue::{Accrochage, File, LANGUES, Lue, Mesures, Traductions, catalogues, lire, matiere, musee, plan, verifier, vitrine, work_slug};
use arteon_core::plan::Side;

fn vraies() -> (PathBuf, Vec<Lue>) {
    let dossier = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../expositions");
    let lues = lire(&dossier).unwrap_or_else(|e| panic!("{e}"));
    (dossier, lues)
}

/// Un dossier d'expositions à soi, avec les fichiers donnés.
fn dossier(nom: &str, fichiers: &[(&str, &str)]) -> PathBuf {
    let racine = Path::new(env!("CARGO_TARGET_TMPDIR")).join(nom);
    let _ = std::fs::remove_dir_all(&racine);
    std::fs::create_dir_all(&racine).unwrap();
    for (chemin, texte) in fichiers {
        let chemin = racine.join(chemin);
        std::fs::create_dir_all(chemin.parent().unwrap()).unwrap();
        std::fs::write(chemin, texte).unwrap();
    }
    racine
}

const MONET: &str = r##"
[exposition]
nom_court = "Monet"
titre = "Monet"
artiste = "Claude Monet"
dates = "1840-1926"
accroche = "La lumière"
introduction = "Un jardin."

[[salles]]
nom = "Giverny"

[[oeuvres]]
titre = "Nymphéas"
artiste = "Claude Monet"
annee = "1906"
image = "nympheas.jpg"
note = "L'étang"
salle = 1
mur = "nord"
largeur = 1.0
"##;

#[test]
fn toutes_les_expositions_se_lisent_dans_l_ordre() {
    let (dossier, lues) = vraies();
    let fichiers = std::fs::read_dir(&dossier)
        .unwrap()
        .filter(|e| e.as_ref().unwrap().path().extension().is_some_and(|x| x == "toml"))
        .count();
    assert_eq!(lues.len(), fichiers);
    assert!(lues.is_sorted_by_key(|l| (l.file.exposition.ordre, l.slug.clone())));
    for l in &lues {
        let f = &l.file;
        assert!(!f.oeuvres.is_empty() || !f.sculptures.is_empty(), "{} est vide", l.slug);
        // Deux œuvres d'une exposition n'ont jamais la même adresse.
        let mut slugs: Vec<_> =
            f.oeuvres.iter().map(|o| &o.image).chain(f.sculptures.iter().map(|s| &s.modele)).map(|n| work_slug(n)).collect();
        slugs.sort();
        let total = slugs.len();
        slugs.dedup();
        assert_eq!(slugs.len(), total, "{}", l.slug);
    }
}

#[test]
fn les_traductions_du_depot_sont_toutes_valables() {
    let (dossier, lues) = vraies();
    let mut avis = Vec::new();
    for langue in LANGUES {
        let traductions = Traductions::lire(&dossier, langue, &mut avis);
        for l in &lues {
            let traduite = traductions.exposition(&l.slug, &l.file, &mut avis);
            let attendue = traductions.sources(&l.slug)[0].exists();
            assert_eq!(traduite.is_some(), attendue, "{} en {langue}", l.slug);
        }
    }
    assert!(avis.is_empty(), "{avis:#?}");
}

#[test]
fn un_fichier_faux_dit_quoi_corriger() {
    let erreur = |nom: &str, fichiers: &[(&str, &str)]| lire(&dossier(nom, fichiers)).err().expect("une erreur").to_string();
    assert!(erreur("vide", &[]).contains("au moins une exposition"));
    assert!(erreur("nom", &[("Été.toml", MONET)]).contains("minuscules sans accents"));
    assert!(erreur("reserve", &[("tableaux.toml", MONET)]).contains("pas ajouter"));
    assert!(erreur("champ", &[("monet.toml", &MONET.replace("note =", "notte ="))]).contains("notte"));
}

#[test]
fn une_langue_ajoutee_complete_l_anglais() {
    let anglais = MONET.replace("Nymphéas", "Water Lilies").replace("L'étang", "The pond");
    let racine = dossier(
        "langues",
        &[
            ("monet.toml", MONET),
            ("traductions/en/monet.toml", &anglais),
            ("traductions/en/noms.toml", "[noms]\n\"Claude Monet\" = \"Monet (English)\"\n"),
            ("traductions/de/monet.toml", "[[oeuvres]]\ntitre = \"Seerosen\"\nnote = \"\"\n"),
            ("traductions/es/monet.toml", &MONET.replace("nympheas.jpg", "autre.jpg")),
        ],
    );
    let fr = &lire(&racine).unwrap()[0].file;
    let mut avis = Vec::new();
    let mut dans = |langue| Traductions::lire(&racine, langue, &mut avis).exposition("monet", fr, &mut avis);

    let de = &dans("de").expect("l'allemand").oeuvres[0];
    assert_eq!((de.titre.as_str(), de.note.as_str()), ("Seerosen", "The pond"));
    assert_eq!(de.artiste.as_deref(), Some("Monet (English)"));
    // Sans fichier, une langue ajoutée reprend l'anglais.
    assert_eq!(dans("it").expect("l'italien").oeuvres[0].titre, "Water Lilies");
    // Une traduction qui parle d'une autre œuvre est laissée de côté, et c'est dit.
    assert!(dans("es").is_none());
    assert_eq!(avis.len(), 1);
    assert!(avis[0].contains("es/monet.toml"), "{avis:?}");
}

#[test]
fn chaque_exposition_a_un_plan() {
    for l in vraies().1 {
        let (rooms, index) = plan(&l.file).unwrap_or_else(|e| panic!("{} : {e}", l.chemin));
        assert_eq!(index.len(), l.file.salles.len());
        for (i, &r) in index.iter().enumerate() {
            assert_eq!((rooms[r].number, &rooms[r].name), (i + 1, &l.file.salles[i].nom));
        }
        // On peut entrer dans chaque salle.
        assert!(rooms.iter().all(|r| !r.doors.is_empty()), "{}", l.slug);
    }
}

#[test]
fn un_plan_impossible_dit_pourquoi() {
    let avec = |nom: &str, salles: &str| {
        let texte = MONET.replace("[[salles]]\nnom = \"Giverny\"\n", salles);
        plan(&lire(&dossier(nom, &[("monet.toml", &texte)])).unwrap()[0].file)
    };
    let refus = |nom: &str, salles: &str| avec(nom, salles).err().expect("un refus");
    let (rooms, index) = avec("enfilade", "[[salles]]\nnom = \"A\"\n[[salles]]\nnom = \"B\"\n").unwrap();
    assert_eq!((rooms.len(), index), (3, vec![0, 2]));
    assert!(rooms[1].corridor && rooms[1].doors.len() == 2, "le couloir mène aux deux salles");
    assert!(refus("moitie", "[[salles]]\nnom = \"A\"\nx = 0.0\n[[salles]]\nnom = \"B\"\n").contains("soit aucune"));
    let deux = "[[salles]]\nnom = \"A\"\nx = 0.0\n[[salles]]\nnom = \"B\"\nx = 4.0\n";
    assert!(refus("dessus", deux).contains("se chevauchent"));
    assert!(refus("petite", "[[salles]]\nnom = \"A\"\nlargeur = 1.0\n").contains("2,5 à 120 m"));
    assert!(refus("porte", "[[salles]]\nnom = \"A\"\nportes = [{ mur = \"nord\", position = 4.0 }]\n").contains("dépasse"));
    assert!(refus("mur", "[[salles]]\nnom = \"A\"\nportes = [\"haut\"]\n").contains("haut"));
    assert!(refus("couleur", "[[salles]]\nnom = \"A\"\nmurs = \"rouge\"\n").contains("#rrggbb"));
}

/// L'exposition `texte`, lue.
fn seule(nom: &str, texte: &str) -> File {
    lire(&dossier(nom, &[("monet.toml", texte)])).unwrap().remove(0).file
}

#[test]
fn un_tableau_s_accroche_ou_dit_pourquoi_non() {
    let essai = |nom: &str, avant: &str, apres: &str, hauteur: f32| {
        let texte = MONET.replace("mur = \"nord\"", "mur = \"nord\"\nplace = 2").replace(avant, apres);
        let file = seule(nom, &texte);
        let mut musee = Accrochage::new(&file).unwrap();
        musee.tableau(&file.oeuvres[0], hauteur)
    };
    let refus = |nom: &str, avant: &str, apres: &str| essai(nom, avant, apres, 1.0).expect_err("un refus");

    // Trois places sur un mur de 10 m : la deuxième est au milieu, à hauteur des yeux.
    let c = essai("place", "-", "-", 1.0).unwrap();
    assert_eq!((c.room, c.side, c.place), (0, Side::North, 2));
    assert!(c.position.abs() < 1e-5 && c.center == 1.8);
    // Un grand tableau monte pour ne pas toucher le sol.
    assert_eq!(essai("grand", "-", "-", 3.0).unwrap().center, 2.0);

    assert!(essai("haut", "-", "-", 3.5).unwrap_err().contains("hauteur de la salle"));
    assert!(refus("salle", "salle = 1", "salle = 2").contains("de 1 à 1"));
    assert!(refus("cote", "\"nord\"", "\"plafond\"").contains("plafond"));
    assert!(refus("numero", "place = 2", "place = 9").contains("3 place(s)"));
    assert!(refus("rien", "place = 2", "").contains("il faut une place"));
    assert!(refus("bord", "place = 2", "position = 4.6").contains("dépasse"));
    // L'entrée de la salle est au milieu du mur sud.
    assert!(refus("entree", "\"nord\"", "\"sud\"").contains("sur une porte"));

    let file = seule("deux", &MONET.replace("mur = \"nord\"", "mur = \"nord\"\nplace = 2"));
    let mut musee = Accrochage::new(&file).unwrap();
    musee.tableau(&file.oeuvres[0], 1.0).unwrap();
    assert!(musee.tableau(&file.oeuvres[0], 1.0).unwrap_err().contains("se chevauchent"));
}

#[test]
fn une_sculpture_se_pose_loin_des_murs_et_des_portes() {
    const BUSTE: &str = "\n[[sculptures]]\ntitre = \"Buste\"\nartiste = \"Rodin\"\nannee = \"1880\"\nmodele = \"b.glb\"\nsalle = 1\nhauteur = 1.0\n";
    let essai = |nom: &str, plus: &str| {
        let file = seule(nom, &format!("{MONET}{BUSTE}{plus}"));
        let mut musee = Accrochage::new(&file).unwrap();
        matiere(&file.sculptures[0])?;
        let pose = musee.sculpture(&file.sculptures[0], 1.0)?;
        let encore = musee.sculpture(&file.sculptures[0], 1.0).expect_err("la place est prise");
        assert!(encore.contains("trop proches"), "{encore}");
        Ok(pose)
    };
    let pose = essai("milieu", "x = 1.0").unwrap();
    assert_eq!((pose.room, pose.x, pose.z, pose.plinth), (0, 1.0, 0.0, 0.9));
    let refus = |nom: &str, plus: &str| -> String { essai(nom, plus).expect_err("un refus") };
    assert!(refus("mur-s", "x = 4.5").contains("trop près d'un mur"));
    assert!(refus("porte-s", "z = 3.2").contains("bloque une porte"));
    assert!(refus("socle", "socle = 2.0").contains("socle de 0 à 1,5 m"));
    assert!(refus("matiere", "matiere = \"bois\"").contains("marbre"));
    assert!(refus("teinte", "matiere = \"#12\"").contains("#rrggbb"));
}

#[test]
fn les_credits_les_pages_et_les_artistes_sont_verifies() {
    for l in vraies().1 {
        verifier(&l.file).unwrap_or_else(|e| panic!("{} : {e}", l.chemin));
        vitrine(&l.file).unwrap_or_else(|e| panic!("{} : {e}", l.chemin));
    }
    let refus = |nom: &str, texte: &str| verifier(&seule(nom, texte)).expect_err("un refus");
    let photo = MONET.replace("salle = 1", "salle = 1\nlicence = \"CC BY-SA 4.0\"");
    assert!(refus("credit", &photo).contains("il faut aussi credit"));
    let double = format!("{MONET}{}", &MONET[MONET.find("[[oeuvres]]").unwrap()..]);
    assert!(refus("page", &double).contains("la même page"));
    assert!(refus("inconnu", &format!("{MONET}\n[[artistes]]\nnom = \"Manet\"\n")).contains("aucune œuvre"));
    let deux = "\n[[artistes]]\nnom = \"Claude Monet\"\n".repeat(2);
    assert!(refus("deux-blocs", &format!("{MONET}{deux}")).contains("deux blocs"));
    let montre = MONET.replace("introduction", "vitrine = \"autre.jpg\"\nintroduction");
    assert!(vitrine(&seule("vitrine", &montre)).unwrap_err().contains("autre.jpg"));
}

/// Chaque exposition devient un musée qui s'écrit et se relit sans rien perdre.
#[test]
fn chaque_exposition_devient_un_musee() {
    let (_, lues) = vraies();
    let mesures = Mesures { hauteur: &|_, o| Ok((o.largeur * 0.8).min(3.0)), emprise: &|_, _| Ok(0.4) };
    for l in &lues {
        let m = musee(l, &mesures).unwrap_or_else(|e| panic!("{} : {e}", l.slug));
        assert_eq!((m.oeuvres.len(), m.sculptures.len()), (l.file.oeuvres.len(), l.file.sculptures.len()), "{}", l.slug);
        assert!(m.oeuvres.iter().all(|o| !o.artiste.is_empty() && o.image.starts_with("tableaux/")));
        let json = serde_json::to_string(&m).unwrap();
        let relu: arteon_scene::Musee = serde_json::from_str(&json).unwrap();
        assert_eq!(serde_json::to_string(&relu).unwrap(), json, "{}", l.slug);
        assert_eq!(relu.scene().duration(), m.scene().duration(), "{}", l.slug);
    }
}

/// Le catalogue publié, dans les six langues : toutes les expositions et leurs œuvres, avec leur place.
#[test]
fn le_catalogue_publie_est_complet() {
    let (dossier, lues) = vraies();
    let tous = catalogues(&dossier.join(".."), &lues).unwrap_or_else(|e| panic!("{e}"));
    let tous: Vec<(&str, serde_json::Value)> =
        tous.iter().map(|(langue, json)| (langue.code(), serde_json::from_str(json).unwrap())).collect();
    assert_eq!(tous.iter().map(|t| t.0).collect::<Vec<_>>(), ["fr", "en", "es", "de", "it", "pt"]);
    let liste = |v: &serde_json::Value| v.as_array().cloned().expect("une liste");
    let francais = liste(&tous[0].1["exhibitions"]);
    for (langue, catalogue) in &tous {
        assert_eq!((&catalogue["version"], &catalogue["language"]), (&1.into(), &(*langue).into()));
        let expositions = liste(&catalogue["exhibitions"]);
        assert_eq!(expositions.len(), lues.len());
        for ((e, lue), fr) in expositions.iter().zip(&lues).zip(&francais) {
            assert_eq!(e["slug"], lue.slug);
            let (salles, oeuvres) = (liste(&e["rooms"]), liste(&e["works"]));
            assert_eq!(oeuvres.len(), lue.file.oeuvres.len() + lue.file.sculptures.len());
            for (o, o_fr) in oeuvres.iter().zip(liste(&fr["works"])) {
                assert!(o["image"].as_str().is_some_and(|i| !i.is_empty() && !i.starts_with('/')), "relatif au site : {o}");
                assert!(o["title"].as_str().is_some_and(|t| !t.is_empty()));
                assert!((o["room"].as_u64().expect("une salle") as usize) < salles.len());
                assert!([3, 4].contains(&liste(&o["spot"]).len()), "une place sur le plan : {o}");
                // L'application range les artistes sous leur nom français, dans toutes les langues.
                if o_fr["artist"] != fr["artist"] {
                    assert_eq!(o["artist"], o_fr["artist"], "{} ({langue})", lue.slug);
                }
            }
            for (a, a_fr) in liste(&e["artists"]).iter().zip(liste(&fr["artists"])) {
                assert_eq!(a["name"], a_fr["name"], "{} ({langue})", lue.slug);
            }
            assert!(e["accent"].as_str().is_some_and(|a| a.len() == 7));
            assert_eq!(liste(&e["entrance"]).len(), 4, "{}", lue.slug);
            for s in &salles {
                assert!(s["width"].as_f64() > Some(0.0) && s["depth"].as_f64() > Some(0.0) && s["doors"].is_array(), "{s}");
            }
            assert!(salles.iter().any(|s| s["number"].is_u64()));
        }
    }
    assert!(francais[0]["works"][0]["notice"]["description"].as_str().is_some_and(|d| d.len() > 40));
    assert!(tous[1].1.to_string().contains("\"Caravaggio\""), "les noms à afficher sont traduits (noms.toml)");
}
