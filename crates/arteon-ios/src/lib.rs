//! Le pont entre Swift et le moteur : les fonctions C d'`include/arteon.h`, qui dit comment les appeler.

use std::cell::RefCell;
use std::ffi::c_char;
use std::panic::AssertUnwindSafe;
use std::sync::Once;

use arteon_scene::{Invitee, Mode, Moves, Musee};

/// Ce que demande le visiteur depuis la dernière image (`ArteonGestes`).
#[repr(C)]
#[derive(Clone, Copy, Debug)]
pub struct Gestes {
    pub libre: bool,
    pub pause: bool,
    pub court: bool,
    pub attend: bool,
    pub saut: i32,
    pub avance: f32,
    pub cote: f32,
    pub tourne: f32,
    pub penche: f32,
}

impl From<Gestes> for Moves {
    fn from(g: Gestes) -> Moves {
        // Un doigt peut donner n'importe quoi ; le visiteur, lui, reste quelque part.
        let fini = |v: f32| if v.is_finite() { v } else { 0.0 };
        Moves {
            mode: if g.libre { Mode::Free } else { Mode::Guided },
            paused: g.pause,
            jump: g.saut,
            forward: fini(g.avance),
            strafe: fini(g.cote),
            run: g.court,
            wait: g.attend,
            turn: fini(g.tourne),
            tilt: fini(g.penche),
            ..Default::default()
        }
    }
}

/// Le musée d'un `musee.json`.
pub fn lire(octets: &[u8]) -> Result<Musee, String> {
    serde_json::from_slice(octets).map_err(|e| format!("musee.json : {e}"))
}

/// Les œuvres d'une aile, dans l'ordre où les accrocher ; aucune si le texte est illisible.
pub fn invitees(octets: &[u8]) -> Vec<Invitee> {
    serde_json::from_slice(octets).unwrap_or_default()
}

/// Écrit `texte` dans `tampon`, coupé entre deux lettres s'il est trop long, et terminé par un zéro.
///
/// # Safety
/// `tampon` est nul, ou reçoit `taille` octets.
pub unsafe fn ecrire(texte: &str, tampon: *mut c_char, taille: usize) {
    if tampon.is_null() || taille == 0 {
        return;
    }
    let fin = texte.floor_char_boundary(taille - 1);
    unsafe {
        std::ptr::copy_nonoverlapping(texte.as_ptr(), tampon.cast::<u8>(), fin);
        *tampon.add(fin) = 0;
    }
}

/// Les `taille` octets que Swift prête le temps d'un appel ; rien si l'adresse est nulle.
///
/// # Safety
/// `octets` est nul, ou montre `taille` octets lisibles pendant tout l'appel.
pub unsafe fn preter<'a>(octets: *const u8, taille: usize) -> &'a [u8] {
    if octets.is_null() { &[] } else { unsafe { std::slice::from_raw_parts(octets, taille) } }
}

/// Fait `action` ; si le moteur panique, dit pourquoi et où, au lieu de fermer l'application.
pub fn tenter<T>(action: impl FnOnce() -> T) -> Result<T, String> {
    static ECOUTE: Once = Once::new();
    thread_local!(static PANNE: RefCell<Option<String>> = const { RefCell::new(None) });
    ECOUTE.call_once(|| {
        let avant = std::panic::take_hook();
        std::panic::set_hook(Box::new(move |info| {
            PANNE.with(|p| *p.borrow_mut() = Some(info.to_string()));
            avant(info);
        }));
    });
    std::panic::catch_unwind(AssertUnwindSafe(action))
        .map_err(|_| PANNE.with(|p| p.borrow_mut().take()).unwrap_or_else(|| "panne du moteur".to_owned()))
}

/// Ce que Swift tient (`ArteonVisite`) : la visite, ou la panne qui l'a arrêtée.
pub struct Tenue<V> {
    visite: Option<V>,
    panne: String,
}

impl<V> Tenue<V> {
    pub fn new(visite: V) -> Self {
        Tenue { visite: Some(visite), panne: String::new() }
    }

    /// Fait `action`, sauf si la visite est en panne ; `None` : elle l'est.
    pub fn faire<T>(&mut self, action: impl FnOnce(&mut V) -> T) -> Option<T> {
        let visite = self.visite.as_mut()?;
        match tenter(|| action(visite)) {
            Ok(rendu) => Some(rendu),
            Err(panne) => {
                self.panne = panne;
                // La visite est peut-être à moitié changée : on ne s'en sert plus, on ne la détruit pas.
                std::mem::forget(self.visite.take());
                None
            }
        }
    }

    pub fn panne(&self) -> &str {
        &self.panne
    }
}

#[cfg(target_vendor = "apple")]
mod pont {
    use std::ffi::{c_char, c_void};

    use super::{Gestes, Tenue, ecrire, invitees, lire, preter, tenter};

    type Visite = Tenue<arteon_render::Visite>;

    /// # Safety
    /// Comme le dit `arteon.h` : `couche` est un `CAMetalLayer` qui vit plus longtemps que la visite.
    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn arteon_ouvrir(
        couche: *mut c_void,
        largeur: u32,
        hauteur: u32,
        musee: *const u8,
        musee_taille: usize,
        erreur: *mut c_char,
        erreur_taille: usize,
    ) -> *mut Visite {
        let ouvrir = || {
            if couche.is_null() {
                return Err("pas de couche Metal".to_owned());
            }
            let musee = lire(unsafe { preter(musee, musee_taille) })?;
            let instance = wgpu::Instance::new(wgpu::InstanceDescriptor::new_without_display_handle());
            let cible = wgpu::SurfaceTargetUnsafe::CoreAnimationLayer(couche);
            let surface = unsafe { instance.create_surface_unsafe(cible) }.map_err(|e| e.to_string())?;
            pollster::block_on(arteon_render::Visite::ouvrir(&instance, surface, (largeur, hauteur), musee))
        };
        match tenter(ouvrir).and_then(|r| r) {
            Ok(visite) => Box::into_raw(Box::new(Tenue::new(visite))),
            Err(e) => {
                unsafe { ecrire(&e, erreur, erreur_taille) };
                std::ptr::null_mut()
            }
        }
    }

    /// # Safety
    /// `visite` vient d'`arteon_ouvrir` et ne sert plus ensuite.
    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn arteon_fermer(visite: *mut Visite) {
        if !visite.is_null() {
            let mut tenue = unsafe { Box::from_raw(visite) };
            let _ = tenter(|| tenue.visite.take());
        }
    }

    /// # Safety
    /// `visite` vient d'`arteon_ouvrir` ; `texte` est nul ou reçoit `taille` octets.
    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn arteon_panne(visite: *const Visite, texte: *mut c_char, taille: usize) {
        if let Some(visite) = unsafe { visite.as_ref() } {
            unsafe { ecrire(visite.panne(), texte, taille) };
        }
    }

    /// # Safety
    /// `visite` vient d'`arteon_ouvrir` ; `gestes` est nul ou lisible.
    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn arteon_avancer(visite: *mut Visite, dt: f32, gestes: *const Gestes) -> i32 {
        let Some(visite) = (unsafe { visite.as_mut() }) else { return -1 };
        let gestes = unsafe { gestes.as_ref() }.map(|g| (*g).into()).unwrap_or_default();
        let dt = if dt.is_finite() { dt } else { 0.0 };
        visite.faire(|v| v.avancer(dt, gestes).map_or(-1, |i| i as i32)).unwrap_or(-2)
    }

    /// # Safety
    /// `visite` vient d'`arteon_ouvrir`.
    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn arteon_taille(visite: *mut Visite, largeur: u32, hauteur: u32) {
        if let Some(visite) = unsafe { visite.as_mut() } {
            visite.faire(|v| v.taille(largeur, hauteur));
        }
    }

    /// # Safety
    /// `visite` vient d'`arteon_ouvrir`.
    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn arteon_bandes(visite: *mut Visite, haut: f32, bas: f32) {
        if let Some(visite) = unsafe { visite.as_mut() } {
            visite.faire(|v| v.bandes(haut, bas));
        }
    }

    /// # Safety
    /// `visite` vient d'`arteon_ouvrir`.
    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn arteon_aller(visite: *mut Visite, oeuvre: u32) {
        if let Some(visite) = unsafe { visite.as_mut() } {
            visite.faire(|v| v.aller(oeuvre as usize));
        }
    }

    /// # Safety
    /// `visite` vient d'`arteon_ouvrir` ; `place` est nul ou reçoit trois nombres.
    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn arteon_place(visite: *mut Visite, place: *mut f32) -> bool {
        let Some(visite) = (unsafe { visite.as_mut() }) else { return false };
        let Some(ici) = visite.faire(|v| v.place()).filter(|_| !place.is_null()) else { return false };
        unsafe { std::ptr::copy_nonoverlapping(ici.as_ptr(), place, ici.len()) };
        true
    }

    /// # Safety
    /// `visite` vient d'`arteon_ouvrir` ; `oeuvres` montre `taille` octets.
    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn arteon_agrandir(visite: *mut Visite, oeuvres: *const u8, taille: usize) -> bool {
        let Some(visite) = (unsafe { visite.as_mut() }) else { return false };
        let invitees = invitees(unsafe { preter(oeuvres, taille) });
        visite.faire(|v| v.agrandir(invitees, |_| String::new())).unwrap_or(false)
    }

    /// # Safety
    /// `visite` vient d'`arteon_ouvrir` ; `rgba` montre largeur × hauteur × 4 octets.
    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn arteon_image(visite: *mut Visite, tableau: u32, largeur: u32, hauteur: u32, rgba: *const u8) {
        if let Some(visite) = unsafe { visite.as_mut() } {
            let rgba = unsafe { preter(rgba, largeur as usize * hauteur as usize * 4) };
            visite.faire(|v| v.image(tableau as usize, largeur, hauteur, rgba));
        }
    }

    /// # Safety
    /// `visite` vient d'`arteon_ouvrir` ; `rgba` montre largeur × hauteur × 4 octets.
    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn arteon_cartel(visite: *mut Visite, tableau: u32, largeur: u32, hauteur: u32, rgba: *const u8) {
        if let Some(visite) = unsafe { visite.as_mut() } {
            let rgba = unsafe { preter(rgba, largeur as usize * hauteur as usize * 4) };
            visite.faire(|v| v.cartel(tableau as usize, largeur, hauteur, rgba));
        }
    }

    /// # Safety
    /// `visite` vient d'`arteon_ouvrir` ; `octets` montre `taille` octets.
    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn arteon_sculpture(visite: *mut Visite, sculpture: u32, octets: *const u8, taille: usize) -> bool {
        let Some(visite) = (unsafe { visite.as_mut() }) else { return false };
        let octets = unsafe { preter(octets, taille) };
        visite.faire(|v| v.sculpture(sculpture as usize, octets).is_ok()).unwrap_or(false)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_error_fits_its_buffer() {
        let mut tampon = [1 as c_char; 6];
        // « é » tient sur deux octets : il n'est pas coupé.
        unsafe { ecrire("musée fermé", tampon.as_mut_ptr(), 5) };
        assert_eq!(tampon.map(|c| c as u8), [b'm', b'u', b's', 0, 1, 1]);
        unsafe { ecrire("ici", tampon.as_mut_ptr(), 6) };
        assert_eq!(&tampon.map(|c| c as u8)[..4], b"ici\0");
        unsafe { ecrire("rien", std::ptr::null_mut(), 6) };
    }

    #[test]
    fn a_panic_stops_the_visit_not_the_app() {
        let mut tenue = Tenue::new(vec![1]);
        assert_eq!((tenue.faire(|v| v.len()), tenue.panne()), (Some(1), ""));
        assert_eq!(tenue.faire(|v| v[7]), None);
        assert!(tenue.panne().contains("lib.rs") && tenue.panne().contains("index"), "{}", tenue.panne());
        // En panne, elle ne fait plus rien et garde la première raison.
        let raison = tenue.panne().to_owned();
        assert_eq!((tenue.faire(|v| v.len()), tenue.panne()), (None, raison.as_str()));
    }

    #[test]
    fn a_bad_museum_says_why() {
        assert!(lire(b"{}").unwrap_err().starts_with("musee.json"));
        assert!(lire(unsafe { preter(std::ptr::null(), 12) }).is_err());
    }

    #[test]
    fn a_wing_comes_as_swift_writes_it() {
        let texte = r#"[{"slug":"met-1","titre":"Iris","artiste":"","annee":"1890","image":"","proportions":1.25}]"#;
        let aile = invitees(texte.as_bytes());
        assert_eq!((aile.len(), aile[0].slug.as_str(), aile[0].proportions), (1, "met-1", 1.25));
        assert!(invitees(b"[{}]").is_empty());
    }

    #[test]
    fn wild_gestures_are_ignored() {
        let g = Gestes { libre: true, pause: false, court: true, attend: true, saut: 0, avance: f32::NAN, cote: 0.5, tourne: f32::INFINITY, penche: 0.1 };
        let m = Moves::from(g);
        assert_eq!((m.mode, m.forward, m.strafe, m.turn, m.tilt), (Mode::Free, 0.0, 0.5, 0.0, 0.1));
    }
}
