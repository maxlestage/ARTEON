//! Le musée sur la carte graphique : ses tampons, ses images, et une image à la fois.

use std::borrow::Cow;
use std::collections::BTreeMap;

use wgpu::util::DeviceExt;

use crate::modele::{Modele, Sommet, Volume};
use crate::regard::{Oeil, Regard};

/// Les lampes qui comptent, les plus proches du visiteur (le même nombre que dans `musee.wgsl`).
const LAMPES: usize = 16;
/// La portée d'une lampe, en mètres.
const PORTEE: f32 = 14.0;
/// L'exposition : ce que devient un lumen à l'écran.
const EXPOSITION: f32 = 0.00055;
/// La lumière d'ambiance, qui éclaire aussi les coins loin des lampes.
const AMBIANCE: f32 = 0.45;
/// Les bords sont lissés sur quatre points par pixel : toutes les cartes savent le faire.
const LISSAGE: u32 = 4;
/// Un casque a deux yeux.
const YEUX: usize = 2;
const PROFONDEUR: wgpu::TextureFormat = wgpu::TextureFormat::Depth32Float;
/// Une toile dont l'image n'est pas encore arrivée : du lin.
const LIN: [u8; 4] = [206, 196, 176, 255];

/// Ce que reçoit le shader à chaque image (`Vue` dans `musee.wgsl`).
#[repr(C)]
#[derive(Clone, Copy, bytemuck::Pod, bytemuck::Zeroable)]
struct Vue {
    matrice: [[f32; 4]; 4],
    oeil: [f32; 4],
    lumiere: [f32; 4],
    lampes: [[[f32; 4]; 2]; LAMPES],
}

/// Ce que l'appareil doit savoir faire : les limites de WebGL 2, que tous atteignent, et des images
/// aussi grandes que la carte le permet.
pub fn limites(carte: &wgpu::Adapter) -> wgpu::Limits {
    wgpu::Limits::downlevel_webgl2_defaults().using_resolution(carte.limits())
}

/// Un musée prêt à être dessiné, image après image.
pub struct Rendu {
    modele: Modele,
    sommets: wgpu::Buffer,
    indices: wgpu::Buffer,
    /// La vue de chaque œil.
    vues: [(wgpu::Buffer, wgpu::BindGroup); YEUX],
    forme_image: wgpu::BindGroupLayout,
    filtre: wgpu::Sampler,
    /// L'image de chaque toile ; `None` : le lin.
    images: Vec<Option<wgpu::BindGroup>>,
    /// Le texte de chaque cartel ; `None` : rien d'écrit.
    cartels: Vec<Option<wgpu::BindGroup>>,
    lin: wgpu::BindGroup,
    /// Les sculptures arrivées : leurs sommets, leurs indices et le nombre d'indices.
    sculptures: BTreeMap<usize, (wgpu::Buffer, wgpu::Buffer, u32)>,
    dessin: wgpu::RenderPipeline,
    dessin_toile: wgpu::RenderPipeline,
    format: wgpu::TextureFormat,
    cible: Option<Cible>,
}

/// Les textures de travail, à la taille de l'écran.
struct Cible {
    taille: (u32, u32),
    couleur: wgpu::TextureView,
    profondeur: wgpu::TextureView,
}

impl Rendu {
    /// Prépare le musée pour une surface de format `format`.
    pub fn new(device: &wgpu::Device, queue: &wgpu::Queue, format: wgpu::TextureFormat, modele: Modele) -> Rendu {
        let (sommets, indices) = triangles(device, &modele);
        let forme_vue = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("vue"),
            entries: &[wgpu::BindGroupLayoutEntry {
                binding: 0,
                visibility: wgpu::ShaderStages::VERTEX_FRAGMENT,
                ty: wgpu::BindingType::Buffer {
                    ty: wgpu::BufferBindingType::Uniform,
                    has_dynamic_offset: false,
                    min_binding_size: None,
                },
                count: None,
            }],
        });
        let forme_image = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("image"),
            entries: &[
                wgpu::BindGroupLayoutEntry {
                    binding: 0,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Texture {
                        sample_type: wgpu::TextureSampleType::Float { filterable: true },
                        view_dimension: wgpu::TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
                wgpu::BindGroupLayoutEntry {
                    binding: 1,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Sampler(wgpu::SamplerBindingType::Filtering),
                    count: None,
                },
            ],
        });
        // Une vue par œil ; l'écran n'en a qu'une.
        let vues = [(); YEUX].map(|()| {
            let vue = device.create_buffer(&wgpu::BufferDescriptor {
                label: Some("vue"),
                size: size_of::<Vue>() as u64,
                usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
                mapped_at_creation: false,
            });
            let groupe = device.create_bind_group(&wgpu::BindGroupDescriptor {
                label: Some("vue"),
                layout: &forme_vue,
                entries: &[wgpu::BindGroupEntry { binding: 0, resource: vue.as_entire_binding() }],
            });
            (vue, groupe)
        });
        let filtre = device.create_sampler(&wgpu::SamplerDescriptor {
            label: Some("image"),
            mag_filter: wgpu::FilterMode::Linear,
            min_filter: wgpu::FilterMode::Linear,
            mipmap_filter: wgpu::MipmapFilterMode::Linear,
            anisotropy_clamp: 8,
            ..Default::default()
        });
        let lin = image(device, queue, &forme_image, &filtre, 1, 1, &LIN);
        let shader = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("musee"),
            source: wgpu::ShaderSource::Wgsl(Cow::Borrowed(include_str!("musee.wgsl"))),
        });
        let disposition = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("musee"),
            bind_group_layouts: &[Some(&forme_vue), Some(&forme_image)],
            immediate_size: 0,
        });
        const CHAMPS: [wgpu::VertexAttribute; 5] =
            wgpu::vertex_attr_array![0 => Float32x3, 1 => Float32x3, 2 => Unorm8x4, 3 => Uint8x4, 4 => Float32x2];
        // `toile` montre une image ; `couleur`, tout le reste.
        let pipeline = |fragment| device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("musee"),
            layout: Some(&disposition),
            vertex: wgpu::VertexState {
                module: &shader,
                entry_point: Some("sommet"),
                compilation_options: Default::default(),
                buffers: &[Some(wgpu::VertexBufferLayout {
                    array_stride: size_of::<Sommet>() as u64,
                    step_mode: wgpu::VertexStepMode::Vertex,
                    attributes: &CHAMPS,
                })],
            },
            primitive: wgpu::PrimitiveState { cull_mode: Some(wgpu::Face::Back), ..Default::default() },
            depth_stencil: Some(wgpu::DepthStencilState {
                format: PROFONDEUR,
                depth_write_enabled: Some(true),
                depth_compare: Some(wgpu::CompareFunction::Less),
                stencil: Default::default(),
                bias: Default::default(),
            }),
            multisample: wgpu::MultisampleState { count: LISSAGE, ..Default::default() },
            fragment: Some(wgpu::FragmentState {
                module: &shader,
                entry_point: Some(fragment),
                compilation_options: Default::default(),
                targets: &[Some(format.into())],
            }),
            multiview_mask: None,
            cache: None,
        });
        let images = modele.toiles.iter().map(|_| None).collect();
        let cartels = modele.cartels.iter().map(|_| None).collect();
        Rendu { modele, sommets, indices, vues, forme_image, filtre, images, cartels, lin, sculptures: BTreeMap::new(), dessin: pipeline("couleur"), dessin_toile: pipeline("toile"), format, cible: None }
    }

    /// Le même musée, agrandi : `modele` a les mêmes tableaux, puis d'autres à la suite. Les images, les
    /// cartels et les sculptures déjà arrivés restent en place.
    pub fn agrandir(&mut self, device: &wgpu::Device, modele: Modele) {
        (self.sommets, self.indices) = triangles(device, &modele);
        self.images.resize_with(modele.toiles.len(), || None);
        self.cartels.resize_with(modele.cartels.len(), || None);
        self.modele = modele;
    }

    /// L'image d'un tableau, quand elle est arrivée : `rgba`, quatre octets par point, ligne par ligne
    /// depuis le haut. Un tableau inconnu ou une image de la mauvaise taille ne changent rien.
    pub fn image(&mut self, device: &wgpu::Device, queue: &wgpu::Queue, tableau: usize, largeur: u32, hauteur: u32, rgba: &[u8]) {
        if let Some(place) = self.images.get_mut(tableau)
            && juste(device, largeur, hauteur, rgba)
        {
            *place = Some(image(device, queue, &self.forme_image, &self.filtre, largeur, hauteur, rgba));
        }
    }

    /// Le cartel d'un tableau : son texte, dessiné par l'appelant dans une image opaque aux proportions
    /// de [`CARTEL_LARGEUR`](crate::CARTEL_LARGEUR) × [`CARTEL_HAUTEUR`](crate::CARTEL_HAUTEUR). Le
    /// navigateur et iOS savent écrire toutes les langues ; le moteur n'a besoin d'aucune police.
    pub fn cartel(&mut self, device: &wgpu::Device, queue: &wgpu::Queue, tableau: usize, largeur: u32, hauteur: u32, rgba: &[u8]) {
        if let Some(place) = self.cartels.get_mut(tableau)
            && juste(device, largeur, hauteur, rgba)
        {
            *place = Some(image(device, queue, &self.forme_image, &self.filtre, largeur, hauteur, rgba));
        }
    }

    /// Le volume d'une sculpture, quand il est arrivé ; d'ici là, son socle est vide.
    pub fn sculpture(&mut self, device: &wgpu::Device, i: usize, volume: &Volume) {
        let Some((sommets, indices)) = self.modele.sculpture(i, volume).filter(|(_, indices)| !indices.is_empty()) else { return };
        let tampon = |contents: &[u8], usage| {
            device.create_buffer_init(&wgpu::util::BufferInitDescriptor { label: Some("sculpture"), contents, usage })
        };
        let place = (
            tampon(bytemuck::cast_slice(&sommets), wgpu::BufferUsages::VERTEX),
            tampon(bytemuck::cast_slice(&indices), wgpu::BufferUsages::INDEX),
            indices.len() as u32,
        );
        self.sculptures.insert(i, place);
    }

    /// Dessine ce que voit le visiteur dans `ecran`, large de `taille` pixels.
    pub fn dessiner(&mut self, device: &wgpu::Device, queue: &wgpu::Queue, ecran: &wgpu::TextureView, taille: (u32, u32), regard: Regard) {
        let taille = (taille.0.max(1), taille.1.max(1));
        let matrice = regard.matrice(taille.0 as f32 / taille.1 as f32);
        self.dessiner_yeux(device, queue, ecran, taille, &[Oeil { place: regard.oeil, matrice, fenetre: [0, 0, taille.0, taille.1] }]);
    }

    /// Dessine ce que voit chaque œil (deux au plus) dans sa part d'`ecran`, large de `taille` pixels.
    pub fn dessiner_yeux(&mut self, device: &wgpu::Device, queue: &wgpu::Queue, ecran: &wgpu::TextureView, taille: (u32, u32), yeux: &[Oeil]) {
        let taille = (taille.0.max(1), taille.1.max(1));
        for (oeil, (tampon, _)) in yeux.iter().zip(&self.vues) {
            let mut lampes = [[[0.0; 4]; 2]; LAMPES];
            let proches = self.modele.lampes_proches(oeil.place, LAMPES);
            for (place, l) in lampes.iter_mut().zip(&proches) {
                let [x, y, z] = l.position;
                *place = [[x, y, z, PORTEE], [l.puissance * EXPOSITION, 0.0, 0.0, 0.0]];
            }
            let [x, y, z] = oeil.place;
            let vue = Vue {
                matrice: oeil.matrice,
                oeil: [x, y, z, if self.format.has_srgb_suffix() { 0.0 } else { 1.0 }],
                lumiere: [AMBIANCE, proches.len() as f32, 0.0, 0.0],
                lampes,
            };
            queue.write_buffer(tampon, 0, bytemuck::bytes_of(&vue));
        }
        if self.cible.as_ref().is_none_or(|c| c.taille != taille) {
            self.cible = Some(Cible::new(device, self.format, taille));
        }
        let Some(cible) = &self.cible else { return };
        let mut ordres = device.create_command_encoder(&wgpu::CommandEncoderDescriptor { label: Some("musee") });
        {
            let mut passe = ordres.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some("musee"),
                color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                    view: &cible.couleur,
                    depth_slice: None,
                    resolve_target: Some(ecran),
                    ops: wgpu::Operations { load: wgpu::LoadOp::Clear(wgpu::Color::WHITE), store: wgpu::StoreOp::Discard },
                })],
                depth_stencil_attachment: Some(wgpu::RenderPassDepthStencilAttachment {
                    view: &cible.profondeur,
                    depth_ops: Some(wgpu::Operations { load: wgpu::LoadOp::Clear(1.0), store: wgpu::StoreOp::Discard }),
                    stencil_ops: None,
                }),
                ..Default::default()
            });
            for (oeil, (_, groupe)) in yeux.iter().zip(&self.vues) {
                // Sa part de l'écran, sans jamais en sortir.
                let [x, y, w, h] = oeil.fenetre;
                let (x, y) = (x.min(taille.0 - 1), y.min(taille.1 - 1));
                let (w, h) = (w.clamp(1, taille.0 - x), h.clamp(1, taille.1 - y));
                passe.set_viewport(x as f32, y as f32, w as f32, h as f32, 0.0, 1.0);
                passe.set_scissor_rect(x, y, w, h);
                passe.set_pipeline(&self.dessin_toile);
                passe.set_bind_group(0, groupe, &[]);
                passe.set_vertex_buffer(0, self.sommets.slice(..));
                passe.set_index_buffer(self.indices.slice(..), wgpu::IndexFormat::Uint32);
                // De ce qui est devant à ce qui est derrière : un point caché n'est pas éclairé pour rien.
                for (toile, image) in self.modele.toiles.iter().zip(&self.images) {
                    passe.set_bind_group(1, image.as_ref().unwrap_or(&self.lin), &[]);
                    passe.draw_indexed(toile.clone(), 0, 0..1);
                }
                for (cartel, texte) in self.modele.cartels.iter().zip(&self.cartels) {
                    if let Some(texte) = texte {
                        passe.set_bind_group(1, texte, &[]);
                        passe.draw_indexed(cartel.clone(), 0, 0..1);
                    }
                }
                passe.set_pipeline(&self.dessin);
                passe.set_bind_group(1, &self.lin, &[]);
                passe.draw_indexed(self.modele.objets.clone(), 0, 0..1);
                for (sommets, indices, combien) in self.sculptures.values() {
                    passe.set_vertex_buffer(0, sommets.slice(..));
                    passe.set_index_buffer(indices.slice(..), wgpu::IndexFormat::Uint32);
                    passe.draw_indexed(0..*combien, 0, 0..1);
                }
                passe.set_vertex_buffer(0, self.sommets.slice(..));
                passe.set_index_buffer(self.indices.slice(..), wgpu::IndexFormat::Uint32);
                for salle in self.modele.salles_proches(oeil.place) {
                    passe.draw_indexed(salle, 0, 0..1);
                }
            }
            // En WebGL, wgpu recopie l'image sur la toile avec le dernier cadrage : tout l'écran.
            passe.set_viewport(0.0, 0.0, taille.0 as f32, taille.1 as f32, 0.0, 1.0);
            passe.set_scissor_rect(0, 0, taille.0, taille.1);
        }
        queue.submit([ordres.finish()]);
    }
}

impl Cible {
    fn new(device: &wgpu::Device, format: wgpu::TextureFormat, taille: (u32, u32)) -> Cible {
        let texture = |label, format| {
            let texture = device.create_texture(&wgpu::TextureDescriptor {
                label: Some(label),
                size: wgpu::Extent3d { width: taille.0, height: taille.1, depth_or_array_layers: 1 },
                mip_level_count: 1,
                sample_count: LISSAGE,
                dimension: wgpu::TextureDimension::D2,
                format,
                usage: wgpu::TextureUsages::RENDER_ATTACHMENT,
                view_formats: &[],
                texture_binding_view_dimension: None,
            });
            texture.create_view(&Default::default())
        };
        Cible { taille, couleur: texture("couleur", format), profondeur: texture("profondeur", PROFONDEUR) }
    }
}

/// Les sommets et les indices d'un musée, sur la carte.
fn triangles(device: &wgpu::Device, modele: &Modele) -> (wgpu::Buffer, wgpu::Buffer) {
    let tampon = |label, contents: &[u8], usage| {
        device.create_buffer_init(&wgpu::util::BufferInitDescriptor { label: Some(label), contents, usage })
    };
    (
        tampon("sommets", bytemuck::cast_slice(&modele.sommets), wgpu::BufferUsages::VERTEX),
        tampon("indices", bytemuck::cast_slice(&modele.indices), wgpu::BufferUsages::INDEX),
    )
}

/// Une image que la carte sait recevoir, avec le bon nombre d'octets.
fn juste(device: &wgpu::Device, largeur: u32, hauteur: u32, rgba: &[u8]) -> bool {
    let max = device.limits().max_texture_dimension_2d;
    (1..=max).contains(&largeur) && (1..=max).contains(&hauteur) && rgba.len() == largeur as usize * hauteur as usize * 4
}

/// Une image sur la carte, avec ses réductions (nettes de loin comme de près).
fn image(
    device: &wgpu::Device,
    queue: &wgpu::Queue,
    forme: &wgpu::BindGroupLayout,
    filtre: &wgpu::Sampler,
    largeur: u32,
    hauteur: u32,
    rgba: &[u8],
) -> wgpu::BindGroup {
    let niveaux = largeur.max(hauteur).ilog2() + 1;
    let texture = device.create_texture(&wgpu::TextureDescriptor {
        label: Some("image"),
        size: wgpu::Extent3d { width: largeur, height: hauteur, depth_or_array_layers: 1 },
        mip_level_count: niveaux,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format: wgpu::TextureFormat::Rgba8UnormSrgb,
        usage: wgpu::TextureUsages::TEXTURE_BINDING | wgpu::TextureUsages::COPY_DST,
        view_formats: &[],
        texture_binding_view_dimension: None,
    });
    let (mut w, mut h, mut points) = (largeur, hauteur, Cow::Borrowed(rgba));
    for niveau in 0..niveaux {
        queue.write_texture(
            wgpu::TexelCopyTextureInfo { texture: &texture, mip_level: niveau, origin: wgpu::Origin3d::ZERO, aspect: wgpu::TextureAspect::All },
            &points,
            wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(w * 4), rows_per_image: Some(h) },
            wgpu::Extent3d { width: w, height: h, depth_or_array_layers: 1 },
        );
        if niveau + 1 < niveaux {
            points = Cow::Owned(moitie(&points, w, h));
            (w, h) = ((w / 2).max(1), (h / 2).max(1));
        }
    }
    device.create_bind_group(&wgpu::BindGroupDescriptor {
        label: Some("image"),
        layout: forme,
        entries: &[
            wgpu::BindGroupEntry { binding: 0, resource: wgpu::BindingResource::TextureView(&texture.create_view(&Default::default())) },
            wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::Sampler(filtre) },
        ],
    })
}

/// Une image deux fois plus petite : la moyenne de chaque carré de quatre points.
fn moitie(rgba: &[u8], w: u32, h: u32) -> Vec<u8> {
    let (w, h) = (w as usize, h as usize);
    let (nw, nh) = ((w / 2).max(1), (h / 2).max(1));
    let mut petite = Vec::with_capacity(nw * nh * 4);
    for y in 0..nh {
        let (y0, y1) = ((y * 2).min(h - 1), (y * 2 + 1).min(h - 1));
        for x in 0..nw {
            let (x0, x1) = ((x * 2).min(w - 1), (x * 2 + 1).min(w - 1));
            for c in 0..4 {
                let somme: u32 = [(x0, y0), (x1, y0), (x0, y1), (x1, y1)].iter().map(|(x, y)| u32::from(rgba[(y * w + x) * 4 + c])).sum();
                petite.push(((somme + 2) / 4) as u8);
            }
        }
    }
    petite
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_image_is_halved_down_to_one_point() {
        let gris = |v: u8| [v, v, v, 255];
        let quatre = [gris(0), gris(100), gris(200), gris(100)].concat();
        assert_eq!(moitie(&quatre, 2, 2), gris(100));
        let (mut w, mut h, mut points) = (7u32, 3u32, vec![40u8; 7 * 3 * 4]);
        for _ in 1..=w.max(h).ilog2() {
            points = moitie(&points, w, h);
            (w, h) = ((w / 2).max(1), (h / 2).max(1));
            assert_eq!(points, vec![40u8; (w * h * 4) as usize]);
        }
        assert_eq!((w, h), (1, 1));
    }
}
