//! Le musée d'une exposition, prêt à voyager (`musee.json`) : ce que le navigateur et iOS lisent pour
//! la visiter, sans les fichiers `.toml`.

use std::path::Path;

use arteon_scene::{Accrochee, Frame, Musee, Posee, Statue, Tableau, VERSION_MUSEE};

use crate::{Accrochage, Lue, Mesures, Oeuvre, matiere, verifier, work_slug};

/// La hauteur d'un tableau, en mètres, d'après son image (dans le dossier `tableaux` du site).
pub fn hauteur(tableaux: &Path, slug: &str, o: &Oeuvre) -> Result<f32, String> {
    let (w, h) = image::image_dimensions(tableaux.join(slug).join(&o.image)).map_err(|e| format!("« {} » : {e}", o.titre))?;
    Ok(o.largeur * h as f32 / w.max(1) as f32)
}

/// Le musée de `lue`, en français.
pub fn musee(lue: &Lue, mesures: &Mesures) -> Result<Musee, String> {
    let file = &lue.file;
    verifier(file)?;
    let mut accrochage = Accrochage::new(file)?;
    let mut oeuvres = Vec::new();
    for o in &file.oeuvres {
        let height = (mesures.hauteur)(&lue.slug, o)?;
        let c = accrochage.tableau(o, height)?;
        let cadre = o.cadre.as_deref().unwrap_or(&file.exposition.cadre);
        let artiste = o.artiste.as_deref().map(str::trim).filter(|a| !a.is_empty());
        oeuvres.push(Accrochee {
            slug: work_slug(&o.image),
            titre: o.titre.clone(),
            artiste: artiste.unwrap_or(&file.exposition.artiste).to_owned(),
            annee: o.annee.clone(),
            image: format!("tableaux/{}/{}", lue.slug, o.image),
            tableau: Tableau { room: c.room, side: c.side, position: c.position, center: c.center, width: o.largeur, height },
            cadre: Frame::parse(cadre).ok_or_else(|| format!("« {} » : cadre inconnu ({cadre})", o.titre))?,
        });
    }
    let mut sculptures = Vec::new();
    for s in &file.sculptures {
        let p = accrochage.sculpture(s, (mesures.emprise)(&lue.slug, s)?)?;
        let rotation = s.rotation.to_radians();
        let m = matiere(s)?;
        let slug = work_slug(&s.modele);
        sculptures.push(Posee {
            titre: s.titre.trim().to_owned(),
            artiste: s.artiste.trim().to_owned(),
            annee: s.annee.trim().to_owned(),
            maillage: format!("sculptures/{slug}.bin"),
            slug,
            statue: Statue { room: p.room, x: p.x, z: p.z, radius: p.radius, height: s.hauteur, plinth: p.plinth, rotation },
            couleur: m.color,
            rugosite: m.roughness,
            metal: m.metallic,
        });
    }
    let titre = file.exposition.titre.clone();
    Ok(Musee { version: VERSION_MUSEE, slug: lue.slug.clone(), titre, salles: accrochage.rooms().to_vec(), oeuvres, sculptures })
}
