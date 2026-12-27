//! Les expositions dans les autres langues : les textes traduits, tout le reste identique au
//! français. Une traduction absente ou mal écrite n'arrête rien : la page reste en français.

use std::path::PathBuf;

use serde::Deserialize;

use crate::fichier::File;

/// Les langues traduites (le français est la langue d'origine).
pub const LANGUES: [&str; 5] = ["en", "es", "de", "it", "pt"];

/// Les langues ajoutées : leurs expositions partent de la traduction anglaise, et leurs
/// fichiers ne donnent que ce qui est déjà traduit (le reste reste en anglais).
pub const AJOUTEES: [&str; 3] = ["de", "it", "pt"];

/// Les traductions d'une langue.
pub struct Traductions {
    dossier: PathBuf,
    langue: &'static str,
    /// Les noms d'artistes (« Le Caravage » → « Caravaggio », « Inde du Sud, époque chola » →
    /// « South India, Chola period ») : `noms.toml`, une table `[noms]`. Les fichiers des
    /// expositions gardent le nom français, qui les relie.
    noms: Vec<(String, String)>,
    /// Le texte de `noms.toml`, pour reconnaître un changement.
    pub texte_noms: String,
}

impl Traductions {
    /// Les traductions de `langue` (l'une de [`LANGUES`]), sous le dossier des expositions.
    /// `avis` reçoit ce qui a été ignoré, et pourquoi.
    pub fn lire(expositions: &std::path::Path, langue: &'static str, avis: &mut Vec<String>) -> Traductions {
        let dossier = expositions.join("traductions");
        let (mut texte_noms, mut noms) = noms_traduits(&dossier, langue, avis);
        if AJOUTEES.contains(&langue) {
            // Une langue ajoutée prend le nom anglais d'un artiste qu'elle ne traduit pas encore.
            let (texte, anglais) = noms_traduits(&dossier, "en", &mut Vec::new());
            texte_noms.push_str(&texte);
            noms.extend(anglais);
        }
        Traductions { dossier, langue, noms, texte_noms }
    }

    /// Le fichier d'une exposition traduite.
    pub fn chemin(&self, slug: &str) -> String {
        self.dans(self.langue, slug).display().to_string()
    }

    /// Les fichiers dont dépend une exposition traduite : s'ils ne changent pas, elle non plus.
    pub fn sources(&self, slug: &str) -> Vec<PathBuf> {
        let anglais = AJOUTEES.contains(&self.langue).then(|| self.dans("en", slug));
        anglais.into_iter().chain([self.dans(self.langue, slug)]).collect()
    }

    fn dans(&self, langue: &str, slug: &str) -> PathBuf {
        self.dossier.join(langue).join(format!("{slug}.toml"))
    }

    /// Une exposition traduite, si elle a la même structure que le français.
    pub fn exposition(&self, slug: &str, fr: &File, avis: &mut Vec<String>) -> Option<File> {
        let chemin = self.chemin(slug);
        let mut tr = if AJOUTEES.contains(&self.langue) { self.superposee(slug, avis) } else { self.traduite(slug, avis) }?;
        if !meme_structure(&tr, fr) {
            avis.push(format!(
                "{chemin} : la traduction ne suit pas le fichier français (python3 outils/traductions.py verifier), ignorée"
            ));
            return None;
        }
        self.renommer(&mut tr);
        Some(tr)
    }

    fn traduite(&self, slug: &str, avis: &mut Vec<String>) -> Option<File> {
        let chemin = self.dans(self.langue, slug);
        let texte = std::fs::read_to_string(&chemin).ok()?;
        toml::from_str(&texte)
            .map_err(|e| avis.push(format!("{} : traduction mal écrite, ignorée ({})", chemin.display(), premiere_ligne(&e))))
            .ok()
    }

    /// Dans une langue ajoutée : la traduction anglaise, et par-dessus les textes déjà traduits
    /// (les mêmes sections ; les listes `salles`, `oeuvres`, `sculptures` dans le même ordre,
    /// élément par élément).
    fn superposee(&self, slug: &str, avis: &mut Vec<String>) -> Option<File> {
        let chemin = self.dans(self.langue, slug);
        let texte = std::fs::read_to_string(self.dans("en", slug)).ok()?;
        let mut valeur: toml::Value = toml::from_str(&texte).ok()?;
        if let Ok(dessus) = std::fs::read_to_string(&chemin) {
            match toml::from_str::<toml::Value>(&dessus) {
                Ok(dessus) => fusionner(&mut valeur, dessus),
                Err(e) => {
                    avis.push(format!("{} : traduction mal écrite, ignorée ({})", chemin.display(), premiere_ligne(&e)));
                }
            }
        }
        valeur
            .try_into()
            .map_err(|e| avis.push(format!("{} : traduction illisible, ignorée ({})", chemin.display(), premiere_ligne(&e))))
            .ok()
    }

    /// Les noms d'artistes dans la langue : ceux des œuvres, des sculptures et des biographies,
    /// ensemble (ils restent reliés entre eux).
    fn renommer(&self, tr: &mut File) {
        let nom = |n: &mut String| {
            if let Some((_, traduit)) = self.noms.iter().find(|(fr, _)| fr == n.trim()) {
                *n = traduit.clone();
            }
        };
        tr.oeuvres.iter_mut().filter_map(|o| o.artiste.as_mut()).for_each(nom);
        tr.sculptures.iter_mut().for_each(|s| nom(&mut s.artiste));
        tr.artistes.iter_mut().for_each(|a| nom(&mut a.nom));
    }
}

fn premiere_ligne(e: &toml::de::Error) -> String {
    e.to_string().lines().next().unwrap_or("").to_owned()
}

/// Les valeurs de `dessus` à la place de celles de `base` : tables fusionnées clé par clé,
/// listes élément par élément ; un texte vide ne remplace rien.
fn fusionner(base: &mut toml::Value, dessus: toml::Value) {
    match (base, dessus) {
        (toml::Value::Table(b), toml::Value::Table(d)) => {
            for (k, v) in d {
                match b.get_mut(&k) {
                    Some(existant) => fusionner(existant, v),
                    None => {
                        b.insert(k, v);
                    }
                }
            }
        }
        (toml::Value::Array(b), toml::Value::Array(d)) if b.iter().all(toml::Value::is_table) => {
            for (existant, v) in b.iter_mut().zip(d) {
                fusionner(existant, v);
            }
        }
        (_, toml::Value::String(s)) if s.trim().is_empty() => {}
        (b, d) => *b = d,
    }
}

/// Les noms traduits d'une langue, et le texte de leur fichier.
fn noms_traduits(dossier: &std::path::Path, langue: &str, avis: &mut Vec<String>) -> (String, Vec<(String, String)>) {
    #[derive(Deserialize)]
    #[serde(deny_unknown_fields)]
    struct Noms {
        noms: std::collections::BTreeMap<String, String>,
    }
    let chemin = dossier.join(langue).join("noms.toml");
    let Ok(texte) = std::fs::read_to_string(&chemin) else {
        return (String::new(), Vec::new());
    };
    match toml::from_str::<Noms>(&texte) {
        Ok(n) => (texte, n.noms.into_iter().collect()),
        Err(e) => {
            avis.push(format!("{} : noms mal écrits, ignorés ({})", chemin.display(), premiere_ligne(&e)));
            (String::new(), Vec::new())
        }
    }
}

/// Mêmes œuvres, mêmes salles, mêmes artistes.
fn meme_structure(tr: &File, fr: &File) -> bool {
    tr.oeuvres.len() == fr.oeuvres.len()
        && tr.sculptures.len() == fr.sculptures.len()
        && tr.salles.len() == fr.salles.len()
        && tr.artistes.len() == fr.artistes.len()
        && tr.oeuvres.iter().zip(&fr.oeuvres).all(|(a, b)| a.image == b.image && a.salle == b.salle && a.artiste == b.artiste)
        && tr.sculptures.iter().zip(&fr.sculptures).all(|(a, b)| a.modele == b.modele && a.artiste == b.artiste)
        && tr.artistes.iter().zip(&fr.artistes).all(|(a, b)| a.nom == b.nom)
}
