//! Un musée du dépôt dessiné hors écran, pour les tests et l'exemple `capture`.

use std::path::{Path, PathBuf};

use arteon_catalogue::{Lue, Mesh, Mesures, SculptureToml, lire};
use arteon_core::plan::Door;
use arteon_render::{Decor, Matiere, Modele, Regard, Rendu, Volume, limites};
use arteon_scene::{Musee, Posee, Scene, Shape};

pub fn racine() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../..")
}

/// Une exposition du dépôt.
pub fn exposition(slug: &str) -> Lue {
    let lues = lire(&racine().join("expositions")).unwrap_or_else(|e| panic!("{e}"));
    lues.into_iter().find(|l| l.slug == slug).unwrap_or_else(|| panic!("{slug} : exposition inconnue"))
}

/// Le modèle d'une sculpture du dépôt.
pub fn modele(s: &SculptureToml) -> Mesh {
    arteon_catalogue::modele(&racine().join("modeles").join(&s.modele), s.haut.trim()).unwrap()
}

/// Le musée d'une exposition, et les maillages de ses sculptures.
pub fn musee(lue: &Lue) -> (Musee, Vec<Vec<u8>>) {
    let modeles: Vec<Mesh> = lue.file.sculptures.iter().map(modele).collect();
    let emprise = |_: &str, s: &SculptureToml| {
        let i = lue.file.sculptures.iter().position(|x| std::ptr::eq(x, s)).unwrap();
        Ok(modeles[i].emprise())
    };
    let tableaux = racine().join("public/tableaux");
    let mesures = Mesures { hauteur: &|slug, o| arteon_catalogue::hauteur(&tableaux, slug, o), emprise: &emprise };
    (arteon_catalogue::musee(lue, &mesures).unwrap(), modeles.iter().map(|m| m.encode().0).collect())
}

/// Le volume d'une sculpture.
pub fn volume(s: &Posee, maillage: &[u8]) -> Volume {
    let matiere = Matiere { couleur: s.couleur, rugosite: s.rugosite, metal: s.metal };
    Volume { matiere, forme: Shape::maillage(maillage, s.statue.height).unwrap() }
}

/// Les cadres du musée.
pub fn decor(musee: &Musee) -> Decor {
    Decor { cadres: musee.oeuvres.iter().map(|o| o.cadre).collect() }
}

/// Une carte graphique, même simulée ; `None` s'il n'y en a aucune (`ARTEON_CARTE=obligatoire` en fait
/// une erreur).
pub fn carte() -> Option<(wgpu::Device, wgpu::Queue)> {
    let instance = wgpu::Instance::new(wgpu::InstanceDescriptor::new_without_display_handle());
    let carte = pollster::block_on(instance.request_adapter(&wgpu::RequestAdapterOptions::default()));
    if let Err(e) = &carte {
        assert!(std::env::var_os("ARTEON_CARTE").is_none(), "aucune carte graphique : {e}");
    }
    let carte = carte.ok()?;
    let demande = wgpu::DeviceDescriptor { required_limits: limites(&carte), ..Default::default() };
    Some(pollster::block_on(carte.request_device(&demande)).expect("un appareil"))
}

/// Ce que voit le visiteur, en RGBA.
pub fn dessiner((device, queue): &(wgpu::Device, wgpu::Queue), rendu: &mut Rendu, (w, h): (u32, u32), regard: Regard) -> Vec<u8> {
    let taille = wgpu::Extent3d { width: w, height: h, depth_or_array_layers: 1 };
    let ecran = device.create_texture(&wgpu::TextureDescriptor {
        label: None,
        size: taille,
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format: FORMAT,
        usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::COPY_SRC,
        view_formats: &[],
        texture_binding_view_dimension: None,
    });
    rendu.dessiner(device, queue, &ecran.create_view(&Default::default()), (w, h), regard);
    // Chaque ligne d'une copie est un multiple de 256 octets.
    let ligne = (w * 4).next_multiple_of(256);
    let copie = device.create_buffer(&wgpu::BufferDescriptor {
        label: None,
        size: u64::from(ligne * h),
        usage: wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::MAP_READ,
        mapped_at_creation: false,
    });
    let mut ordres = device.create_command_encoder(&Default::default());
    ordres.copy_texture_to_buffer(
        ecran.as_image_copy(),
        wgpu::TexelCopyBufferInfo {
            buffer: &copie,
            layout: wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(ligne), rows_per_image: Some(h) },
        },
        taille,
    );
    queue.submit([ordres.finish()]);
    copie.map_async(wgpu::MapMode::Read, .., |r| r.expect("lecture de l'image"));
    device.poll(wgpu::PollType::wait_indefinitely()).expect("la carte répond");
    let octets = copie.get_mapped_range(..).expect("l'image");
    octets.chunks_exact(ligne as usize).flat_map(|l| l[..(w * 4) as usize].to_vec()).collect()
}

pub const FORMAT: wgpu::TextureFormat = wgpu::TextureFormat::Rgba8UnormSrgb;

/// La scène d'un musée et son rendu, sans les images des tableaux.
pub fn preparer<'a>((device, queue): &(wgpu::Device, wgpu::Queue), musee: &'a Musee) -> (Scene<'a, String, Vec<Door>>, Rendu) {
    let scene = musee.scene();
    let rendu = Rendu::new(device, queue, FORMAT, Modele::new(&scene, &decor(musee)));
    (scene, rendu)
}
