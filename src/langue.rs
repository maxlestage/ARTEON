//! Les langues d'ARTEON : le français (la langue d'origine, à `/`), l'anglais (`/en/`),
//! l'espagnol (`/es/`), l'allemand (`/de/`), l'italien (`/it/`) et le portugais (`/pt/`).
//!
//! La langue de la page en cours de rendu est gardée par fil d'exécution : le serveur la
//! fixe au début de chaque page (les pages se rendent d'un trait, sans attente), et, dans
//! le navigateur, les îlots la lisent dans `<html lang>`. Les textes de l'interface
//! s'écrivent dans les trois langues d'origine côte à côte : `t("Accueil", "Home", "Inicio")` ;
//! les langues ajoutées les traduisent d'après le français, dans `traductions/<langue>.json`
//! (outils/interface.py), et prennent l'anglais pour un texte qui n'y est pas encore.

use std::cell::Cell;

use crate::artworks::{EXHIBITIONS, Exhibition};

pub use arteon_core::Lang;

/// Les expositions dans cette langue (traduites dans `expositions/traductions/`).
pub fn exhibitions(lang: Lang) -> &'static [Exhibition] {
    match lang {
        Lang::Fr => EXHIBITIONS,
        Lang::En => crate::artworks::EXHIBITIONS_EN,
        Lang::Es => crate::artworks::EXHIBITIONS_ES,
        Lang::De => crate::artworks::EXHIBITIONS_DE,
        Lang::It => crate::artworks::EXHIBITIONS_IT,
        Lang::Pt => crate::artworks::EXHIBITIONS_PT,
    }
}

thread_local! {
    static LANG: Cell<Lang> = const { Cell::new(Lang::Fr) };
}

/// La langue de la page en cours.
pub fn lang() -> Lang {
    LANG.with(Cell::get)
}

/// Fixe la langue de la page en cours.
pub fn set_lang(lang: Lang) {
    LANG.with(|l| l.set(lang));
}

/// Un texte de l'interface, dans la langue de la page.
pub fn t(fr: &'static str, en: &'static str, es: &'static str) -> &'static str {
    match lang() {
        Lang::Fr => fr,
        Lang::En => en,
        Lang::Es => es,
        other => translated(other, fr, en),
    }
}

// Les tables des langues ajoutées, écrites par build.rs d'après traductions/<langue>.json :
// `INTERFACE_DE`, `INTERFACE_IT`, `INTERFACE_PT`, des paires (français, traduction) triées.
include!(concat!(env!("OUT_DIR"), "/interface.rs"));

/// Un texte de l'interface dans une langue ajoutée : sa traduction d'après le français,
/// sinon l'anglais.
pub fn translated(lang: Lang, fr: &'static str, en: &'static str) -> &'static str {
    let table: &[(&str, &str)] = match lang {
        Lang::De => INTERFACE_DE,
        Lang::It => INTERFACE_IT,
        Lang::Pt => INTERFACE_PT,
        Lang::Fr => return fr,
        Lang::En | Lang::Es => return en,
    };
    match table.binary_search_by(|(k, _)| (*k).cmp(fr)) {
        Ok(i) => table[i].1,
        Err(_) => en,
    }
}

/// `tf!` dans une langue ajoutée : le modèle traduit, rempli à l'exécution. Les marques
/// sont celles de `format!` qu'ARTEON emploie : `{}`, `{:.N}`, et `{{` / `}}`.
pub fn format_runtime(template: &str, args: &[&dyn std::fmt::Display]) -> String {
    use std::fmt::Write;
    let mut out = String::with_capacity(template.len() + 16);
    let mut args = args.iter();
    let mut rest = template;
    while let Some(i) = rest.find(['{', '}']) {
        out.push_str(&rest[..i]);
        let tail = &rest[i..];
        if tail.starts_with("{{") || tail.starts_with("}}") {
            out.push_str(&tail[..1]);
            rest = &tail[2..];
        } else if tail.starts_with('{') {
            let end = tail.find('}').unwrap_or(tail.len() - 1);
            let spec = &tail[1..end];
            if let Some(arg) = args.next() {
                match spec.strip_prefix(":.").and_then(|p| p.parse::<usize>().ok()) {
                    Some(precision) => {
                        let _ = write!(out, "{arg:.precision$}");
                    }
                    None => {
                        let _ = write!(out, "{arg}");
                    }
                }
            }
            rest = &tail[end + 1..];
        } else {
            out.push('}');
            rest = &tail[1..];
        }
    }
    out.push_str(rest);
    out
}

/// La licence d'une reproduction dans la langue de la page : les fichiers des expositions
/// l'écrivent en français (« Domaine public »), les licences libres gardent leur nom (CC0,
/// CC BY-SA 4.0…).
pub fn licence(licence: &'static str) -> &'static str {
    match licence {
        "" | "Domaine public" => t("Domaine public", "Public domain", "Dominio público"),
        "Aucune restriction connue (Brooklyn Museum)" => t(
            "Aucune restriction connue (Brooklyn Museum)",
            "No known copyright restrictions (Brooklyn Museum)",
            "Sin restricciones de derechos conocidas (Brooklyn Museum)",
        ),
        other => other,
    }
}

/// L'auteur d'une reproduction dans la langue de la page (« Photo : … » → « Photo: … »).
pub fn credit_author(author: &str) -> String {
    match author.strip_prefix("Photo : ") {
        Some(who) => crate::tf!("Photo : {}", "Photo: {}", "Foto: {}", who),
        None => author.to_owned(),
    }
}

/// Une adresse du site dans la langue de la page (`/credits` → `/en/credits`).
pub fn u(path: &str) -> String {
    let prefix = lang().prefix();
    if prefix.is_empty() || !path.starts_with('/') {
        path.to_owned()
    } else if path == "/" {
        format!("{prefix}/")
    } else if let Some(rest) = path.strip_prefix("/#") {
        format!("{prefix}/#{rest}")
    } else {
        format!("{prefix}{path}")
    }
}

/// La même exposition dans la langue de la page.
pub fn localized(ex: &'static Exhibition) -> &'static Exhibition {
    exhibitions(lang()).iter().find(|e| e.slug == ex.slug).unwrap_or(ex)
}

/// Un texte formaté dans la langue de la page : `tf!("{} œuvres", "{} works", "{} obras", n)`.
#[macro_export]
macro_rules! tf {
    ($fr:literal, $en:literal, $es:literal $(, $arg:expr)* $(,)?) => {
        match $crate::langue::lang() {
            $crate::langue::Lang::Fr => format!($fr $(, $arg)*),
            $crate::langue::Lang::En => format!($en $(, $arg)*),
            $crate::langue::Lang::Es => format!($es $(, $arg)*),
            other => $crate::langue::format_runtime(
                $crate::langue::translated(other, $fr, $en),
                &[$(&$arg as &dyn ::std::fmt::Display),*],
            ),
        }
    };
}

#[cfg(test)]
mod tests_langues_ajoutees {
    use super::*;

    #[test]
    fn added_languages_translate_from_the_french_or_fall_back_to_english() {
        set_lang(Lang::De);
        assert_eq!(t("Expositions", "Exhibitions", "Exposiciones"), "Ausstellungen");
        assert_eq!(t("Un texte absent de la table", "A missing text", "Un texto"), "A missing text");
        assert_eq!(crate::tf!("{} œuvres", "{} works", "{} obras", 12), "12 Werke");
        set_lang(Lang::It);
        assert_eq!(t("Expositions", "Exhibitions", "Exposiciones"), "Mostre");
        set_lang(Lang::Fr);
        assert_eq!(Lang::from_code("pt-BR"), Lang::Pt);
        assert!(Lang::ALL.iter().all(|l| !exhibitions(*l).is_empty()));
    }

    #[test]
    fn the_runtime_formatter_follows_format() {
        assert_eq!(format_runtime("{} · {:.1} m · {{x}}", &[&"a", &2.345f32]), "a · 2.3 m · {x}");
        assert_eq!(format_runtime("{:.0} × {:.0}", &[&3.6f32, &4.2f32]), format!("{:.0} × {:.0}", 3.6f32, 4.2f32));
    }
}
