//! Un musée du dépôt dessiné hors écran, pour les tests et l'exemple `capture`.

use std::path::{Path, PathBuf};

use arteon_catalogue::{Accrochage, Lue, lire};
use arteon_core::plan::{Door, Room};
use arteon_render::{Decor, Modele, Regard, Rendu, limites};
use arteon_scene::{Frame, Scene, Statue, Tableau};

pub fn racine() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../..")
}

/// Une exposition du dépôt.
pub fn exposition(slug: &str) -> Lue {
    let lues = lire(&racine().join("expositions")).unwrap_or_else(|e| panic!("{e}"));
    lues.into_iter().find(|l| l.slug == slug).unwrap_or_else(|| panic!("{slug} : exposition inconnue"))
}

/// Le chemin de l'image d'un tableau.
pub fn image(lue: &Lue, i: usize) -> PathBuf {
    racine().join("public/tableaux").join(&lue.slug).join(&lue.file.oeuvres[i].image)
}

/// Les salles d'une exposition, et ce qui y est accroché. Les sculptures n'ont encore que leur socle.
pub fn accrocher(lue: &Lue) -> (Vec<Room>, Vec<Tableau>, Vec<Statue>, Decor) {
    let mut accrochage = Accrochage::new(&lue.file).unwrap();
    let mut decor = Decor::default();
    let mut tableaux = Vec::new();
    for (i, o) in lue.file.oeuvres.iter().enumerate() {
        let (w, h) = image::image_dimensions(image(lue, i)).unwrap();
        let height = o.largeur * h as f32 / w as f32;
        let c = accrochage.tableau(o, height).unwrap();
        tableaux.push(Tableau { room: c.room, side: c.side, position: c.position, center: c.center, width: o.largeur, height });
        decor.cadres.push(Frame::parse(o.cadre.as_deref().unwrap_or(&lue.file.exposition.cadre)).unwrap());
    }
    let statues = lue.file.sculptures.iter().map(|s| {
        let p = accrochage.sculpture(s, 0.5).unwrap();
        Statue { room: p.room, x: p.x, z: p.z, radius: p.radius, height: s.hauteur, plinth: p.plinth, rotation: s.rotation.to_radians() }
    });
    let statues = statues.collect();
    (accrochage.rooms().to_vec(), tableaux, statues, decor)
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

/// La scène d'une exposition et son rendu, sans les images des tableaux.
pub fn preparer<'a>(
    (device, queue): &(wgpu::Device, wgpu::Queue),
    (rooms, tableaux, statues, decor): &'a (Vec<Room>, Vec<Tableau>, Vec<Statue>, Decor),
) -> (Scene<'a, String, Vec<Door>>, Rendu) {
    let scene = Scene::new(rooms, tableaux.clone(), statues.clone());
    let rendu = Rendu::new(device, queue, FORMAT, Modele::new(&scene, decor));
    (scene, rendu)
}
