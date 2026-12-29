// Les collections du monde : des centaines de milliers d'œuvres du domaine public,
// dans les collections ouvertes de grands musées. L'application les récupère elle-même
// (Harvest.swift) et garde leur liste ; les images et le détail de chaque œuvre viennent du
// musée quand on les regarde. Rien que Foundation : ce fichier se teste aussi sous Linux.

import Foundation
import Synchronization

/// Un musée dont les collections ouvertes sont dans l'application.
struct CollectionMuseum: Decodable, Hashable, Sendable, Identifiable {
    var key: String
    var name: String
    var city: String
    var site: String
    var color: String
    var licence: String
    var count: Int
    /// Le fichier de ses vignettes (`vignettes-met.bin`), dans l'ancien format embarqué.
    var pack: String?
    /// Le fichier de ses images en grand, 700 px (`grandes-met.bin`), dans l'ancien format.
    var largePack: String?
    /// La latitude et la longitude de sa ville.
    var place: [Double]?

    var id: String { key }

    enum CodingKeys: String, CodingKey {
        case key = "cle", name = "nom", city = "ville", site, color = "couleur", licence
        case count = "oeuvres", pack = "paquet", largePack = "grandes", place = "lieu"
    }
}

/// Une ville de l'atlas, et ceux de ses musées dont l'application montre des œuvres.
struct AtlasCity: Identifiable, Hashable, Sendable {
    /// « Paris, France ».
    var id: String
    var latitude: Double
    var longitude: Double
    /// Du plus riche au moins riche.
    var museums: [CollectionMuseum]
    var count: Int { museums.reduce(0) { $0 + $1.count } }

    /// Les villes de ces musées, de la moins riche à la plus riche : sur la carte, la plus riche est dessus.
    /// `known` : où sont les villes, pour un musée qui ne le dit pas (une liste téléchargée avant l'atlas).
    static func cities(_ museums: [CollectionMuseum], known: [String: [Double]] = [:]) -> [AtlasCity] {
        Dictionary(grouping: museums.filter { $0.count > 0 }, by: \.city)
            .compactMap { city, museums -> AtlasCity? in
                guard let place = museums.lazy.compactMap(\.place).first ?? known[city], place.count == 2 else { return nil }
                return AtlasCity(id: city, latitude: place[0], longitude: place[1],
                                 museums: museums.sorted { ($1.count, $0.name) < ($0.count, $1.name) })
            }
            .sorted { ($0.count, $1.id) < ($1.count, $0.id) }
    }

    /// Les villes de la liste livrée avec l'application.
    static let embedded: [String: [Double]] = {
        let museums = LocalServer.shared.embedded.answer("monde/moisson.json").flatMap { HarvestPlan.parse($0.data) }?.museums ?? []
        return Dictionary(museums.compactMap { m in m.place.map { (m.city, $0) } }, uniquingKeysWith: { first, _ in first })
    }()
}

/// Une œuvre des collections du monde. L'application en a des centaines de milliers, rangées dans une
/// `WorkList` : les champs rares sont à part, et les adresses d'images sont abrégées.
struct CollectionWork: Decodable, Hashable, Sendable, Identifiable {
    var id: String
    var title: String
    var artist: String
    var date: String?
    var year: Int?
    var medium: String?
    var category: String?
    var origin: String?
    /// Le musée (`met`).
    var museum: String
    /// Son identifiant chez le musée, quand `id` n'a pas pu le garder tel quel.
    var remoteID: String?

    /// Ce que la plupart des œuvres n'ont pas : leur fiche, demandée au musée quand on l'ouvre.
    fileprivate struct Extra: Hashable, Sendable {
        var life, dimensions, text, page, gallery: String?
        var ratio: Double?
        var thumb, large: [Int]?
    }
    final class Box: Hashable, Sendable {
        fileprivate let value: Extra
        fileprivate init(_ value: Extra) { self.value = value }
        static func == (a: Box, b: Box) -> Bool { a.value == b.value }
        func hash(into hasher: inout Hasher) { hasher.combine(value) }
    }
    private(set) var box: Box?
    private var extra: Extra {
        get { box?.value ?? Extra() }
        set { box = newValue == Extra() ? nil : Box(newValue) }
    }

    /// La vie de l'artiste ou sa nationalité (« Dutch, 1853–1890 »).
    var life: String? { get { box?.value.life } set { extra.life = newValue } }
    var dimensions: String? { get { box?.value.dimensions } set { extra.dimensions = newValue } }
    /// Le texte du musée (en anglais).
    var text: String? { get { box?.value.text } set { extra.text = newValue } }
    /// La page de l'œuvre sur le site du musée.
    var page: String? { get { box?.value.page } set { extra.page = newValue } }
    /// La salle où la voir en vrai, si elle est exposée.
    var gallery: String? { get { box?.value.gallery } set { extra.gallery = newValue } }
    /// Hauteur / largeur de l'image.
    var ratio: Double? { get { box?.value.ratio } set { extra.ratio = newValue } }
    /// Sa vignette dans le paquet du musée, et son image en grand (700 px) : [décalage, longueur].
    var thumb: [Int]? { get { box?.value.thumb } set { extra.thumb = newValue } }
    var large: [Int]? { get { box?.value.large } set { extra.large = newValue } }

    private static let commons = "https://commons.wikimedia.org/wiki/Special:FilePath/"
    private static let small = "?width=250", big = "?width=1280"
    /// Les adresses des images : « * » y tient lieu du début de celles de Wikimedia Commons, et
    /// « = » seul dit « la même que la vignette, en 1280 pixels ».
    private(set) var shortThumb: String?
    private(set) var shortImage: String?

    private static func short(_ address: String?) -> String? {
        guard let address, address.hasPrefix(commons) else { return address }
        return "*" + address.dropFirst(commons.count)
    }
    private static func whole(_ address: String?) -> String? {
        guard let address, address.hasPrefix("*") else { return address }
        return commons + address.dropFirst()
    }

    /// L'adresse de sa vignette, chez le musée.
    var thumbURL: String? {
        get { Self.whole(shortThumb) }
        set {
            let image = imageURL
            shortThumb = Self.short(newValue)
            imageURL = image
        }
    }
    /// L'image en grand, sur le site du musée.
    var imageURL: String? {
        get {
            guard shortImage == "=" else { return Self.whole(shortImage) }
            return thumbURL.map { $0.dropLast(Self.small.count) + Self.big }
        }
        set {
            let address = Self.short(newValue)
            if let address, let shortThumb, shortThumb.hasSuffix(Self.small), address.hasSuffix(Self.big),
               address.dropLast(Self.big.count) == shortThumb.dropLast(Self.small.count) {
                shortImage = "="
            } else {
                shortImage = address
            }
        }
    }

    init(id: String, title: String, artist: String, date: String? = nil, year: Int? = nil, medium: String? = nil, category: String? = nil,
         origin: String? = nil, imageURL: String? = nil, museum: String, thumbURL: String? = nil, remoteID: String? = nil) {
        (self.id, self.title, self.artist, self.date, self.year) = (id, title, artist, date, year)
        (self.medium, self.category, self.origin, self.museum, self.remoteID) = (medium, category, origin, museum, remoteID)
        self.thumbURL = thumbURL
        self.imageURL = imageURL
    }

    /// Telle qu'elle était rangée.
    init(id: String, title: String, artist: String, date: String?, year: Int?, medium: String?, category: String?, origin: String?,
         museum: String, remoteID: String?, shortThumb: String?, shortImage: String?, box: Box?) {
        (self.id, self.title, self.artist, self.date, self.year) = (id, title, artist, date, year)
        (self.medium, self.category, self.origin, self.museum, self.remoteID) = (medium, category, origin, museum, remoteID)
        (self.shortThumb, self.shortImage, self.box) = (shortThumb, shortImage, box)
    }

    enum CodingKeys: String, CodingKey {
        case id = "i", title = "t", artist = "a", life = "v", date = "d", year = "y", medium = "m"
        case dimensions = "s", category = "c", origin = "o", text = "x", imageURL = "u", page = "w"
        case ratio = "r", gallery = "g", thumb = "p", museum = "k", large = "gr"
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) throws -> String? { try c.decodeIfPresent(String.self, forKey: key) }
        self.init(id: try c.decode(String.self, forKey: .id), title: try c.decode(String.self, forKey: .title),
                  artist: try c.decode(String.self, forKey: .artist), date: try text(.date), year: try c.decodeIfPresent(Int.self, forKey: .year),
                  medium: try text(.medium), category: try text(.category), origin: try text(.origin), imageURL: try text(.imageURL),
                  museum: try c.decode(String.self, forKey: .museum))
        extra = Extra(life: try text(.life), dimensions: try text(.dimensions), text: try text(.text), page: try text(.page),
                      gallery: try text(.gallery), ratio: try c.decodeIfPresent(Double.self, forKey: .ratio),
                      thumb: try c.decodeIfPresent([Int].self, forKey: .thumb), large: try c.decodeIfPresent([Int].self, forKey: .large))
    }

    /// La catégorie des œuvres qui n'en ont pas.
    static let otherCategory = "Autres objets"

    /// « Vincent van Gogh · 1889 ».
    var byline: String { [displayArtist(artist), date ?? ""].filter { !$0.isEmpty }.joined(separator: " · ") }

    /// Largeur / hauteur (pour réserver la place de l'image).
    var aspect: Double { (ratio ?? 0) > 0 ? 1 / ratio! : 0.8 }

    /// La clé de l'œuvre dans les favoris et l'historique.
    var key: WorkKey { WorkKey(exhibition: WorldCollections.favoritePrefix, work: id) }
}

struct WorldCollections: Decodable, Sendable {
    var version: Int
    var date: String
    var museums: [CollectionMuseum]
    var works: WorkList

    /// Les favoris des collections : `monde/<identifiant>`.
    static let favoritePrefix = "monde"

    enum CodingKeys: String, CodingKey {
        case version, date, museums = "musees", works = "oeuvres"
    }

    static func decode(_ data: Data) throws -> WorldCollections {
        let c = try JSONDecoder().decode(WorldCollections.self, from: data)
        guard c.version <= 1 else { throw CatalogueError.tooNew(c.version) }
        return c
    }

    func museum(_ key: String) -> CollectionMuseum? {
        museums.first { $0.key == key }
    }
}

/// Ce que l'on cherche dans les collections.
enum CollectionFilter: Hashable, Sendable {
    case museum(String)
    case category(String)
    case century(Int)
    case artist(String)
    /// Un musée qui a plusieurs listes.
    case museums([String])
    /// Un thème ou une technique, par son rang dans `SectionPlan`.
    case theme(Int)
    case technique(Int)
    /// Celles qui se rattachent à une exposition.
    case exhibition(String)
    case search(String)
    case all
}

/// Une expression régulière sans majuscules, faite surtout de mots (« egypt|greek|\bedo\b ») :
/// ils se cherchent tels quels, vingt fois plus vite, dans des centaines de milliers d'œuvres. Seules
/// les autres branches (« st\.? petersburg ») passent par `NSRegularExpression`.
struct TextPattern: @unchecked Sendable {
    private typealias Word = (bytes: [UInt8], first: Bool, last: Bool)
    private var words: [Word] = []
    /// Ceux qui ont un accent le gardent : « vélo » n'est pas « velours ».
    private var accented: [Word] = []
    private var rest: NSRegularExpression?

    init(_ pattern: String) {
        var branches = [""]
        var depth = 0, escaped = false
        for c in pattern {
            if c == "|", depth == 0, !escaped { branches.append(""); continue }
            if !escaped { depth += c == "(" ? 1 : c == ")" ? -1 : 0 }
            escaped = c == "\\" && !escaped
            branches[branches.count - 1].append(c)
        }
        var others: [String] = []
        for branch in branches {
            var word = Substring(branch)
            let first = word.hasPrefix("\\b"), last = word.hasSuffix("\\b") && word.count > 2
            if first { word = word.dropFirst(2) }
            if last { word = word.dropLast(2) }
            if !word.isEmpty, word.allSatisfy({ $0.isLetter || $0.isNumber || " -'".contains($0) }) {
                let word = word.lowercased()
                if word.utf8.allSatisfy({ $0 < 0x80 }) { words.append((Array(word.utf8), first, last)) } else { accented.append((Array(word.utf8), first, last)) }
            } else {
                others.append(branch)
            }
        }
        if !others.isEmpty { rest = try? NSRegularExpression(pattern: others.joined(separator: "|"), options: .caseInsensitive) }
    }

    func isFound(in text: String) -> Bool {
        func found(_ words: [Word], _ text: String) -> Bool {
            var text = text
            return text.withUTF8 { bytes in words.contains { Self.find($0, in: UnsafeRawBufferPointer(bytes)) } }
        }
        if found(words, folded(text)) { return true }
        if !accented.isEmpty, text.utf8.contains(where: { $0 >= 0x80 }), found(accented, text.lowercased()) { return true }
        guard let rest else { return false }
        return rest.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    private static func find(_ word: Word, in text: UnsafeRawBufferPointer) -> Bool {
        func isWord(_ byte: UInt8) -> Bool {
            byte >= 0x80 || byte == 0x5F || (0x61...0x7A).contains(byte) || (0x30...0x39).contains(byte)
        }
        guard let base = text.baseAddress else { return false }
        var from = 0
        while from < text.count, let place = memmem(base + from, text.count - from, word.bytes, word.bytes.count) {
            let start = UnsafeRawPointer(place) - base, end = start + word.bytes.count
            if (!word.first || start == 0 || !isWord(text[start - 1])) && (!word.last || end == text.count || !isWord(text[end])) { return true }
            from = start + 1
        }
        return false
    }
}

/// Ce qui rattache une œuvre du monde à une exposition, au-delà de ses artistes
/// (outils/monde/liens_expositions.json, les règles du site) : les armures n'ont pas d'auteur.
struct WingRule: Sendable {
    var artists: [String]
    /// Seulement les conditions : les artistes de l'exposition ne comptent pas.
    var conditionsOnly: Bool
    private var categories: Set<String>
    private var words, origin: TextPattern?
    private var inTitle: Bool
    private var from, to: Int?

    /// Les catégories plus fines de l'application, dans celles des règles.
    private static let finer: [String: [String]] = [
        "Peinture": ["Rouleaux et paravents", "Icônes et retables", "Miniature et enluminure"],
        "Dessin": ["Aquarelle", "Pastel", "Dessin d'architecture"], "Estampe": ["Estampe japonaise", "Affiche"],
        "Livres et manuscrits": ["Miniature et enluminure"], "Céramique": ["Vases grecs", "Porcelaine"], "Mobilier": ["Horlogerie"],
        "Textile et costume": ["Tapisseries et tapis", "Costume et mode", "Dentelle et broderie"],
        "Sculpture": ["Sculpture en bronze", "Sculpture en marbre et en pierre", "Sculpture en bois", "Sculpture en terre cuite"],
        "Autres objets": ["Laque", "Ivoire", "Jade et pierres dures", "Vannerie", "Masques", "Éventails", "Mosaïques et vitraux",
                          "Sceaux et amulettes", "Art funéraire égyptien"],
    ]

    init(_ json: [String: Any]) {
        func pattern(_ key: String) -> TextPattern? { (json[key] as? String).map(TextPattern.init) }
        artists = json["artistes"] as? [String] ?? []
        conditionsOnly = json["seulement_conditions"] as? Bool ?? false
        let names = json["categories"] as? [String] ?? []
        categories = Set(names + names.flatMap { Self.finer[$0] ?? [] })
        words = pattern("mots")
        origin = pattern("origine")
        inTitle = json["dans_titre"] as? Bool ?? false
        from = json["de"] as? Int
        to = json["a"] as? Int
    }

    /// La règle d'une exposition dans `liens_expositions.json`.
    static func of(_ slug: String, in data: Data) -> WingRule? {
        ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?[slug].flatMap { $0 as? [String: Any] }.map(WingRule.init)
    }

    var hasConditions: Bool { !categories.isEmpty || words != nil || origin != nil }

    /// Une œuvre sans date n'entre pas dans une période.
    func dates(_ year: Int?) -> Bool {
        guard from != nil || to != nil else { return true }
        guard let year else { return false }
        return year >= from ?? .min && year <= to ?? .max
    }

    /// Celles de la période et des catégories demandées, triées sans composer les autres.
    func near(_ works: WorkList) -> WorkList {
        let works = works.of(year: dates)
        return categories.isEmpty ? works : works.of(categories: categories)
    }

    func matches(_ w: CollectionWork) -> Bool {
        guard hasConditions, dates(w.year), categories.isEmpty || categories.contains(w.category ?? "Autres objets") else { return false }
        if let origin {
            guard let place = w.origin, origin.isFound(in: "\(place) \(w.artist)") else { return false }
        }
        guard let words else { return true }
        return words.isFound(in: inTitle ? w.title : "\(w.title) \(w.medium ?? "") \(w.origin ?? "")")
    }
}

/// Une exposition éphémère : douze œuvres des collections du monde, pour une semaine.
struct WeeklyShow: Hashable, Sendable, Identifiable {
    enum Kind: Hashable, Sendable { case museum, artist, category }
    var kind: Kind
    var title: String
    /// Tout le musée, l'artiste ou le genre dont elle est tirée.
    var filter: CollectionFilter
    var works: [CollectionWork]

    var id: CollectionFilter { filter }

    /// Le rang de la semaine d'un jour, et son dernier jour : elles commencent le lundi.
    static func week(of date: Date, calendar: Calendar = .current) -> (number: Int, end: Date) {
        let days = Int(((date.timeIntervalSince1970 + Double(calendar.timeZone.secondsFromGMT(for: date))) / 86_400).rounded(.down))
        // Le 1er janvier 1970 était un jeudi.
        let number = Int((Double(days + 3) / 7).rounded(.down))
        return (number, calendar.date(byAdding: .day, value: number * 7 + 3 - days, to: date) ?? date)
    }
}

/// Le texte de recherche de toutes les œuvres, bout à bout : une chaîne par œuvre prendrait trois
/// fois plus de place, et se chercherait moins vite.
struct SearchText: Sendable {
    /// Le texte de quelques dizaines de milliers d'œuvres : chaque part s'écrit de son côté.
    struct Part: Sendable {
        private var writer = ByteWriter()
        fileprivate var bytes: FrozenBytes?
        fileprivate var ends: [UInt32] = []

        mutating func append(_ text: String) {
            writer.append(text.utf8)
            ends.append(UInt32(writer.count))
        }

        /// Le texte est complet : la recherche peut commencer.
        mutating func finish() { bytes = writer.finish() }
    }

    /// Les parts, dans l'ordre des œuvres.
    let parts: [Part]

    /// Le rang de chaque œuvre qui contient tous les mots, tant que `body` rend `true`.
    func forEach(containing words: [String], _ body: (Int) -> Bool) {
        let words = words.map { Array($0.utf8) }
        var first = 0
        for part in parts {
            defer { first += part.ends.count }
            guard let bytes = part.bytes, let base = bytes.all.baseAddress else { continue }
            var start = 0
            for (i, end) in part.ends.enumerated() {
                let end = Int(end)
                let found = words.allSatisfy { memmem(base + start, end - start, $0, $0.count) != nil }
                start = end
                if found, !body(first + i) { return }
            }
        }
    }
}

/// Les index des collections, calculés une fois (en arrière-plan) : par musée, par
/// catégorie, par siècle, par artiste, et le texte de recherche de chaque œuvre.
struct CollectionIndex: Sendable {
    let collections: WorldCollections
    private let searchText: SearchText
    private let byArtist: [String: [UInt32]]
    let categories: [(name: String, count: Int)]
    /// Les siècles (rang de `centuryRank`) et leur nombre d'œuvres, du plus ancien.
    let centuries: [(rank: Int, title: String, count: Int)]
    /// Les clés des artistes des collections (sans « Artiste inconnu »), pour les compter
    /// avec ceux des expositions (`ArtistKey`). Calculées une fois : l'accueil les compte à
    /// chaque affichage, et elles sont des dizaines de milliers.
    let artistKeys: Set<String>
    /// Les sections du musée, et le rang des œuvres du monde qui vont dans chacune.
    private let plan: SectionPlan?
    private let themes, techniques: [[UInt32]]
    private let byCentury: [Int: [UInt32]]
    /// Les œuvres qui se rattachent à chaque exposition (`relate`).
    private(set) var related: [String: [UInt32]] = [:]

    /// `previous` : l'index d'avant, dont les œuvres des expositions sont reprises en attendant `related(to:)`.
    /// `size` : le nombre d'œuvres indexées ensemble, sur un cœur.
    init(_ collections: WorldCollections, plan: SectionPlan? = nil, previous: CollectionIndex? = nil, slice size: Int = 20_000) {
        self.collections = collections
        self.plan = plan
        // Par tranches, sur tous les cœurs : dix secondes pour 733 000 œuvres sur un seul.
        let works = collections.works
        let slices = stride(from: 0, to: works.count, by: size).map { $0..<min($0 + size, works.count) }
        let parts = Mutex([Slice?](repeating: nil, count: slices.count))
        DispatchQueue.concurrentPerform(iterations: slices.count) { n in
            let slice = Slice(works, slices[n], plan)
            parts.withLock { $0[n] = slice }
        }
        let done = parts.withLock { $0.compactMap { $0 } }
        // Réunies dans l'ordre : les rangs restent croissants.
        var themes: [[UInt32]] = Array(repeating: [], count: plan?.themes.count ?? 0)
        var techniques: [[UInt32]] = Array(repeating: [], count: plan?.techniques.count ?? 0)
        var byCentury: [Int: [UInt32]] = [:]
        var byArtist: [String: [UInt32]] = [:]
        var titles: [Int: String] = [:]
        for slice in done {
            for i in themes.indices { themes[i] += slice.themes[i] }
            for i in techniques.indices { techniques[i] += slice.techniques[i] }
            byCentury.merge(slice.byCentury) { $0 + $1 }
            for (artist, ranks) in slice.byArtist { byArtist[artist, default: []] += ranks }
            titles.merge(slice.titles) { first, _ in first }
        }
        self.searchText = SearchText(parts: done.map(\.searchText))
        self.byArtist = byArtist
        (self.themes, self.techniques, self.byCentury) = (themes, techniques, byCentury)
        if let previous, !previous.related.isEmpty {
            let ranks = collections.works.packed.ranks(of: previous.collections.works.packed)
            related = previous.related.mapValues { $0.map { ranks[Int($0)] }.filter { $0 != .max } }
        }
        self.categories = collections.works.categories
        self.centuries = byCentury.map { ($0.key, titles[$0.key] ?? "", $0.value.count) }.sorted { $0.rank < $1.rank }
        self.artistKeys = Set(byArtist.keys).subtracting(["", ArtistKey.of("Artiste inconnu")])
    }

    /// Les index d'une tranche des œuvres ; les rangs sont ceux de la liste entière.
    private struct Slice: Sendable {
        var themes, techniques: [[UInt32]]
        var byCentury: [Int: [UInt32]] = [:]
        /// Le nom des siècles.
        var titles: [Int: String] = [:]
        var byArtist: [String: [UInt32]] = [:]
        var searchText = SearchText.Part()

        init(_ works: WorkList, _ range: Range<Int>, _ plan: SectionPlan?) {
            themes = Array(repeating: [], count: plan?.themes.count ?? 0)
            techniques = Array(repeating: [], count: plan?.techniques.count ?? 0)
            // La clé de chaque nom d'artiste et les techniques de chaque façon de l'écrire,
            // calculées une fois.
            var keyOfName: [String: String] = [:]
            var techniquesOf: [[String?]: [Int]] = [:]
            let translated = AppLanguage.current != .fr
            for i in range {
                let w = works[i], rank = UInt32(i)
                let artist: String
                if let known = keyOfName[w.artist] {
                    artist = known
                } else {
                    artist = ArtistKey.of(w.artist)
                    keyOfName[w.artist] = artist
                }
                // La catégorie aussi dans la langue de l'application (« painting », « pintura »).
                let category = w.category.map { c in translated ? "\(c) \(CollectionCategory.display(c))" : c } ?? ""
                searchText.append(folded(
                    "\(w.title) \(w.artist) \(w.date ?? "") \(w.medium ?? "") \(category) \(w.origin ?? "") \(w.museum)"
                ))
                byArtist[artist, default: []].append(rank)
                if let plan {
                    // Une œuvre va une seule fois dans un thème, même si deux de ses mots le disent.
                    func add(_ theme: Int) { if themes[theme].last != rank { themes[theme].append(rank) } }
                    plan.themeWords.forEach(in: folded(w.title), add)
                    if let origin = w.origin { plan.themeWords.forEach(in: folded(origin), add) }
                    let written = [w.medium, w.medium == nil ? w.category : nil]
                    let found: [Int]
                    if let known = techniquesOf[written] {
                        found = known
                    } else {
                        found = plan.techniques(medium: w.medium, category: w.category)
                        techniquesOf[written] = found
                    }
                    for technique in found { techniques[technique].append(rank) }
                }
                if let y = w.year {
                    let century = centuryRank(y)
                    byCentury[century, default: []].append(rank)
                    if titles[century] == nil { titles[century] = centuryLabel(y) }
                }
            }
            searchText.finish()
        }
    }

    var count: Int { collections.works.count }

    /// Les artistes des collections : leur clé, le nom le plus fréquent et leur nombre d'œuvres.
    var artists: [(key: String, name: String, count: Int)] {
        let unknown = ArtistKey.of("Artiste inconnu")
        return byArtist.compactMap { key, indices in
            guard !key.isEmpty, key != unknown else { return nil }
            var names: [String: Int] = [:]
            for w in collections.works.at(indices) { names[w.artist, default: 0] += 1 }
            let name = names.max { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }?.key ?? key
            return (key, name, indices.count)
        }
    }

    /// L'aile de la galerie 3D d'une exposition : les œuvres des collections du monde qui s'y
    /// rattachent, de la plus ancienne à la plus récente, sans celles qu'elle montre déjà. Au plus
    /// `limit`, partagées entre les artistes et réparties sur toute leur vie.
    func wing(of exhibition: Exhibition, rule: WingRule? = nil, limit: Int = 240) -> [CollectionWork] {
        let shown = Set(exhibition.works.map { folded($0.title) })
        func hangs(_ w: CollectionWork) -> Bool { w.thumbURL != nil && !shown.contains(folded(w.title)) }
        func byDate(_ works: [CollectionWork]) -> [CollectionWork] {
            works.sorted { ($0.year ?? .max, $0.id) < ($1.year ?? .max, $1.id) }
        }
        func spread(_ works: [CollectionWork], _ n: Int) -> [CollectionWork] {
            let n = min(n, works.count)
            return (0..<n).map { works[$0 * works.count / n] }
        }
        var result: [CollectionWork] = []
        if rule?.conditionsOnly != true {
            // Des œuvres à plat : la galerie les accroche au mur, encadrées.
            let flat: Set<String> = ["Peinture", "Dessin", "Estampe", "Estampe japonaise", "Aquarelle", "Pastel", "Affiche",
                                     "Miniature et enluminure", "Icônes et retables", "Photographie"]
            let names = exhibition.works.map(\.artist) + [exhibition.artist] + (rule?.artists ?? [])
            let keys = Set(names.map(ArtistKey.of)).intersection(artistKeys)
            let room = rule?.hasConditions == true ? limit / 2 : limit
            for key in keys.sorted() {
                let works = collections.works.at(byArtist[key] ?? [])
                    .filter { flat.contains($0.category ?? "") && rule?.dates($0.year) != false && hangs($0) }
                result += spread(byDate(works), max(4, room / keys.count))
            }
            result = Array(result.prefix(limit))
        }
        if let rule, rule.hasConditions {
            let taken = Set(result.map(\.id))
            result += spread(byDate(rule.near(collections.works).filter { rule.matches($0) && !taken.contains($0.id) && hangs($0) }), limit - result.count)
        }
        return byDate(result)
    }

    /// Ce que la galerie 3D demande au musée du site et que l'application compose elle-même :
    /// la liste de l'aile (`/monde/donnees/expo-van-gogh.json`).
    func wingData(of exhibition: Exhibition, rule: WingRule? = nil) -> Data {
        let rows = wing(of: exhibition, rule: rule).map { [$0.id, $0.title, $0.artist, $0.date ?? $0.year.map(String.init) ?? ""] }
        return (try? JSONEncoder().encode(rows)) ?? Data("[]".utf8)
    }

    /// La première œuvre d'un artiste (pour sa vignette).
    func firstWork(ofArtist key: String) -> CollectionWork? {
        byArtist[key]?.first.map { collections.works[Int($0)] }
    }

    func work(_ id: String) -> CollectionWork? {
        collections.works.packed.position(id).map { collections.works[$0] }
    }

    /// Les œuvres d'un filtre (au plus `limit`).
    func works(_ filter: CollectionFilter, limit: Int = .max) -> WorkList {
        let all = collections.works
        switch filter {
        case .all:
            return limit < all.count ? all.at(0..<UInt32(limit)) : all
        case .museum(let key):
            return all.of(museum: key, limit: limit)
        case .category(let name):
            return all.of(categories: [name], limit: limit)
        case .museums(let keys):
            return all.of(museums: Set(keys))
        case .theme, .technique, .exhibition, .century:
            return all.at(ranks(filter).prefix(limit))
        case .artist(let name):
            return all.at((byArtist[ArtistKey.of(name)] ?? []).prefix(limit))
        case .search(let query):
            let words = Self.searchWords(query)
            var found: [UInt32] = []
            if !words.isEmpty, limit > 0 {
                searchText.forEach(containing: words) { found.append(UInt32($0)); return found.count < limit }
            }
            return all.at(found)
        }
    }

    /// Le rang des œuvres d'une section.
    private func ranks(_ filter: CollectionFilter) -> [UInt32] {
        switch filter {
        case .theme(let i): themes.indices.contains(i) ? themes[i] : []
        case .technique(let i): techniques.indices.contains(i) ? techniques[i] : []
        case .exhibition(let slug): related[slug] ?? []
        case .century(let rank): byCentury[rank] ?? []
        default: []
        }
    }

    /// Le même index, avec les œuvres de chaque exposition : celles de ses artistes, et celles que
    /// ses règles y rattachent. Il faut lire beaucoup d'œuvres : c'est fait après avoir montré l'index.
    func related(to plan: SectionPlan) async -> CollectionIndex {
        // Trois expositions à la fois : quelques secondes pour des centaines de milliers d'œuvres.
        let queues = 3
        let found = await withTaskGroup(of: [(String, [UInt32])].self) { group in
            for first in 0..<queues {
                group.addTask {
                    stride(from: first, to: plan.exhibitions.count, by: queues).map { i in
                        let exhibition = plan.exhibitions[i]
                        return (exhibition.slug, Task.isCancelled ? [] : relatives(of: exhibition, rule: plan.rules[exhibition.slug]))
                    }
                }
            }
            var all: [String: [UInt32]] = [:]
            for await some in group { for (slug, ranks) in some { all[slug] = ranks } }
            return all
        }
        var index = self
        index.related = found
        return index
    }

    private func relatives(of exhibition: Exhibition, rule: WingRule?) -> [UInt32] {
        var ranks = Set<UInt32>()
        if rule?.conditionsOnly != true {
            let names = exhibition.works.map(\.artist) + [exhibition.artist] + (rule?.artists ?? [])
            for key in Set(names.map(ArtistKey.of)).intersection(artistKeys) {
                let works = collections.works.at(byArtist[key] ?? [])
                ranks.formUnion((rule.map { rule in works.of(year: rule.dates) } ?? works).ranks)
            }
        }
        if let rule, rule.hasConditions {
            let near = rule.near(collections.works)
            for (rank, work) in zip(near.ranks, near) where rule.matches(work) { ranks.insert(rank) }
        }
        return ranks.sorted()
    }

    /// Les mots d'une recherche, sans accents ni majuscules.
    private static func searchWords(_ query: String) -> [String] {
        folded(query.trimmingCharacters(in: .whitespacesAndNewlines)).split(separator: " ").map(String.init)
    }

    /// Le nombre d'œuvres d'un filtre.
    func count(_ filter: CollectionFilter) -> Int {
        switch filter {
        case .all: return count
        case .museum(let key): return collections.museum(key)?.count ?? 0
        case .category(let name): return categories.first { $0.name == name }?.count ?? 0
        case .century(let rank): return centuries.first { $0.rank == rank }?.count ?? 0
        case .artist(let name): return byArtist[ArtistKey.of(name)]?.count ?? 0
        case .museums(let keys): return keys.reduce(0) { $0 + (collections.museum($1)?.count ?? 0) }
        case .theme, .technique, .exhibition: return ranks(filter).count
        case .search(let query):
            // Compter sans copier les œuvres trouvées.
            let words = Self.searchWords(query)
            guard !words.isEmpty else { return 0 }
            var found = 0
            searchText.forEach(containing: words) { _ in found += 1; return true }
            return found
        }
    }

    /// Le titre d'un filtre.
    func title(_ filter: CollectionFilter) -> String {
        switch filter {
        case .all: L("Toutes les œuvres", "All works", "Todas las obras")
        case .museum(let key): collections.museum(key)?.name ?? key
        case .category(let name): CollectionCategory.display(name)
        case .century(let rank): centuries.first { $0.rank == rank }?.title ?? L("Un siècle", "A century", "Un siglo")
        case .artist(let name): displayArtist(name)
        case .museums(let keys): keys.first.flatMap(collections.museum)?.name ?? ""
        case .theme(let i): plan.flatMap { $0.themes.indices.contains(i) ? $0.themes[i].title : nil } ?? ""
        case .technique(let i): plan.flatMap { $0.techniques.indices.contains(i) ? $0.techniques[i].group.title : nil } ?? ""
        case .exhibition(let slug): plan?.exhibitions.first { $0.slug == slug }?.name ?? ""
        case .search(let query): Lquote(query)
        }
    }

    /// Les expositions éphémères d'une semaine : deux musées, un artiste et un genre, douze œuvres
    /// chacun. Chaque choix ne dépend que de la semaine et du nom tiré : une œuvre qui arrive
    /// pendant la récolte ne rebat pas les cartes.
    func weeklyShows(week: Int) -> [WeeklyShow] {
        func rank(_ text: String) -> UInt64 {
            var hash: UInt64 = 0xCBF2_9CE4_8422_2325
            for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01B3 }
            var rng = SplitMix64(seed: hash &+ UInt64(truncatingIfNeeded: week) &* 0x9E37_79B9_7F4A_7C15)
            return rng.next()
        }
        let unknown = ArtistKey.of("Artiste inconnu")
        /// Douze œuvres avec image et titre, deux au plus d'un même artiste s'il y en a plusieurs.
        func hang(_ works: WorkList, perArtist: Int) -> [CollectionWork] {
            let ranked = works.filter { $0.thumbURL != nil && $0.title != "Sans titre" }
                .map { (rank: rank($0.id), work: $0) }.sorted { ($0.rank, $0.work.id) < ($1.rank, $1.work.id) }
            var (hung, artists, titles): ([CollectionWork], [String: Int], Set<String>) = ([], [:], [])
            for (_, work) in ranked where hung.count < 12 {
                let artist = ArtistKey.of(work.artist)
                guard artist == unknown || artists[artist, default: 0] < perArtist, titles.insert(folded(work.title)).inserted else { continue }
                artists[artist, default: 0] += 1
                hung.append(work)
            }
            return hung.count == 12 ? hung.sorted { ($0.year ?? .max, $0.id) < ($1.year ?? .max, $1.id) } : []
        }
        func draw(_ kind: WeeklyShow.Kind, _ filters: [(name: String, filter: CollectionFilter)], _ count: Int) -> [WeeklyShow] {
            var shows: [WeeklyShow] = []
            for (_, filter) in filters.map({ (rank($0.name), $0.filter) }).sorted(by: { $0.0 < $1.0 }) where shows.count < count {
                let works = hang(works(filter), perArtist: kind == .artist ? 12 : 2)
                if !works.isEmpty { shows.append(WeeklyShow(kind: kind, title: title(filter), filter: filter, works: works)) }
            }
            return shows
        }
        let museums = collections.museums.filter { $0.count >= 40 }.map { (name: $0.key, filter: CollectionFilter.museum($0.key)) }
        let artists = byArtist.filter { $0.value.count >= 20 && artistKeys.contains($0.key) }
            .map { (name: $0.key, filter: CollectionFilter.artist(collections.works[Int($0.value[0])].artist)) }
        let genres = categories.filter { $0.count >= 100 && $0.name != "Autres objets" }.map { (name: $0.name, filter: CollectionFilter.category($0.name)) }
        return draw(.museum, museums, 2) + draw(.artist, artists, 1) + draw(.category, genres, 1)
    }

    /// Des œuvres au hasard, les mêmes toute la journée.
    func picks(_ count: Int, day: Int) -> [CollectionWork] {
        guard !collections.works.isEmpty else { return [] }
        var rng = SplitMix64(seed: UInt64(truncatingIfNeeded: day) &* 2_654_435_761)
        return (0..<count).map { _ in collections.works[Int(rng.next() % UInt64(collections.works.count))] }
    }
}
