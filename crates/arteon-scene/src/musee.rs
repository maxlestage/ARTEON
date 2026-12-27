//! Un musée tel qu'il voyage : un seul fichier par exposition (`musee.json`), que lisent le navigateur
//! et iOS sans rien connaître des fichiers `.toml`. Écrit par `arteon-catalogue`.

use arteon_core::plan::{Door, Room};

use crate::{Frame, Scene, Statue, Tableau};

/// La version du format ; une version inconnue est refusée.
pub const VERSION_MUSEE: u32 = 1;

/// Une exposition, prête à être visitée.
#[derive(Clone, Debug)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
pub struct Musee {
    pub version: u32,
    /// Son adresse sur le site (`van-gogh`).
    pub slug: String,
    pub titre: String,
    pub salles: Vec<Room>,
    pub oeuvres: Vec<Accrochee>,
    pub statues: Vec<Statue>,
}

/// Un tableau accroché, son cadre et son cartel.
#[derive(Clone, Debug)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
pub struct Accrochee {
    /// Son nom dans l'exposition, qui ne change pas (`iris`).
    pub slug: String,
    pub titre: String,
    pub artiste: String,
    pub annee: String,
    /// Le chemin de son image, relatif au site (`tableaux/van-gogh/iris.jpg`).
    pub image: String,
    pub tableau: Tableau,
    pub cadre: Frame,
}

impl Musee {
    /// La scène du musée : ses obstacles et sa visite.
    pub fn scene(&self) -> Scene<'_, String, Vec<Door>> {
        Scene::new(&self.salles, self.oeuvres.iter().map(|o| o.tableau).collect(), self.statues.clone())
    }

    /// La même, qui garde ses salles : le musée peut disparaître.
    pub fn into_scene(self) -> Scene<'static, String, Vec<Door>> {
        Scene::new(self.salles, self.oeuvres.iter().map(|o| o.tableau).collect(), self.statues)
    }
}
