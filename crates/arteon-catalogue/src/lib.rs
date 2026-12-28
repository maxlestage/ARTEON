//! Les expositions d'ARTEON, lues sur le disque : leurs fichiers (`expositions/<nom>.toml`) et
//! leurs traductions (`expositions/traductions/<langue>/`), puis le plan de leurs salles et
//! l'accrochage des œuvres, les modèles des sculptures, et le catalogue que lisent les applications.
//! Les mosaïques des tableaux restent dans `build/mosaic.rs` (documentation/architecture.md).

mod accrochage;
mod catalogue;
mod fichier;
mod modeles;
mod musee;
mod plan;
mod traductions;

use std::fmt;
use std::path::Path;

pub use accrochage::{Accrochage, Crochet, Matiere, Pose, matiere, verifier, vitrine};
pub use catalogue::{Interface, Mesures, VERSION, catalogue, catalogues, differences};
pub use fichier::*;
pub use modeles::{Mesh, modele, read};
pub use musee::{hauteur, musee, musee_du_disque};
pub use plan::{couleur, plan};
pub use traductions::{AJOUTEES, LANGUES, Traductions};

/// Ce qu'il faut corriger, et dans quel fichier.
#[derive(Debug)]
pub struct Erreur {
    pub fichier: String,
    pub message: String,
}

impl fmt::Display for Erreur {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{} : {}", self.fichier, self.message)
    }
}

impl std::error::Error for Erreur {}

/// Une exposition lue : le chemin de son fichier, son adresse sur le site et son contenu.
pub struct Lue {
    pub chemin: String,
    pub slug: String,
    pub file: File,
}

/// Les noms que le site garde pour ses propres pages.
const RESERVES: [&str; 5] = ["ajouter", "pkg", "tableaux", "donnees", "404"];

/// Toutes les expositions d'un dossier, dans l'ordre de l'accueil.
pub fn lire(dossier: &Path) -> Result<Vec<Lue>, Erreur> {
    let erreur = |fichier: &Path, message: String| Erreur { fichier: fichier.display().to_string(), message };
    let mut lues = Vec::new();
    for entree in std::fs::read_dir(dossier).map_err(|e| erreur(dossier, format!("dossier illisible ({e})")))? {
        let chemin = entree.map_err(|e| erreur(dossier, format!("dossier illisible ({e})")))?.path();
        if chemin.extension().is_none_or(|x| x != "toml") {
            continue;
        }
        let slug = chemin.file_stem().unwrap_or_default().to_string_lossy().to_string();
        let ok = !slug.is_empty()
            && slug.chars().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '-')
            && !RESERVES.contains(&slug.as_str());
        if !ok {
            return Err(erreur(
                &chemin,
                "le nom du fichier donne l'adresse de l'exposition : minuscules sans accents, chiffres et tirets \
                 seulement (par exemple monet.toml), et pas ajouter, pkg, tableaux, donnees ou 404"
                    .into(),
            ));
        }
        let texte = std::fs::read_to_string(&chemin).map_err(|e| erreur(&chemin, format!("fichier illisible ({e})")))?;
        let file = toml::from_str(&texte).map_err(|e| erreur(&chemin, format!("le fichier est mal écrit :\n{e}")))?;
        lues.push(Lue { chemin: chemin.display().to_string(), slug, file });
    }
    if lues.is_empty() {
        return Err(erreur(dossier, "il faut au moins une exposition (un fichier .toml)".into()));
    }
    lues.sort_by(|a: &Lue, b: &Lue| (a.file.exposition.ordre, &a.slug).cmp(&(b.file.exposition.ordre, &b.slug)));
    Ok(lues)
}
