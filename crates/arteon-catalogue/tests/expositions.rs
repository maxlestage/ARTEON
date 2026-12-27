//! Les vraies expositions du dépôt, puis ce qui arrive quand un fichier est faux.

use std::path::{Path, PathBuf};

use arteon_catalogue::{LANGUES, Lue, Traductions, lire, plan, work_slug};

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
