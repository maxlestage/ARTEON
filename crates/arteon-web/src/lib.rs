//! Un musée dans une page : la page donne une toile (`<canvas>`), le fichier `musee.json` et les images,
//! puis demande une image à la fois. `page/index.html` montre comment.
#![cfg(target_arch = "wasm32")]

use arteon_scene::{Mode, Moves};
use wasm_bindgen::prelude::*;
use web_sys::HtmlCanvasElement;

/// Une visite en cours (`arteon_render::Visite`).
#[wasm_bindgen]
pub struct Visite(arteon_render::Visite, bool);

fn erreur(e: impl std::fmt::Display) -> JsError {
    JsError::new(&e.to_string())
}

#[wasm_bindgen]
impl Visite {
    /// Entre dans le musée décrit par `musee` (le texte de `musee.json`). `webgl` : dessiner en WebGL 2 même
    /// si WebGPU est là, car un casque (WebXR) ne montre que du WebGL.
    pub async fn ouvrir(toile: HtmlCanvasElement, musee: String, webgl: bool) -> Result<Visite, JsError> {
        let musee = serde_json::from_str(&musee).map_err(|e| erreur(format!("musee.json : {e}")))?;
        let taille = (toile.width(), toile.height());
        // WebGPU s'il marche vraiment ici, sinon WebGL 2.
        let mut voulue = wgpu::InstanceDescriptor::new_without_display_handle();
        if webgl {
            voulue.backends = wgpu::Backends::GL;
        }
        let instance = wgpu::util::new_instance_with_webgpu_detection(voulue).await;
        let surface = instance.create_surface(wgpu::SurfaceTarget::Canvas(toile)).map_err(erreur)?;
        arteon_render::Visite::ouvrir(&instance, surface, taille, musee).await.map(|v| Visite(v, false)).map_err(erreur)
    }

    /// Ce qui dessine : « WebGPU » ou « WebGL 2 ».
    pub fn moteur(&self) -> String {
        if self.0.moteur() == wgpu::Backend::BrowserWebGpu { "WebGPU" } else { "WebGL 2" }.into()
    }

    /// Le plus grand côté d'une image, en points.
    pub fn image_max(&self) -> u32 {
        self.0.image_max()
    }

    /// Ajoute au musée une aile où sont accrochées `oeuvres`, à la suite de ses tableaux :
    /// `[{"slug", "titre", "artiste", "annee", "image", "proportions"}]`, où `proportions` est la largeur
    /// divisée par la hauteur. `nom` est celui de ses galeries, suivi de leur numéro. Rend le musée agrandi,
    /// ou rien, sans rien changer, s'il n'y a rien à accrocher ou aucun mur libre.
    pub fn agrandir(&mut self, oeuvres: &str, nom: &str) -> Result<Option<String>, JsError> {
        let oeuvres = serde_json::from_str(oeuvres).map_err(erreur)?;
        if !self.0.agrandir(oeuvres, |n| format!("{nom} {n}")) {
            return Ok(None);
        }
        serde_json::to_string(self.0.musee()).map(Some).map_err(erreur)
    }

    /// L'image du tableau `i` est arrivée (`rgba`, comme la rend `getImageData`).
    pub fn image(&mut self, i: usize, largeur: u32, hauteur: u32, rgba: &[u8]) {
        self.0.image(i, largeur, hauteur, rgba);
    }

    /// Le cartel du tableau `i`, dessiné par la page dans une image de proportions 8 × 5.
    pub fn cartel(&mut self, i: usize, largeur: u32, hauteur: u32, rgba: &[u8]) {
        self.0.cartel(i, largeur, hauteur, rgba);
    }

    /// Le maillage de la sculpture `i` est arrivé.
    pub fn sculpture(&mut self, i: usize, octets: &[u8]) -> Result<(), JsError> {
        self.0.sculpture(i, octets).map_err(erreur)
    }

    /// La toile a changé de taille.
    pub fn taille(&mut self, largeur: u32, hauteur: u32) {
        self.0.taille(largeur, hauteur);
    }

    /// La part de l'image (de 0 à 1) que la page couvre en haut et en bas.
    pub fn bandes(&mut self, haut: f32, bas: f32) {
        self.0.bandes(haut, bas);
    }

    /// Aller devant l'œuvre `i` : un tableau, ou une sculpture à la suite des tableaux.
    pub fn aller(&mut self, i: usize) {
        self.0.aller(i);
    }

    /// Où est le visiteur sur le plan : x, z (en mètres) et son cap (il regarde vers sin, cos).
    pub fn place(&self) -> Vec<f32> {
        self.0.place().to_vec()
    }

    /// La visite guidée ne quitte pas l'œuvre où elle s'arrête, tant que c'est vrai (on la commente).
    pub fn attendre(&mut self, devant: bool) {
        self.1 = devant;
    }

    /// Une image de plus, `dt` secondes après la précédente : `avance` et `cote` vont de -1 à 1,
    /// `tourne` et `penche` sont en radians. Rend l'œuvre regardée : le rang du tableau, le nombre de
    /// tableaux plus le rang de la sculpture, ou -1.
    #[allow(clippy::too_many_arguments)]
    pub fn avancer(
        &mut self,
        dt: f32,
        libre: bool,
        pause: bool,
        saut: i32,
        avance: f32,
        cote: f32,
        court: bool,
        tourne: f32,
        penche: f32,
    ) -> i32 {
        let moves = Moves {
            mode: if libre { Mode::Free } else { Mode::Guided },
            paused: pause,
            jump: saut,
            forward: avance,
            strafe: cote,
            run: court,
            wait: self.1,
            turn: tourne,
            tilt: penche,
            ..Default::default()
        };
        self.0.avancer(dt, moves).map_or(-1, |i| i as i32)
    }

    /// Une image de plus dans un casque, dessinée sur la toile, un œil à côté de l'autre ; la page la copie
    /// ensuite dans celle du casque. `yeux` : 36 nombres par œil, d'après WebXR : sa projection (16), la
    /// matrice de sa pose dans un espace posé au sol (16), et sa part de la toile (x, y depuis le haut,
    /// largeur, hauteur). `tourne` tourne le visiteur d'un coup. Rend l'œuvre regardée, comme `avancer`.
    pub fn avancer_casque(&mut self, dt: f32, avance: f32, cote: f32, tourne: f32, yeux: &[f32]) -> i32 {
        let matrice = |v: &[f32]| std::array::from_fn(|c| std::array::from_fn(|l| v[c * 4 + l]));
        let yeux: Vec<_> = yeux
            .chunks_exact(36)
            .map(|v| (matrice(&v[..16]), matrice(&v[16..32]), std::array::from_fn(|i| v[32 + i] as u32)))
            .collect();
        let moves = Moves { forward: avance, strafe: cote, turn: tourne, ..Default::default() };
        self.0.avancer_casque(dt, moves, &yeux).map_or(-1, |i| i as i32)
    }
}
