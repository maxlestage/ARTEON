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
    pub sculptures: Vec<Posee>,
}

/// Une sculpture posée, sa matière et son cartel.
#[derive(Clone, Debug)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
pub struct Posee {
    pub slug: String,
    pub titre: String,
    pub artiste: String,
    pub annee: String,
    /// Le chemin de son maillage, relatif au site (`sculptures/buddha.bin`), que lit
    /// [`Shape::maillage`](crate::Shape::maillage).
    pub maillage: String,
    pub statue: Statue,
    pub couleur: [u8; 3],
    /// De 0 à 1.
    pub rugosite: f32,
    pub metal: f32,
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
        Scene::new(&self.salles, self.oeuvres.iter().map(|o| o.tableau).collect(), self.sculptures.iter().map(|s| s.statue).collect())
    }

    /// La même, qui garde ses salles : le musée peut disparaître.
    pub fn into_scene(self) -> Scene<'static, String, Vec<Door>> {
        Scene::new(self.salles, self.oeuvres.iter().map(|o| o.tableau).collect(), self.sculptures.iter().map(|s| s.statue).collect())
    }
}
