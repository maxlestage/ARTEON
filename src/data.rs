//! Le fichier de données d'une exposition (`donnees/<nom>.bin`, écrit par `build.rs`) :
//! les cases des mosaïques et les maillages des sculptures. Le navigateur le télécharge
//! avant de construire la scène ; les tests le lisent sur le disque.

use arteon_scene::Shape;

use crate::artworks::{Exhibition, Mosaic, Sculpture};

/// Le fichier de données d'une exposition, en mémoire.
#[derive(Clone, Debug)]
pub struct ExhibitionData {
    bytes: Vec<u8>,
}

impl ExhibitionData {
    /// Vérifie un fichier téléchargé : son en-tête et sa taille.
    pub fn new(ex: &Exhibition, bytes: Vec<u8>) -> Result<ExhibitionData, String> {
        if bytes.len() != ex.data_size as usize || !bytes.starts_with(b"ARTN\x01") {
            return Err(crate::tf!(
                "données de « {} » invalides ({} octets au lieu de {})",
                "invalid data for “{}” ({} bytes instead of {})",
                "datos de «{}» no válidos ({} bytes en lugar de {})",
                ex.slug,
                bytes.len(),
                ex.data_size
            ));
        }
        Ok(ExhibitionData { bytes })
    }

    /// Le fichier écrit par `build.rs`, lu sur le disque (serveur et tests).
    #[cfg(not(target_arch = "wasm32"))]
    pub fn load(ex: &Exhibition) -> Result<ExhibitionData, String> {
        let path = format!("{}/{}.bin", crate::artworks::DATA_DIR, ex.slug);
        let bytes = std::fs::read(&path).map_err(|e| format!("{path} : {e}"))?;
        ExhibitionData::new(ex, bytes)
    }

    /// Les données d'un musée agrandi au moment de la visite ([`crate::aile`]) : celles du
    /// fichier, suivies des mosaïques des œuvres ajoutées.
    pub fn extended(bytes: Vec<u8>) -> ExhibitionData {
        ExhibitionData { bytes }
    }

    /// Tous les octets.
    pub fn bytes(&self) -> &[u8] {
        &self.bytes
    }

    /// Les cases d'une mosaïque.
    pub fn cells(&self, mosaic: &Mosaic) -> &[u8] {
        let start = mosaic.offset as usize;
        &self.bytes[start..start + mosaic.len()]
    }

    /// Le maillage d'une sculpture, mis à sa hauteur (en mètres), posé sur y = 0 et centré sur
    /// l'origine, avant rotation.
    pub fn sculpture(&self, sculpture: &Sculpture) -> Shape {
        let start = sculpture.mesh.offset as usize;
        let bytes = &self.bytes[start..start + sculpture.mesh.size as usize];
        Shape::maillage(bytes, sculpture.height).unwrap_or_default()
    }
}
