//! Une visite : le musée, le visiteur, et la surface où il se dessine. Le navigateur (`arteon-web`) et
//! iOS (`arteon-ios`) n'y ajoutent que leur façon de donner la surface, les images et les gestes.

use arteon_core::plan::Door;
use arteon_scene::{Focus, Invitee, Mode, Moves, Musee, Scene, Screen, Shape, VERSION_MUSEE, Visitor};

use crate::{Ancrage, Decor, Matiere, Modele, Rendu, Volume, limites};

/// Une visite en cours.
pub struct Visite {
    musee: Musee,
    scene: Scene<'static, String, Vec<Door>>,
    visiteur: Visitor,
    rendu: Rendu,
    device: wgpu::Device,
    queue: wgpu::Queue,
    surface: wgpu::Surface<'static>,
    reglages: wgpu::SurfaceConfiguration,
    moteur: wgpu::Backend,
    /// Où aller à la prochaine image.
    but: Option<Focus>,
    /// La part de l'image que l'interface couvre, en haut et en bas.
    bandes: (f32, f32),
}

impl Visite {
    /// Entre dans un musée, dessiné sur `surface`, large de `taille` pixels.
    pub async fn ouvrir(
        instance: &wgpu::Instance,
        surface: wgpu::Surface<'static>,
        taille: (u32, u32),
        musee: Musee,
    ) -> Result<Visite, String> {
        if musee.version != VERSION_MUSEE {
            return Err(format!("musee.json : version {} inconnue", musee.version));
        }
        let sans_carte = |e: &dyn std::fmt::Display| format!("carte graphique : {e}");
        let demande = wgpu::RequestAdapterOptions { compatible_surface: Some(&surface), ..Default::default() };
        let carte = instance.request_adapter(&demande).await.map_err(|e| sans_carte(&e))?;
        let demande = wgpu::DeviceDescriptor { required_limits: limites(&carte), ..Default::default() };
        let (device, queue) = carte.request_device(&demande).await.map_err(|e| sans_carte(&e))?;
        let reglages = surface
            .get_default_config(&carte, taille.0.max(1), taille.1.max(1))
            .ok_or("la carte graphique ne sait pas dessiner ici")?;
        surface.configure(&device, &reglages);
        let (scene, modele) = batir(&musee);
        let rendu = Rendu::new(&device, &queue, reglages.format, modele);
        let visiteur = Visitor::new(&scene);
        let moteur = carte.get_info().backend;
        Ok(Visite { musee, scene, visiteur, rendu, device, queue, surface, reglages, moteur, but: None, bandes: (0.0, 0.0) })
    }

    /// Ajoute au musée une aile où sont accrochées `invitees`, à la suite de ses tableaux ; le visiteur
    /// reste où il est. Faux, et rien ne change, s'il n'y a rien à accrocher ou aucun mur libre.
    pub fn agrandir(&mut self, invitees: Vec<Invitee>, nom: impl Fn(usize) -> String) -> bool {
        if !self.musee.agrandir(invitees, nom) {
            return false;
        }
        // La visite guidée passe par l'aile en dernier : le début ne change pas (tests d'arteon-scene).
        self.visiteur.t = self.visiteur.t.rem_euclid(self.scene.duration());
        let (scene, modele) = batir(&self.musee);
        self.scene = scene;
        self.rendu.agrandir(&self.device, modele);
        true
    }

    /// Le musée visité, avec son aile.
    pub fn musee(&self) -> &Musee {
        &self.musee
    }

    /// Ce qui dessine : WebGPU, WebGL, Metal…
    pub fn moteur(&self) -> wgpu::Backend {
        self.moteur
    }

    /// Le plus grand côté d'une image, en points.
    pub fn image_max(&self) -> u32 {
        self.device.limits().max_texture_dimension_2d
    }

    /// L'image du tableau `i` est arrivée (`rgba`, ligne par ligne depuis le haut).
    pub fn image(&mut self, i: usize, largeur: u32, hauteur: u32, rgba: &[u8]) {
        self.rendu.image(&self.device, &self.queue, i, largeur, hauteur, rgba);
    }

    /// Le cartel du tableau `i`, dessiné par l'appelant dans une image de proportions 8 × 5.
    pub fn cartel(&mut self, i: usize, largeur: u32, hauteur: u32, rgba: &[u8]) {
        self.rendu.cartel(&self.device, &self.queue, i, largeur, hauteur, rgba);
    }

    /// Le maillage de la sculpture `i` est arrivé.
    pub fn sculpture(&mut self, i: usize, octets: &[u8]) -> Result<(), String> {
        let s = self.musee.sculptures.get(i).ok_or_else(|| format!("la sculpture {i} n'est pas du musée"))?;
        let forme = Shape::maillage(octets, s.statue.height).ok_or_else(|| format!("« {} » : maillage illisible", s.titre))?;
        let matiere = Matiere { couleur: s.couleur, rugosite: s.rugosite, metal: s.metal };
        self.rendu.sculpture(&self.device, i, &Volume { matiere, forme });
        Ok(())
    }

    /// La surface a changé de taille.
    pub fn taille(&mut self, largeur: u32, hauteur: u32) {
        let max = self.image_max();
        (self.reglages.width, self.reglages.height) = (largeur.clamp(1, max), hauteur.clamp(1, max));
        self.surface.configure(&self.device, &self.reglages);
    }

    /// La part de l'image (de 0 à 1) que l'interface couvre en haut et en bas : les tableaux se cadrent
    /// dans ce qui reste.
    pub fn bandes(&mut self, haut: f32, bas: f32) {
        self.bandes = (haut.clamp(0.0, 0.4), bas.clamp(0.0, 0.4));
    }

    /// Aller devant l'œuvre `i` : un tableau, ou une sculpture à la suite des tableaux.
    pub fn aller(&mut self, i: usize) {
        let tableaux = self.scene.tableaux.len();
        if i < tableaux {
            self.but = Some(Focus::Art(i));
        } else if i - tableaux < self.musee.sculptures.len() {
            self.but = Some(Focus::Sculpture(i - tableaux));
        }
    }

    /// Où est le visiteur sur le plan, en mètres (x vers l'est, z vers le sud), et son cap en radians :
    /// il regarde vers (sin, cos).
    pub fn place(&self) -> [f32; 3] {
        [self.visiteur.x, self.visiteur.z, self.visiteur.yaw]
    }

    /// Une image de plus, `dt` secondes après la précédente. Rend l'œuvre regardée : le rang du
    /// tableau, ou le nombre de tableaux plus le rang de la sculpture.
    pub fn avancer(&mut self, dt: f32, moves: Moves) -> Option<usize> {
        let moves = Moves {
            go_to: self.but.take().or(moves.go_to),
            forward: moves.forward.clamp(-1.0, 1.0),
            strafe: moves.strafe.clamp(-1.0, 1.0),
            ..moves
        };
        let taille = (self.reglages.width, self.reglages.height);
        let ecran = Screen { aspect: taille.0 as f32 / taille.1 as f32, top: self.bandes.0, bottom: self.bandes.1 };
        // Une application restée cachée ne fait pas un bond de plusieurs minutes.
        let pose = self.visiteur.advance(&self.scene, moves, dt.clamp(0.0, 0.1), ecran);
        self.montrer(|rendu, device, queue, vue| rendu.dessiner(device, queue, vue, taille, pose.into()));
        self.rang(pose.focus?)
    }

    /// Une image de plus dans un casque. `yeux` : la projection de chaque œil, sa pose (la matrice qui mène
    /// de l'œil à l'espace du casque, posé au sol) et sa part de l'écran, comme les donne WebXR. Le
    /// visiteur marche là où il regarde ; `moves.turn` le tourne d'un coup, et `aller` le mène devant une
    /// œuvre, qu'il a alors en face de lui. Rend l'œuvre regardée, comme `avancer`.
    pub fn avancer_casque(&mut self, dt: f32, moves: Moves, yeux: &[([[f32; 4]; 4], [[f32; 4]; 4], [u32; 4])]) -> Option<usize> {
        let (_, tete, _) = yeux.first()?;
        let ancrage = |v: &Visitor| Ancrage { x: v.x, z: v.z, cap: v.yaw };
        // Le manche pousse dans le sens du regard ; `advance`, lui, marche dans le sens du cap.
        let ecart = ancrage(&self.visiteur).cap(tete) - self.visiteur.yaw;
        let (s, c) = ecart.sin_cos();
        let (avant, cote) = (moves.forward.clamp(-1.0, 1.0), moves.strafe.clamp(-1.0, 1.0));
        let but = self.but.take().or(moves.go_to);
        let moves = Moves {
            mode: Mode::Free,
            go_to: but,
            forward: avant * c + cote * s,
            strafe: cote * c - avant * s,
            tilt: 0.0,
            ..moves
        };
        self.visiteur.advance(&self.scene, moves, dt.clamp(0.0, 0.1), Screen::PLAN);
        if but.is_some() {
            self.visiteur.yaw -= ecart;
        }
        let ancrage = ancrage(&self.visiteur);
        let yeux: Vec<_> = yeux.iter().map(|(projection, pose, fenetre)| ancrage.oeil(projection, pose, *fenetre)).collect();
        let taille = (self.reglages.width, self.reglages.height);
        self.montrer(|rendu, device, queue, vue| rendu.dessiner_yeux(device, queue, vue, taille, &yeux));
        self.rang(self.scene.focus_in_view(yeux[0].place, ancrage.cap(tete))?)
    }

    /// Dessine une image sur la surface.
    fn montrer(&mut self, dessiner: impl FnOnce(&mut Rendu, &wgpu::Device, &wgpu::Queue, &wgpu::TextureView)) {
        use wgpu::CurrentSurfaceTexture::{Outdated, Suboptimal, Success};
        match self.surface.get_current_texture() {
            Success(image) | Suboptimal(image) => {
                let vue = image.texture.create_view(&Default::default());
                dessiner(&mut self.rendu, &self.device, &self.queue, &vue);
                self.queue.present(image);
            }
            Outdated => self.surface.configure(&self.device, &self.reglages),
            _ => {}
        }
    }

    /// Le rang d'une œuvre : les tableaux, puis les sculptures.
    fn rang(&self, focus: Focus) -> Option<usize> {
        Some(match focus {
            Focus::Art(i) => i,
            Focus::Sculpture(i) => self.scene.tableaux.len() + i,
        })
    }
}

/// La scène d'un musée, et ses triangles.
fn batir(musee: &Musee) -> (Scene<'static, String, Vec<Door>>, Modele) {
    let decor = Decor { cadres: musee.oeuvres.iter().map(|o| o.cadre).collect() };
    let scene = musee.clone().into_scene();
    let modele = Modele::new(&scene, &decor);
    (scene, modele)
}
