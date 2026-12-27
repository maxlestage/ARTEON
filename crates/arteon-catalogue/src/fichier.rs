//! Le fichier d'une exposition (`expositions/<nom>.toml`), tel qu'il est écrit : un champ inconnu
//! ou manquant est une erreur.

use serde::Deserialize;

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct File {
    pub exposition: Exposition,
    #[serde(default)]
    pub salles: Vec<Salle>,
    #[serde(default)]
    pub oeuvres: Vec<Oeuvre>,
    #[serde(default)]
    pub sculptures: Vec<SculptureToml>,
    #[serde(default)]
    pub artistes: Vec<Artiste>,
    pub musee: Option<Musee>,
}

/// Le bâtiment de l'exposition : le vrai musée dont il s'inspire, et ce qu'il en garde.
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Musee {
    pub nom: String,
    #[serde(default)]
    pub ville: String,
    #[serde(default)]
    pub architecte: String,
    #[serde(default)]
    pub construction: String,
    #[serde(default)]
    pub presentation: String,
    #[serde(default)]
    pub ici: String,
}

/// Un artiste de l'exposition : sa vie et sa manière.
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Artiste {
    pub nom: String,
    #[serde(default)]
    pub vie: String,
    #[serde(default)]
    pub biographie: String,
    #[serde(default)]
    pub style: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Exposition {
    #[serde(default = "last")]
    pub ordre: i64,
    pub nom_court: String,
    #[serde(default = "default_color")]
    pub couleur: String,
    pub titre: String,
    pub artiste: String,
    pub dates: String,
    pub accroche: String,
    pub introduction: String,
    pub vitrine: Option<String>,
    /// Le cadre des œuvres, par défaut : dore, baroque, ebene, bois, blanc, noir,
    /// estampe ou aucun.
    #[serde(default = "default_frame")]
    pub cadre: String,
    /// Le style ou le mouvement (« Renaissance italienne »), pour l'accueil.
    #[serde(default)]
    pub mouvement: String,
    /// Une exposition éphémère, refaite chaque semaine par outils/ephemeres.py : ses
    /// œuvres n'ont pas de notice complète ni de biographie d'artiste.
    #[serde(default)]
    pub ephemere: bool,
}

fn default_frame() -> String {
    "dore".into()
}

fn last() -> i64 {
    i64::MAX
}

fn default_color() -> String {
    "#1d3f8f".into()
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Salle {
    pub nom: String,
    #[serde(default)]
    pub theme: String,
    pub murs: Option<String>,
    pub x: Option<f32>,
    pub z: Option<f32>,
    pub largeur: Option<f32>,
    pub profondeur: Option<f32>,
    pub hauteur: Option<f32>,
    #[serde(default)]
    pub couloir: bool,
    pub portes: Option<Vec<PorteToml>>,
}

#[derive(Deserialize)]
#[serde(untagged)]
pub enum PorteToml {
    Mur(String),
    Detail {
        mur: String,
        position: Option<f32>,
        largeur: Option<f32>,
    },
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Oeuvre {
    pub titre: String,
    /// Le peintre, quand ce n'est pas celui de l'exposition (une exposition à plusieurs).
    pub artiste: Option<String>,
    pub annee: String,
    pub image: String,
    #[serde(default)]
    pub technique: String,
    #[serde(default)]
    pub collection: String,
    #[serde(default)]
    pub note: String,
    /// La notice complète : ce que l'on voit, ce qu'elle évoque, son histoire, la
    /// manière, les détails à regarder, les thèmes et une anecdote.
    #[serde(default)]
    pub description: String,
    #[serde(default)]
    pub evocation: String,
    #[serde(default)]
    pub histoire: String,
    #[serde(default)]
    pub facture: String,
    #[serde(default)]
    pub details: Vec<String>,
    #[serde(default)]
    pub themes: Vec<String>,
    #[serde(default)]
    pub anecdote: String,
    pub salle: usize,
    pub mur: String,
    pub place: Option<u8>,
    pub position: Option<f32>,
    pub largeur: f32,
    /// Le cadre de cette œuvre, s'il diffère de celui de l'exposition.
    pub cadre: Option<String>,
    /// L'auteur de la reproduction (photographe), sa licence et sa source : obligatoires
    /// pour une image sous licence libre (CC BY, CC BY-SA…).
    #[serde(default)]
    pub credit: String,
    #[serde(default)]
    pub licence: String,
    #[serde(default)]
    pub source: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SculptureToml {
    pub titre: String,
    pub artiste: String,
    pub annee: String,
    pub modele: String,
    #[serde(default)]
    pub technique: String,
    #[serde(default)]
    pub collection: String,
    #[serde(default)]
    pub note: String,
    /// La notice complète : ce que l'on voit, ce qu'elle évoque, son histoire, la
    /// manière, les détails à regarder, les thèmes et une anecdote.
    #[serde(default)]
    pub description: String,
    #[serde(default)]
    pub evocation: String,
    #[serde(default)]
    pub histoire: String,
    #[serde(default)]
    pub facture: String,
    #[serde(default)]
    pub details: Vec<String>,
    #[serde(default)]
    pub themes: Vec<String>,
    #[serde(default)]
    pub anecdote: String,
    pub salle: usize,
    #[serde(default)]
    pub x: f32,
    #[serde(default)]
    pub z: f32,
    pub hauteur: f32,
    #[serde(default)]
    pub rotation: f32,
    #[serde(default = "default_matiere")]
    pub matiere: String,
    pub socle: Option<f32>,
    /// L'axe du fichier qui pointe vers le haut : "y" (par défaut), "z" ou "-z".
    #[serde(default = "default_up")]
    pub haut: String,
}

fn default_matiere() -> String {
    "marbre".into()
}

fn default_up() -> String {
    "y".into()
}

/// L'adresse d'une œuvre dans son exposition : le nom de son fichier, sans extension.
pub fn work_slug(file: &str) -> String {
    std::path::Path::new(file)
        .file_stem()
        .and_then(|s| s.to_str())
        .unwrap_or(file)
        .to_owned()
}
