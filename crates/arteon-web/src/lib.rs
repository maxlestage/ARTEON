//! Un musée dans une page : la page donne une toile (`<canvas>`), le fichier `musee.json` et les images,
//! puis demande une image à la fois. `page/index.html` montre comment.
#![cfg(target_arch = "wasm32")]

use arteon_core::plan::Door;
use arteon_render::{Decor, Matiere, Modele, Rendu, Volume, limites};
use arteon_scene::{Focus, Mode, Moves, Musee, Posee, Scene, Screen, Shape, VERSION_MUSEE, Visitor};
use wasm_bindgen::prelude::*;
use web_sys::HtmlCanvasElement;

/// Une visite en cours.
#[wasm_bindgen]
pub struct Visite {
    scene: Scene<'static, String, Vec<Door>>,
    sculptures: Vec<Posee>,
    visiteur: Visitor,
    rendu: Rendu,
    device: wgpu::Device,
    queue: wgpu::Queue,
    surface: wgpu::Surface<'static>,
    reglages: wgpu::SurfaceConfiguration,
    moteur: &'static str,
    /// Où aller à la prochaine image.
    but: Option<Focus>,
    /// La part de l'image que la page couvre, en haut et en bas.
    bandes: (f32, f32),
}

fn erreur(quoi: &str, e: impl std::fmt::Display) -> JsError {
    JsError::new(&format!("{quoi} : {e}"))
}

#[wasm_bindgen]
impl Visite {
    /// Entre dans le musée décrit par `musee` (le texte de `musee.json`).
    pub async fn ouvrir(toile: HtmlCanvasElement, musee: String) -> Result<Visite, JsError> {
        let musee: Musee = serde_json::from_str(&musee).map_err(|e| erreur("musee.json", e))?;
        if musee.version != VERSION_MUSEE {
            return Err(erreur("musee.json", format!("version {} inconnue", musee.version)));
        }
        let taille = (toile.width().max(1), toile.height().max(1));
        // WebGPU s'il marche vraiment ici, sinon WebGL 2.
        let instance = wgpu::util::new_instance_with_webgpu_detection(wgpu::InstanceDescriptor::new_without_display_handle()).await;
        let surface = instance.create_surface(wgpu::SurfaceTarget::Canvas(toile)).map_err(|e| erreur("toile", e))?;
        let demande = wgpu::RequestAdapterOptions { compatible_surface: Some(&surface), ..Default::default() };
        let carte = instance.request_adapter(&demande).await.map_err(|e| erreur("carte graphique", e))?;
        let moteur = if carte.get_info().backend == wgpu::Backend::BrowserWebGpu { "WebGPU" } else { "WebGL 2" };
        let demande = wgpu::DeviceDescriptor { required_limits: limites(&carte), ..Default::default() };
        let (device, queue) = carte.request_device(&demande).await.map_err(|e| erreur("carte graphique", e))?;
        let reglages = surface
            .get_default_config(&carte, taille.0, taille.1)
            .ok_or_else(|| erreur("toile", "la carte graphique ne sait pas y dessiner"))?;
        surface.configure(&device, &reglages);
        let decor = Decor { cadres: musee.oeuvres.iter().map(|o| o.cadre).collect() };
        let sculptures = musee.sculptures.clone();
        let scene = musee.into_scene();
        let rendu = Rendu::new(&device, &queue, reglages.format, Modele::new(&scene, &decor));
        let visiteur = Visitor::new(&scene);
        Ok(Visite { scene, sculptures, visiteur, rendu, device, queue, surface, reglages, moteur, but: None, bandes: (0.0, 0.0) })
    }

    /// Ce qui dessine : « WebGPU » ou « WebGL 2 ».
    pub fn moteur(&self) -> String {
        self.moteur.into()
    }

    /// Le plus grand côté d'une image, en points.
    pub fn image_max(&self) -> u32 {
        self.device.limits().max_texture_dimension_2d
    }

    /// L'image du tableau `i` est arrivée (`rgba`, comme la rend `getImageData`).
    pub fn image(&mut self, i: usize, largeur: u32, hauteur: u32, rgba: &[u8]) {
        self.rendu.image(&self.device, &self.queue, i, largeur, hauteur, rgba);
    }

    /// Le cartel du tableau `i`, dessiné par la page dans une image de proportions 8 × 5.
    pub fn cartel(&mut self, i: usize, largeur: u32, hauteur: u32, rgba: &[u8]) {
        self.rendu.cartel(&self.device, &self.queue, i, largeur, hauteur, rgba);
    }

    /// Le maillage de la sculpture `i` est arrivé.
    pub fn sculpture(&mut self, i: usize, octets: &[u8]) -> Result<(), JsError> {
        let s = self.sculptures.get(i).ok_or_else(|| erreur("sculpture", format!("{i} n'est pas du musée")))?;
        let forme = Shape::maillage(octets, s.statue.height).ok_or_else(|| erreur(&s.titre, "maillage illisible"))?;
        let matiere = Matiere { couleur: s.couleur, rugosite: s.rugosite, metal: s.metal };
        self.rendu.sculpture(&self.device, i, &Volume { matiere, forme });
        Ok(())
    }

    /// La toile a changé de taille.
    pub fn taille(&mut self, largeur: u32, hauteur: u32) {
        let max = self.device.limits().max_texture_dimension_2d;
        (self.reglages.width, self.reglages.height) = (largeur.clamp(1, max), hauteur.clamp(1, max));
        self.surface.configure(&self.device, &self.reglages);
    }

    /// La part de l'image (de 0 à 1) que la page couvre en haut et en bas : les tableaux se cadrent dans
    /// ce qui reste.
    pub fn bandes(&mut self, haut: f32, bas: f32) {
        self.bandes = (haut.clamp(0.0, 0.4), bas.clamp(0.0, 0.4));
    }

    /// Aller devant le tableau `i`.
    pub fn aller(&mut self, i: usize) {
        if i < self.scene.tableaux.len() {
            self.but = Some(Focus::Art(i));
        }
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
            go_to: self.but.take(),
            teleport: None,
            forward: avance.clamp(-1.0, 1.0),
            strafe: cote.clamp(-1.0, 1.0),
            run: court,
            turn: tourne,
            tilt: penche,
        };
        let taille = (self.reglages.width, self.reglages.height);
        let ecran = Screen { aspect: taille.0 as f32 / taille.1 as f32, top: self.bandes.0, bottom: self.bandes.1 };
        // Une page restée cachée ne fait pas un bond de plusieurs minutes.
        let pose = self.visiteur.advance(&self.scene, moves, dt.clamp(0.0, 0.1), ecran);
        use wgpu::CurrentSurfaceTexture::{Outdated, Success, Suboptimal};
        match self.surface.get_current_texture() {
            Success(image) | Suboptimal(image) => {
                let vue = image.texture.create_view(&Default::default());
                self.rendu.dessiner(&self.device, &self.queue, &vue, taille, pose.into());
                self.queue.present(image);
            }
            Outdated => self.surface.configure(&self.device, &self.reglages),
            _ => {}
        }
        match pose.focus {
            Some(Focus::Art(i)) => i as i32,
            Some(Focus::Sculpture(i)) => (self.scene.tableaux.len() + i) as i32,
            None => -1,
        }
    }
}
