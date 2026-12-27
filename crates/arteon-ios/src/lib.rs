//! Le pont entre Swift et le moteur : les fonctions C d'`include/arteon.h`, qui dit comment les appeler.

use std::ffi::c_char;

use arteon_scene::{Mode, Moves, Musee};

/// Ce que demande le visiteur depuis la dernière image (`ArteonGestes`).
#[repr(C)]
#[derive(Clone, Copy, Debug)]
pub struct Gestes {
    pub libre: bool,
    pub pause: bool,
    pub court: bool,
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

#[cfg(target_vendor = "apple")]
mod pont {
    use std::ffi::{c_char, c_void};

    use arteon_render::Visite;

    use super::{Gestes, ecrire, lire, preter};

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
            pollster::block_on(Visite::ouvrir(&instance, surface, (largeur, hauteur), musee))
        };
        match ouvrir() {
            Ok(visite) => Box::into_raw(Box::new(visite)),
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
            drop(unsafe { Box::from_raw(visite) });
        }
    }

    /// # Safety
    /// `visite` vient d'`arteon_ouvrir` ; `gestes` est nul ou lisible.
    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn arteon_avancer(visite: *mut Visite, dt: f32, gestes: *const Gestes) -> i32 {
        let Some(visite) = (unsafe { visite.as_mut() }) else { return -1 };
        let gestes = unsafe { gestes.as_ref() }.map(|g| (*g).into()).unwrap_or_default();
        visite.avancer(if dt.is_finite() { dt } else { 0.0 }, gestes).map_or(-1, |i| i as i32)
    }

    /// # Safety
    /// `visite` vient d'`arteon_ouvrir`.
    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn arteon_taille(visite: *mut Visite, largeur: u32, hauteur: u32) {
        if let Some(visite) = unsafe { visite.as_mut() } {
            visite.taille(largeur, hauteur);
        }
    }

    /// # Safety
    /// `visite` vient d'`arteon_ouvrir`.
    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn arteon_bandes(visite: *mut Visite, haut: f32, bas: f32) {
        if let Some(visite) = unsafe { visite.as_mut() } {
            visite.bandes(haut, bas);
        }
    }

    /// # Safety
    /// `visite` vient d'`arteon_ouvrir`.
    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn arteon_aller(visite: *mut Visite, oeuvre: u32) {
        if let Some(visite) = unsafe { visite.as_mut() } {
            visite.aller(oeuvre as usize);
        }
    }

    /// # Safety
    /// `visite` vient d'`arteon_ouvrir` ; `rgba` montre largeur × hauteur × 4 octets.
    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn arteon_image(visite: *mut Visite, tableau: u32, largeur: u32, hauteur: u32, rgba: *const u8) {
        if let Some(visite) = unsafe { visite.as_mut() } {
            let rgba = unsafe { preter(rgba, largeur as usize * hauteur as usize * 4) };
            visite.image(tableau as usize, largeur, hauteur, rgba);
        }
    }

    /// # Safety
    /// `visite` vient d'`arteon_ouvrir` ; `rgba` montre largeur × hauteur × 4 octets.
    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn arteon_cartel(visite: *mut Visite, tableau: u32, largeur: u32, hauteur: u32, rgba: *const u8) {
        if let Some(visite) = unsafe { visite.as_mut() } {
            let rgba = unsafe { preter(rgba, largeur as usize * hauteur as usize * 4) };
            visite.cartel(tableau as usize, largeur, hauteur, rgba);
        }
    }

    /// # Safety
    /// `visite` vient d'`arteon_ouvrir` ; `octets` montre `taille` octets.
    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn arteon_sculpture(visite: *mut Visite, sculpture: u32, octets: *const u8, taille: usize) -> bool {
        let Some(visite) = (unsafe { visite.as_mut() }) else { return false };
        visite.sculpture(sculpture as usize, unsafe { preter(octets, taille) }).is_ok()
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
    fn a_bad_museum_says_why() {
        assert!(lire(b"{}").unwrap_err().starts_with("musee.json"));
        assert!(lire(unsafe { preter(std::ptr::null(), 12) }).is_err());
    }

    #[test]
    fn wild_gestures_are_ignored() {
        let g = Gestes { libre: true, pause: false, court: true, saut: 0, avance: f32::NAN, cote: 0.5, tourne: f32::INFINITY, penche: 0.1 };
        let m = Moves::from(g);
        assert_eq!((m.mode, m.forward, m.strafe, m.turn, m.tilt), (Mode::Free, 0.0, 0.5, 0.0, 0.1));
    }
}
