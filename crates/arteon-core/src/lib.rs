//! Ce que tout ARTEON partage : les langues, les années et la règle du domaine public. Ni moteur 3D,
//! ni navigateur, ni réseau, ni dépendance ; les types des expositions y viendront
//! (documentation/architecture.md).

mod dates;
pub mod domaine_public;
mod langue;

pub use dates::years_in;
pub use langue::Lang;
