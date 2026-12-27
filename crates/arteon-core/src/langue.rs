//! Les langues d'ARTEON.

/// Une langue du site.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Lang {
    Fr,
    En,
    Es,
    De,
    It,
    Pt,
}

impl Lang {
    /// Toutes les langues, le français d'abord.
    pub const ALL: [Lang; 6] = [Lang::Fr, Lang::En, Lang::Es, Lang::De, Lang::It, Lang::Pt];

    /// Le code de la langue (`fr`, `en`, `es`, `de`, `it`, `pt`).
    pub fn code(self) -> &'static str {
        match self {
            Lang::Fr => "fr",
            Lang::En => "en",
            Lang::Es => "es",
            Lang::De => "de",
            Lang::It => "it",
            Lang::Pt => "pt",
        }
    }

    /// Le début des adresses : rien pour le français, `/en`, `/es`… sinon.
    pub fn prefix(self) -> &'static str {
        match self {
            Lang::Fr => "",
            Lang::En => "/en",
            Lang::Es => "/es",
            Lang::De => "/de",
            Lang::It => "/it",
            Lang::Pt => "/pt",
        }
    }

    /// Le nom de la langue, dans cette langue.
    pub fn name(self) -> &'static str {
        match self {
            Lang::Fr => "Français",
            Lang::En => "English",
            Lang::Es => "Español",
            Lang::De => "Deutsch",
            Lang::It => "Italiano",
            Lang::Pt => "Português",
        }
    }

    /// La locale Open Graph (`fr_FR`, `en_GB`…).
    pub fn locale(self) -> &'static str {
        match self {
            Lang::Fr => "fr_FR",
            Lang::En => "en_GB",
            Lang::Es => "es_ES",
            Lang::De => "de_DE",
            Lang::It => "it_IT",
            Lang::Pt => "pt_PT",
        }
    }

    /// La langue d'un code (`en`, `es-MX`, `pt-BR`…), le français par défaut.
    pub fn from_code(code: &str) -> Lang {
        match code.get(..2).unwrap_or("") {
            "en" => Lang::En,
            "es" => Lang::Es,
            "de" => Lang::De,
            "it" => Lang::It,
            "pt" => Lang::Pt,
            _ => Lang::Fr,
        }
    }

    /// Une langue ajoutée (traduite d'après le français, dans `traductions/<langue>.json`).
    pub fn is_added(self) -> bool {
        !matches!(self, Lang::Fr | Lang::En | Lang::Es)
    }

    /// Le nom des fichiers de textes d'une exposition dans cette langue
    /// (`donnees/monet.json`, `donnees/monet.en.json`).
    pub fn texts_file(self, slug: &str) -> String {
        match self {
            Lang::Fr => format!("{slug}.json"),
            other => format!("{slug}.{}.json", other.code()),
        }
    }
}
