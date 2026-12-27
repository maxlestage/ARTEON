//! La visite dynamique : une aile de salles ajoutée au musée d'une exposition au moment
//! de la visite, où sont accrochées des œuvres qui ne sont pas dans le fichier de
//! l'exposition (les œuvres liées des collections du monde, choisies par le visiteur).
//!
//! Le musée de l'exposition est construit à la compilation (`build.rs`) ; l'aile, elle,
//! est calculée dans le navigateur : on cherche un mur extérieur libre, on y perce une
//! porte, et l'on aligne derrière autant de galeries de douze œuvres qu'il en faut. Le
//! résultat est une [`Exhibition`] comme les autres : le plan, la visite guidée, la
//! visite libre et l'interface la parcourent sans rien savoir de son origine.

use arteon_scene::Wing;
pub use arteon_scene::{PER_ROOM, wing_size as size};

use crate::artworks::{Artwork, Credit, Exhibition, Frame, Hook, Mosaic, Notice, Room};
use crate::data::ExhibitionData;

/// Une œuvre à accrocher dans l'aile : son cartel, et sa mosaïque déjà calculée.
#[derive(Clone, Debug)]
pub struct Extra {
    /// Son identifiant dans les collections du monde (`chicago-27992`).
    pub id: String,
    pub title: String,
    pub artist: String,
    pub year: String,
    /// L'adresse de son image (absolue).
    pub image: String,
    /// Largeur / hauteur de l'image.
    pub ratio: f32,
    pub cols: u16,
    pub rows: u16,
    pub palette: Vec<[u8; 3]>,
    /// Une couleur de la palette par case, ligne par ligne depuis le haut.
    pub cells: Vec<u8>,
}

/// La grille de la mosaïque d'une œuvre de l'aile : une case d'un centimètre environ,
/// 160 colonnes au plus (les vignettes n'en montrent pas davantage).
pub fn grid(ratio: f32) -> (u16, u16) {
    let (w, h) = size(ratio);
    let cols = ((w / 0.01).round() as u16).clamp(16, 160);
    let rows = ((h / w * f32::from(cols)).round() as u16).clamp(8, 200);
    (cols, rows)
}

/// La mosaïque d'une image déjà réduite à sa grille (`rgba`, quatre octets par case) : une
/// palette de 48 couleurs au plus (k-moyennes sur un échantillon des cases) et la couleur
/// de chaque case.
pub fn mosaic(rgba: &[u8]) -> (Vec<[u8; 3]>, Vec<u8>) {
    let pixels: Vec<[f32; 3]> = rgba
        .chunks_exact(4)
        .map(|p| [f32::from(p[0]), f32::from(p[1]), f32::from(p[2])])
        .collect();
    if pixels.is_empty() {
        return (vec![[128, 128, 128]], Vec::new());
    }
    let distance = |a: &[f32; 3], b: &[f32; 3]| {
        let d = [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
        2.0 * d[0] * d[0] + 4.0 * d[1] * d[1] + 3.0 * d[2] * d[2]
    };
    let nearest = |centers: &[[f32; 3]], p: &[f32; 3]| {
        let mut best = (0, f32::MAX);
        for (i, c) in centers.iter().enumerate() {
            let d = distance(c, p);
            if d < best.1 {
                best = (i, d);
            }
        }
        best.0
    };
    // Un échantillon régulier : assez pour trouver les couleurs, vite.
    let step = (pixels.len() / 4000).max(1);
    let sample: Vec<[f32; 3]> = pixels.iter().step_by(step).copied().collect();
    let mut centers = vec![sample[0]];
    let mut far: Vec<f32> = sample.iter().map(|p| distance(p, &sample[0])).collect();
    while centers.len() < 48.min(sample.len()) {
        let (i, d) = far
            .iter()
            .enumerate()
            .fold((0, -1.0), |b, (i, &d)| if d > b.1 { (i, d) } else { b });
        if d <= 0.0 {
            break;
        }
        let c = sample[i];
        centers.push(c);
        for (d, p) in far.iter_mut().zip(&sample) {
            *d = d.min(distance(p, &c));
        }
    }
    for _ in 0..6 {
        let mut sums = vec![[0.0f32; 4]; centers.len()];
        for p in &sample {
            let s = &mut sums[nearest(&centers, p)];
            s[0] += p[0];
            s[1] += p[1];
            s[2] += p[2];
            s[3] += 1.0;
        }
        for (c, s) in centers.iter_mut().zip(&sums) {
            if s[3] > 0.0 {
                *c = [s[0] / s[3], s[1] / s[3], s[2] / s[3]];
            }
        }
    }
    let cells = pixels.iter().map(|p| nearest(&centers, p) as u8).collect();
    // Comme à la compilation : les toiles sombres sont éclaircies sous la lumière du musée.
    let mean = pixels
        .iter()
        .map(|p| (0.3 * p[0] + 0.55 * p[1] + 0.15 * p[2]) / 255.0)
        .sum::<f32>()
        / pixels.len() as f32;
    let gamma = if mean < 0.3 {
        0.7
    } else if mean < 0.45 {
        0.85
    } else {
        1.0
    };
    let palette = centers
        .iter()
        .map(|c| c.map(|v| (255.0 * (v / 255.0).clamp(0.0, 1.0).powf(gamma)).round() as u8))
        .collect();
    (palette, cells)
}

fn leak<T>(value: Vec<T>) -> &'static [T] {
    Box::leak(value.into_boxed_slice())
}

fn leak_str(text: String) -> &'static str {
    Box::leak(text.into_boxed_str())
}

/// Le nom d'une galerie de l'aile, dans la langue de la page.
fn room_name(n: usize) -> String {
    crate::tf!(
        "Aile des collections · galerie {}",
        "Collections wing · gallery {}",
        "Ala de las colecciones · galería {}",
        n
    )
}

/// Le musée de `ex` agrandi d'une aile où sont accrochées les œuvres `extras`, et ses
/// données (les mosaïques des œuvres ajoutées à la suite). `None` si le musée n'a pas de
/// mur libre pour l'aile, ou s'il n'y a rien à accrocher : la visite reste celle du fichier.
pub fn extend(
    ex: &'static Exhibition,
    data: &ExhibitionData,
    extras: Vec<Extra>,
) -> Option<(&'static Exhibition, ExhibitionData)> {
    let scene = crate::museum::scene(ex);
    let wing = Wing::new(ex.rooms, &scene.tableaux, &scene.statues, extras.len())?;
    let mut rooms: Vec<Room> = ex.rooms.to_vec();
    // La porte de l'aile, dans la salle du musée.
    let mut doors = rooms[wing.room].doors.to_vec();
    doors.push(wing.door);
    rooms[wing.room].doors = leak(doors);
    let theme = leak_str(
        crate::langue::t(
            "Les œuvres liées des collections du monde, de la plus ancienne à la plus récente.",
            "Related works from the world collections, from oldest to most recent.",
            "Las obras relacionadas de las colecciones del mundo, de la más antigua a la más reciente.",
        )
        .to_owned(),
    );
    for (k, g) in wing.galleries.iter().enumerate() {
        rooms.push(Room {
            name: leak_str(room_name(k + 1)),
            theme,
            walls: g.walls,
            x: g.x,
            z: g.z,
            width: g.width,
            depth: g.depth,
            height: g.height,
            corridor: g.corridor,
            number: g.number,
            doors: leak(g.doors.clone()),
        });
    }
    let frame = ex.artworks.first().map_or(Frame::Wood, |a| a.frame);
    let mut bytes = data.bytes().to_vec();
    let mut artworks: Vec<Artwork> = ex.artworks.to_vec();
    for (n, extra) in extras.into_iter().enumerate() {
        let (t, place) = wing.hang(n, extra.ratio);
        let offset = bytes.len() as u32;
        let expected = usize::from(extra.cols) * usize::from(extra.rows);
        let mut cells = extra.cells;
        cells.resize(expected, 0);
        bytes.extend_from_slice(&cells);
        artworks.push(Artwork {
            title: leak_str(extra.title),
            slug: leak_str(extra.id),
            artist: Some(leak_str(extra.artist)),
            year: leak_str(extra.year),
            image: leak_str(extra.image),
            technique: "",
            collection: crate::langue::t("Collections du monde", "World collections", "Colecciones del mundo"),
            note: "",
            notice: Notice {
                description: "",
                evocation: "",
                story: "",
                manner: "",
                details: &[],
                themes: &[],
                anecdote: "",
            },
            frame,
            credit: Credit { author: "", licence: "", source: "" },
            width: t.width,
            height: t.height,
            hook: Hook { room: t.room, side: t.side, position: t.position, center: t.center, place },
            mosaic: Mosaic {
                cols: extra.cols,
                rows: extra.rows,
                palette: leak(extra.palette),
                offset,
            },
        });
    }
    let extended: &'static Exhibition = Box::leak(Box::new(Exhibition {
        rooms: leak(rooms),
        artworks: leak(artworks),
        data_size: bytes.len() as u32,
        ..*ex
    }));
    Some((extended, ExhibitionData::extended(bytes)))
}

#[cfg(all(test, not(target_arch = "wasm32")))]
mod tests {
    use super::*;
    use crate::museum;

    fn extras(n: usize) -> Vec<Extra> {
        (0..n)
            .map(|i| {
                let ratio = [1.4, 0.7, 1.0][i % 3];
                let (cols, rows) = grid(ratio);
                let rgba: Vec<u8> = (0..usize::from(cols) * usize::from(rows))
                    .flat_map(|p| [(p % 251) as u8, (p % 83) as u8 * 3, (i * 40) as u8, 255])
                    .collect();
                let (palette, cells) = mosaic(&rgba);
                Extra {
                    id: format!("essai-{i}"),
                    title: format!("Œuvre {i}"),
                    artist: "Anonyme".into(),
                    year: "1900".into(),
                    image: format!("https://exemple.org/{i}.jpg"),
                    ratio,
                    cols,
                    rows,
                    palette,
                    cells,
                }
            })
            .collect()
    }

    /// Deux salles se recouvrent-elles, plus que leur limite commune ?
    fn overlap(a: &Room, b: &Room) -> bool {
        (a.x - b.x).abs() < (a.width + b.width) / 2.0 - 0.05 && (a.z - b.z).abs() < (a.depth + b.depth) / 2.0 - 0.05
    }

    /// La mosaïque d'une image : une palette, et une couleur valide par case.
    #[test]
    fn a_mosaic_has_one_valid_colour_per_cell() {
        let (cols, rows) = grid(1.4);
        let rgba: Vec<u8> = (0..usize::from(cols) * usize::from(rows))
            .flat_map(|p| [(p % 256) as u8, (p / 7 % 256) as u8, 90, 255])
            .collect();
        let (palette, cells) = mosaic(&rgba);
        assert!(!palette.is_empty() && palette.len() <= 48);
        assert_eq!(cells.len(), usize::from(cols) * usize::from(rows));
        assert!(cells.iter().all(|&c| usize::from(c) < palette.len()));
    }

    /// Chaque musée accepte une aile : ses galeries ne recouvrent rien, on y entre par une
    /// porte, la visite guidée s'arrête devant chaque œuvre ajoutée, et rien ne change
    /// pour les œuvres du fichier.
    #[test]
    fn every_museum_takes_a_wing() {
        let without = std::sync::Mutex::new(Vec::new());
        crate::artworks::on_every_exhibition(|ex| {
            let data = ExhibitionData::load(ex).expect("données");
            let Some((big, more)) = extend(ex, &data, extras(30)) else {
                // Une exposition éphémère change chaque semaine : sans mur libre, sa visite
                // reste celle du fichier, ce n'est pas une erreur.
                if !ex.ephemeral {
                    without.lock().unwrap().push(ex.slug);
                }
                return;
            };
            assert_eq!(big.artworks.len(), ex.artworks.len() + 30, "{}", ex.slug);
            assert_eq!(big.rooms.len(), ex.rooms.len() + 3, "{}", ex.slug);
            // Les salles de l'aile ne recouvrent aucune autre salle.
            for (i, a) in big.rooms.iter().enumerate().skip(ex.rooms.len()) {
                for (k, b) in big.rooms.iter().enumerate() {
                    assert!(i == k || !overlap(a, b), "{} : salles {i} et {k}", ex.slug);
                }
            }
            // Toutes les galeries de l'aile sont reliées au musée.
            let hall = museum::entrance(big).map_or(0, |e| e.0);
            for r in ex.rooms.len()..big.rooms.len() {
                assert!(museum::route(big, hall, r).is_some(), "{} : salle {r} inaccessible", ex.slug);
            }
            assert_eq!(museum::entrance(big).map(|e| e.0), museum::entrance(ex).map(|e| e.0), "{}", ex.slug);
            // Les mosaïques ajoutées se lisent, celles du fichier sont intactes.
            for (a, b) in ex.artworks.iter().zip(big.artworks) {
                assert_eq!(data.cells(&a.mosaic), more.cells(&b.mosaic));
            }
            for a in &big.artworks[ex.artworks.len()..] {
                assert_eq!(more.cells(&a.mosaic).len(), a.mosaic.len());
                assert!(a.hook.center + a.height / 2.0 < arteon_scene::WING_HEIGHT - 0.25);
            }
            // La visite guidée passe devant chaque œuvre de l'aile.
            let stops = crate::tour::stops(big);
            for i in ex.artworks.len()..big.artworks.len() {
                assert!(
                    stops.iter().any(|s| s.focus == Some(crate::tour::Focus::Art(i))),
                    "{} : la visite oublie l'œuvre {i}",
                    ex.slug
                );
            }
            assert!(crate::tour::stops(ex).len() < stops.len());
        });
        let without = without.into_inner().unwrap();
        assert!(without.is_empty(), "sans aile possible : {without:?}");
    }
}
