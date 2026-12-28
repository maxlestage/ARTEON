// Les langues de l'application : le français (la langue d'origine), l'anglais et
// l'espagnol, comme le site (src/langue.rs). La langue suit celle de l'appareil (ou celle
// choisie pour ARTEON dans les Réglages d'iOS) ; toute autre langue donne le français.
//
// Les textes de l'interface s'écrivent dans les trois langues côte à côte, comme le `t()`
// du site : `L("Favoris", "Favourites", "Favoritos")`. Rien à empaqueter (ni catalogue de
// chaînes, ni dossiers .lproj) : le même code se compile avec Xcode, avec Swift Playgrounds
// et sous Linux pour les tests. Les données (titres, notices, biographies) arrivent déjà
// traduites dans le catalogue de la langue (`en/catalogue.json`, `es/catalogue.json`).
//
// Rien que Foundation : ce fichier se teste aussi sous Linux.

import Foundation

/// Une langue de l'application.
enum AppLanguage: String, CaseIterable, Sendable {
    case fr, en, es, de, it, pt

    /// La langue de l'application : celle choisie dans les réglages d'ARTEON, sinon celle de
    /// l'appareil (ou celle choisie pour ARTEON dans les Réglages d'iOS).
    static var current: AppLanguage {
        lock.lock()
        defer { lock.unlock() }
        return chosen
    }

    /// La clé du choix dans les préférences : « auto » (l'appareil), « fr », « en » ou « es ».
    static let preferenceKey = "langue"

    private static let lock = NSLock()
    nonisolated(unsafe) private static var chosen: AppLanguage = from(preference: UserDefaults.standard.string(forKey: preferenceKey))

    /// La langue d'un choix des réglages : la sienne, ou celle de l'appareil pour « auto ».
    static func from(preference: String?, device: [String] = Locale.preferredLanguages) -> AppLanguage {
        preference.flatMap(AppLanguage.init(rawValue:)) ?? resolve(device)
    }

    /// Change la langue de l'application (le choix des réglages). Le musée se recharge
    /// ensuite dans cette langue (ARTEONApp).
    static func choose(preference: String?) {
        let language = from(preference: preference)
        lock.lock()
        chosen = language
        lock.unlock()
    }

    /// La première langue connue parmi les langues préférées (`en-GB`, `es-419`…), le
    /// français sinon.
    static func resolve(_ preferred: [String]) -> AppLanguage {
        for code in preferred {
            let language = code.lowercased().prefix { $0.isLetter }
            if let known = AppLanguage(rawValue: String(language)) { return known }
        }
        return .fr
    }

    /// Le début des adresses des pages du site : rien pour le français, `en/` et `es/`
    /// sinon. Les fichiers communs (images, données, collections) n'en ont pas.
    var pagePrefix: String { self == .fr ? "" : "\(rawValue)/" }

    /// Le catalogue du musée dans cette langue (`catalogue.json`, `en/catalogue.json`).
    var catalogueFile: String { pagePrefix + "catalogue.json" }

    /// La langue de l'audioguide (une voix de l'appareil).
    var speechLanguage: String {
        switch self {
        case .fr: "fr-FR"
        case .en: "en-GB"
        case .es: "es-ES"
        case .de: "de-DE"
        case .it: "it-IT"
        case .pt: "pt-PT"
        }
    }

    /// Le nom de la langue, dans cette langue.
    var name: String {
        switch self {
        case .fr: "Français"
        case .en: "English"
        case .es: "Español"
        case .de: "Deutsch"
        case .it: "Italiano"
        case .pt: "Português"
        }
    }

    /// La locale des textes (tri, accents).
    var locale: Locale { Locale(identifier: rawValue) }

    /// Une langue ajoutée : ses textes viennent de `traductions/<langue>.json` (Interface.swift).
    var isAdded: Bool { !(self == .fr || self == .en || self == .es) }

    /// Le texte de cette langue. Une langue ajoutée le traduit d'après le français, sinon
    /// elle prend l'anglais.
    func pick(_ fr: String, _ en: String, _ es: String) -> String {
        switch self {
        case .fr: fr
        case .en: en
        case .es: es
        case .de, .it, .pt: InterfaceText.translate(fr, in: self) ?? en
        }
    }

    /// « 1 œuvre », « 12 œuvres » : le singulier pour 0 et 1 en français, pour 1 seulement
    /// dans les autres langues. Le nombre est écrit à la manière de l'appareil (« 1 234 »).
    func count(_ n: Int, _ fr: (String, String), _ en: (String, String), _ es: (String, String)) -> String {
        let one = self == .fr ? abs(n) <= 1 : n == 1
        let words: (String, String) = switch self {
        case .fr: fr
        case .en: en
        case .es: es
        case .de, .it, .pt: (pick(fr.0, en.0, es.0), pick(fr.1, en.1, es.1))
        }
        return "\(n.formatted()) \(one ? words.0 : words.1)"
    }

    /// Une citation : « … » en français, “…” en anglais, «…» en espagnol, „…“ en allemand.
    func quote(_ text: String) -> String {
        switch self {
        case .fr: "« \(text) »"
        case .en: "“\(text)”"
        case .es, .it, .pt: "«\(text)»"
        case .de: "„\(text)“"
        }
    }
}

/// Les textes de l'interface dans les langues ajoutées (allemand, italien, portugais) : la table
/// `traductions/<langue>.json` (le texte français → sa traduction), recopiée dans
/// Interface.swift par outils/interface.py. Un texte variable y est écrit avec `%@` à la place
/// de chaque `\(…)` : « Effacer les %@ favoris » traduit « Effacer les 12 favoris ».
enum InterfaceText {
    private struct Table {
        var exact: [String: String]
        /// Les modèles à trous : les morceaux du français autour des `%@`, et la traduction.
        var templates: [(parts: [String], translation: String)]
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var tables: [AppLanguage: Table] = [:]
    /// Les textes variables déjà traduits (ou absents : `nil`), pour ne pas refaire la recherche.
    nonisolated(unsafe) private static var memo: [AppLanguage: [String: String?]] = [:]

    private static func table(_ language: AppLanguage) -> Table {
        if let table = tables[language] { return table }
        let json = InterfaceTables.json[language.rawValue] ?? "{}"
        let exact = (try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: String]) ?? [:]
        let templates = exact.filter { $0.key.contains("%@") }
            .map { (parts: $0.key.components(separatedBy: "%@"), translation: $0.value) }
            // Les plus longs d'abord : le modèle le plus précis gagne.
            .sorted { $0.parts.joined().count > $1.parts.joined().count }
        let table = Table(exact: exact, templates: templates)
        tables[language] = table
        return table
    }

    /// La traduction d'un texte français dans une langue ajoutée, ou `nil` si elle manque.
    static func translate(_ french: String, in language: AppLanguage) -> String? {
        lock.lock()
        defer { lock.unlock() }
        let table = table(language)
        if let exact = table.exact[french] { return exact }
        if let known = memo[language]?[french] { return known }
        var found: String?
        for template in table.templates {
            if let values = match(french, template.parts) {
                var output = ""
                var rest = Substring(template.translation)
                for value in values {
                    guard let r = rest.range(of: "%@") else { break }
                    output += String(rest[..<r.lowerBound]) + value
                    rest = rest[r.upperBound...]
                }
                found = output + String(rest)
                break
            }
        }
        memo[language, default: [:]][french] = .some(found)
        return found
    }

    /// Les valeurs des trous si `text` suit le modèle (`parts` : les morceaux autour des trous).
    private static func match(_ text: String, _ parts: [String]) -> [String]? {
        guard let first = parts.first, let last = parts.last, parts.count >= 2,
              text.hasPrefix(first), text.hasSuffix(last),
              text.count >= first.count + last.count else { return nil }
        var values: [String] = []
        var index = text.index(text.startIndex, offsetBy: first.count)
        let end = text.index(text.endIndex, offsetBy: -last.count)
        for k in 1..<parts.count {
            if k == parts.count - 1 {
                guard index <= end else { return nil }
                values.append(String(text[index..<end]))
            } else {
                guard let r = text.range(of: parts[k], range: index..<end) else { return nil }
                values.append(String(text[index..<r.lowerBound]))
                index = r.upperBound
            }
        }
        return values
    }
}

/// Un texte de l'interface dans la langue de l'application :
/// `L("Favoris", "Favourites", "Favoritos")`.
func L(_ fr: String, _ en: String, _ es: String) -> String {
    AppLanguage.current.pick(fr, en, es)
}

/// Un nombre et son nom, accordé : `Lcount(n, ("œuvre", "œuvres"), ("work", "works"), ("obra", "obras"))`.
func Lcount(_ n: Int, _ fr: (String, String), _ en: (String, String), _ es: (String, String)) -> String {
    AppLanguage.current.count(n, fr, en, es)
}

/// « 12 œuvres », « 12 works », « 12 obras ».
func worksCount(_ n: Int) -> String {
    Lcount(n, ("œuvre", "œuvres"), ("work", "works"), ("obra", "obras"))
}

/// Une citation dans la langue de l'application.
func Lquote(_ text: String) -> String {
    AppLanguage.current.quote(text)
}

extension Site {
    /// L'adresse d'une PAGE du site dans la langue de l'application
    /// (`van-gogh/galerie/` → `…/en/van-gogh/galerie/`). Les fichiers (images, données)
    /// passent par `Site.url`, sans la langue.
    static func page(_ path: String, in language: AppLanguage = .current) -> URL {
        url(language.pagePrefix + path)
    }
}

// MARK: - Les noms des données communes

/// Les catégories des collections du monde (outils/collections_monde.py) restent en
/// français dans les données et les filtres ; seul leur nom affiché change de langue
/// (comme outils/monde/app.js).
enum CollectionCategory {
    static let names: [String: (en: String, es: String)] = [
        "Peinture": ("Painting", "Pintura"), "Dessin": ("Drawing", "Dibujo"), "Estampe": ("Print", "Estampa"),
        "Photographie": ("Photography", "Fotografía"), "Sculpture": ("Sculpture", "Escultura"),
        "Céramique": ("Ceramics", "Cerámica"), "Textile et costume": ("Textiles and costume", "Textiles e indumentaria"),
        "Mobilier": ("Furniture", "Mobiliario"), "Verre": ("Glass", "Vidrio"), "Bijoux": ("Jewellery", "Joyería"),
        "Armes et armures": ("Arms and armour", "Armas y armaduras"),
        "Livres et manuscrits": ("Books and manuscripts", "Libros y manuscritos"),
        "Monnaies et médailles": ("Coins and medals", "Monedas y medallas"),
        "Instruments de musique": ("Musical instruments", "Instrumentos musicales"),
        "Orfèvrerie et métal": ("Metalwork", "Orfebrería y metal"), "Autres objets": ("Other objects", "Otros objetos"),
        // Les catégories plus fines (outils/categories.py).
        "Estampe japonaise": ("Japanese prints", "Estampa japonesa"),
        "Affiche": ("Posters", "Carteles"),
        "Dessin d'architecture": ("Architectural drawings", "Dibujo de arquitectura"),
        "Miniature et enluminure": ("Miniatures and illumination", "Miniatura e iluminación"),
        "Rouleaux et paravents": ("Scrolls and screens", "Rollos y biombos"),
        "Icônes et retables": ("Icons and altarpieces", "Iconos y retablos"),
        "Aquarelle": ("Watercolour", "Acuarela"),
        "Pastel": ("Pastel", "Pastel"),
        "Éventails": ("Fans", "Abanicos"),
        "Masques": ("Masks", "Máscaras"),
        "Vannerie": ("Basketry", "Cestería"),
        "Mosaïques et vitraux": ("Mosaics and stained glass", "Mosaicos y vidrieras"),
        "Cartes et plans": ("Maps and plans", "Mapas y planos"),
        "Horlogerie": ("Clocks and watches", "Relojería"),
        "Art funéraire égyptien": ("Egyptian funerary art", "Arte funerario egipcio"),
        "Sceaux et amulettes": ("Seals and amulets", "Sellos y amuletos"),
        "Tapisseries et tapis": ("Tapestries and carpets", "Tapices y alfombras"),
        "Costume et mode": ("Costume and fashion", "Indumentaria y moda"),
        "Dentelle et broderie": ("Lace and embroidery", "Encaje y bordado"),
        "Vases grecs": ("Greek vases", "Vasos griegos"),
        "Porcelaine": ("Porcelain", "Porcelana"),
        "Laque": ("Lacquer", "Laca"),
        "Ivoire": ("Ivory", "Marfil"),
        "Jade et pierres dures": ("Jade and hardstones", "Jade y piedras duras"),
        "Sculpture en bronze": ("Bronze sculpture", "Escultura en bronce"),
        "Sculpture en marbre et en pierre": ("Marble and stone sculpture", "Escultura en mármol y piedra"),
        "Sculpture en bois": ("Wood sculpture", "Escultura en madera"),
        "Sculpture en terre cuite": ("Terracotta sculpture", "Escultura en terracota"),
    ]

    /// Le nom affiché d'une catégorie (`Peinture` → `Painting`).
    static func display(_ name: String, in language: AppLanguage = .current) -> String {
        guard let names = names[name] else { return name }
        return language.pick(name, names.en, names.es)
    }
}

/// « Artiste inconnu » : la valeur des données (et la clé des recherches), affichée dans la
/// langue de l'application.
func displayArtist(_ name: String) -> String {
    name == "Artiste inconnu" ? L(name, "Unknown artist", "Artista desconocido") : ArtistNames.label(name)
}

/// Les noms d'artistes dans la langue de l'application (« Le Caravage » → « Caravaggio »,
/// « Inde du Sud, époque chola » → « South India, Chola period »), appris du catalogue de la
/// langue (`artist_label`, `name_label`) quand il est lu. Les données gardent le nom français :
/// il range les artistes et interroge les musées ; seul l'affichage change. Une table par
/// langue : on peut changer de langue pendant la visite.
enum ArtistNames {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var tables: [AppLanguage: [String: String]] = [:]

    /// Ajoute des noms traduits (nom français → nom affiché) dans la langue de l'application.
    static func learn(_ names: [String: String], in language: AppLanguage = .current) {
        guard !names.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        tables[language, default: [:]].merge(names) { _, new in new }
    }

    /// Le nom affiché d'un artiste : sa traduction, ou le nom tel quel.
    static func label(_ name: String, in language: AppLanguage = .current) -> String {
        lock.lock()
        defer { lock.unlock() }
        return tables[language]?[name] ?? name
    }
}

/// Les villes, pays et licences des musées des collections (`monde/moisson.json`), écrits
/// en français.
func localizedCollectionText(_ text: String) -> String {
    guard AppLanguage.current != .fr else { return text }
    return localizedPlace(text)
        .replacingOccurrences(of: "Images et données", with: L("Images et données", "Images and data", "Imágenes y datos"))
        .replacingOccurrences(of: " ; textes de présentation", with: L(" ; textes de présentation", "; descriptive texts", "; textos de presentación"))
        .replacingOccurrences(of: "Œuvres du domaine public", with: L("Œuvres du domaine public", "Public-domain works", "Obras de dominio público"))
}

/// « Londres, Royaume-Uni » dans la langue : la ville, si son nom y change, et le pays.
private func localizedPlace(_ text: String) -> String {
    guard let comma = text.range(of: ", ", options: .backwards),
          let country = localizedCountry(String(text[comma.upperBound...]), in: .current) else { return text }
    return "\(localizedCity(String(text[..<comma.lowerBound]))), \(country)"
}

/// Un pays écrit en français, d'après les noms que le système connaît (celui d'un musée ajouté
/// plus tard est donc traduit aussi) ; `nil` si ce n'est pas un pays.
func localizedCountry(_ french: String, in language: AppLanguage) -> String? {
    // Le système dit « Chine continentale ».
    if french == "Chine" { return ["fr": "Chine", "it": "Cina"][language.rawValue] ?? "China" }
    let names = Locale(identifier: "fr")
    return Locale.Region.isoRegions.first { names.localizedString(forRegionCode: $0.identifier) == french }
        .flatMap { Locale(identifier: language.rawValue).localizedString(forRegionCode: $0.identifier) }
}

private func localizedCity(_ city: String) -> String {
    switch city {
    case "Londres": L("Londres", "London", "Londres")
    case "Copenhague": L("Copenhague", "Copenhagen", "Copenhague")
    case "Varsovie": L("Varsovie", "Warsaw", "Varsovia")
    case "Vienne": L("Vienne", "Vienna", "Viena")
    case "Anvers": L("Anvers", "Antwerp", "Amberes")
    case "La Haye": L("La Haye", "The Hague", "La Haya")
    case "Florence": L("Florence", "Florence", "Florencia")
    case "Francfort": L("Francfort", "Frankfurt", "Fráncfort")
    case "Philadelphie": L("Philadelphie", "Philadelphia", "Filadelfia")
    case "Saint-Pétersbourg": L("Saint-Pétersbourg", "Saint Petersburg", "San Petersburgo")
    case "Munich": L("Munich", "Munich", "Múnich")
    case "Cracovie": L("Cracovie", "Kraków", "Cracovia")
    case "Prague": L("Prague", "Prague", "Praga")
    case "Bruges": L("Bruges", "Bruges", "Brujas")
    case "Moscou": L("Moscou", "Moscow", "Moscú")
    case "Zurich": L("Zurich", "Zurich", "Zúrich")
    case "Bruxelles": L("Bruxelles", "Brussels", "Bruselas")
    case "Barcelone": L("Barcelone", "Barcelona", "Barcelona")
    case "Cologne": L("Cologne", "Cologne", "Colonia")
    case "Hambourg": L("Hambourg", "Hamburg", "Hamburgo")
    case "Bâle": L("Bâle", "Basel", "Basilea")
    case "Adélaïde": L("Adélaïde", "Adelaide", "Adelaida")
    case "Mexico": L("Mexico", "Mexico City", "Ciudad de México")
    case "Dublin": L("Dublin", "Dublin", "Dublín")
    case "Göteborg": L("Göteborg", "Gothenburg", "Gotemburgo")
    case "Berlin": L("Berlin", "Berlin", "Berlín")
    case "Stockholm": L("Stockholm", "Stockholm", "Estocolmo")
    case "Tokyo": L("Tokyo", "Tokyo", "Tokio")
    case "Paris": L("Paris", "Paris", "París")
    case "Pékin": L("Pékin", "Beijing", "Pekín")
    case "Erevan": L("Erevan", "Yerevan", "Ereván")
    case "La Havane": L("La Havane", "Havana", "La Habana")
    case "Édimbourg": L("Édimbourg", "Edinburgh", "Edimburgo")
    case "Gand": L("Gand", "Ghent", "Gante")
    case "Dresde": L("Dresde", "Dresden", "Dresde")
    case "Détroit": L("Détroit", "Detroit", "Detroit")
    case "Groningue": L("Groningue", "Groningen", "Groninga")
    case "Nuremberg": L("Nuremberg", "Nuremberg", "Núremberg")
    case "Saint-Louis": L("Saint-Louis", "St. Louis", "San Luis")
    case "Strasbourg": L("Strasbourg", "Strasbourg", "Estrasburgo")
    case "Venise": L("Venise", "Venice", "Venecia")
    case "Tallinn": L("Tallinn", "Tallinn", "Tallin")
    case "Versailles": L("Versailles", "Versailles", "Versalles")
    default: city
    }
}
