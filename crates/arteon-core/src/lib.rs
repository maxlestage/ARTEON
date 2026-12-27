//! Ce que tout ARTEON partage : les langues, les années, le plan des salles et la règle du domaine
//! public. Ni moteur 3D, ni navigateur, ni réseau, ni dépendance ; les autres types des expositions
//! y viendront (documentation/architecture.md).

mod dates;
pub mod domaine_public;
mod langue;
pub mod plan;

pub use dates::years_in;
pub use langue::Lang;
