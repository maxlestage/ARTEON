//! Du fichier d'une exposition au plan de son musée.

use arteon_core::plan::{DOOR_WIDTH, Door, Room, Side, mirror_doors, overlap};

use crate::fichier::{File, PorteToml, Salle};

/// Les murs d'une salle et d'un couloir, quand le fichier n'en dit rien.
const MURS: [u8; 3] = [238, 235, 228];
const MURS_COULOIR: [u8; 3] = [30, 44, 84];

/// Une couleur `#rrggbb` ; `contexte` dit de quoi elle est la couleur, pour le message d'erreur.
pub fn couleur(texte: &str, contexte: &str) -> Result<[u8; 3], String> {
    let h = texte.trim().trim_start_matches('#');
    if h.len() != 6 || !h.bytes().all(|c| c.is_ascii_hexdigit()) {
        return Err(format!("{contexte} : la couleur « {texte} » doit s'écrire #rrggbb, par exemple #e7e1d3"));
    }
    let octet = |i: usize| u8::from_str_radix(&h[i..i + 2], 16).unwrap_or(0);
    Ok([octet(0), octet(2), octet(4)])
}

/// Le plan du musée : les salles du fichier, placées par leurs `x` et `z` ; ou, si aucune
/// n'est placée, une enfilade de salles de 10 × 10 m reliées par des couloirs de 6 m.
/// Renvoie aussi l'index, dans le plan, de chaque salle du fichier (l'enfilade ajoute des couloirs).
pub fn plan(file: &File) -> Result<(Vec<Room>, Vec<usize>), String> {
    let placees = file.salles.iter().filter(|s| s.x.is_some() || s.z.is_some()).count();
    if placees != 0 && placees != file.salles.len() {
        return Err("soit toutes les salles ont un x et un z (un plan), soit aucune (une enfilade)".into());
    }
    let mut rooms = Vec::new();
    let mut index = Vec::new();
    for (i, s) in file.salles.iter().enumerate() {
        index.push(rooms.len());
        if placees == 0 {
            enfiler(&mut rooms, s, i, file.salles.len())?;
        } else {
            let (murs, hauteur) = if s.couloir { (MURS_COULOIR, 3.2) } else { (MURS, 4.5) };
            rooms.push(salle(s, i, s.x.unwrap_or(0.0), s.z.unwrap_or(0.0), murs, hauteur)?);
        }
    }
    verifier(&rooms)?;
    mirror_doors(&mut rooms);
    Ok((rooms, index))
}

/// Une salle du fichier, à sa place ; `murs` et `hauteur` servent si le fichier ne les donne pas.
fn salle(s: &Salle, i: usize, x: f32, z: f32, murs: [u8; 3], hauteur: f32) -> Result<Room, String> {
    let doors = s.portes.iter().flatten().map(|p| {
        let (mur, position, largeur) = match p {
            PorteToml::Mur(m) => (m.as_str(), None, None),
            PorteToml::Detail { mur, position, largeur } => (mur.as_str(), *position, *largeur),
        };
        let side = Side::parse(mur)
            .ok_or_else(|| format!("la salle « {} » : porte sur le mur « {mur} » : il faut nord, sud, est ou ouest", s.nom))?;
        Ok(Door { side, position: position.unwrap_or(0.0), width: largeur.unwrap_or(DOOR_WIDTH) })
    });
    Ok(Room {
        name: s.nom.clone(),
        theme: s.theme.clone(),
        walls: s.murs.as_deref().map_or(Ok(murs), |c| couleur(c, &format!("la salle « {} »", s.nom)))?,
        x,
        z,
        width: s.largeur.unwrap_or(10.0),
        depth: s.profondeur.unwrap_or(10.0),
        height: s.hauteur.unwrap_or(hauteur),
        corridor: s.couloir,
        doors: doors.collect::<Result<_, String>>()?,
        number: i + 1,
    })
}

/// Ajoute la salle `i` au bout de l'enfilade, et le couloir qui mène à la suivante.
fn enfiler(rooms: &mut Vec<Room>, s: &Salle, i: usize, total: usize) -> Result<(), String> {
    let z = -(i as f32) * 16.0;
    let mut room = salle(s, i, 0.0, z, MURS, 4.0)?;
    let derniere = i + 1 == total;
    if s.portes.is_none() {
        let porte = |side| Door { side, position: 0.0, width: DOOR_WIDTH };
        room.doors.push(porte(Side::South));
        if !derniere {
            room.doors.push(porte(Side::North));
        }
    }
    rooms.push(room);
    if !derniere {
        rooms.push(Room {
            name: format!("Couloir {}", i + 1),
            theme: String::new(),
            walls: MURS_COULOIR,
            x: 0.0,
            z: z - 8.0,
            width: 3.0,
            depth: 6.0,
            height: 3.0,
            corridor: true,
            doors: Vec::new(),
            number: 0,
        });
    }
    Ok(())
}

/// Des salles à taille humaine, qui ne se chevauchent pas, et des portes qui tiennent sur leur mur.
fn verifier(rooms: &[Room]) -> Result<(), String> {
    for (i, r) in rooms.iter().enumerate() {
        if !(2.5..=120.0).contains(&r.width) || !(2.5..=120.0).contains(&r.depth) || !(2.6..=20.0).contains(&r.height) {
            return Err(format!("la salle « {} » : largeur et profondeur de 2,5 à 120 m, hauteur de 2,6 à 20 m", r.name));
        }
        if let Some(autre) = rooms[..i].iter().find(|o| overlap(r, o)) {
            return Err(format!("les salles « {} » et « {} » se chevauchent sur le plan", autre.name, r.name));
        }
        for d in &r.doors {
            let demi = r.wall_length(d.side) / 2.0 + 0.01;
            if d.width < 1.0 || d.position - d.width / 2.0 < -demi || d.position + d.width / 2.0 > demi {
                return Err(format!("la salle « {} » : une porte du mur {} dépasse du mur", r.name, d.side.french()));
            }
        }
    }
    Ok(())
}
