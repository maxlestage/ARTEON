//! Le rendu d'ARTEON 2.0 : un musée d'`arteon-scene`, dessiné avec wgpu (WebGPU ou WebGL dans le
//! navigateur, Metal sur iOS, Vulkan ailleurs). Ni moteur de jeu, ni fenêtre : l'appelant donne la
//! surface, la position du visiteur et les images des œuvres (documentation/architecture.md).

mod modele;
mod regard;
mod rendu;
mod visite;

pub use modele::{CARTEL_HAUTEUR, CARTEL_LARGEUR, Decor, Lampe, Matiere, Modele, Sommet, Volume};
pub use regard::{Ancrage, Oeil, Regard};
pub use rendu::{Rendu, limites};
pub use visite::Visite;
