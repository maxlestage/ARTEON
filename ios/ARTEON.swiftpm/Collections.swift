// Les collections du monde : des centaines de milliers d'œuvres du domaine public,
// dans les collections ouvertes de grands musées. L'application les récupère elle-même
// (Harvest.swift) et garde leur liste ; les images et le détail de chaque œuvre viennent du
// musée quand on les regarde. Rien que Foundation : ce fichier se teste aussi sous Linux.

import Foundation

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

    var id: String { key }

    enum CodingKeys: String, CodingKey {
        case key = "cle", name = "nom", city = "ville", site, color = "couleur", licence
        case count = "oeuvres", pack = "paquet", largePack = "grandes"
    }
}

/// Une œuvre des collections du monde.
struct CollectionWork: Decodable, Hashable, Sendable, Identifiable {
    var id: String
    var title: String
    var artist: String
    /// La vie de l'artiste ou sa nationalité (« Dutch, 1853–1890 »).
    var life: String?
    var date: String?
    var year: Int?
    var medium: String?
    var dimensions: String?
    var category: String?
    var origin: String?
    /// Le texte du musée (en anglais).
    var text: String?
    /// L'image en grand, sur le site du musée.
    var imageURL: String?
    /// La page de l'œuvre sur le site du musée.
    var page: String?
    /// Hauteur / largeur de l'image.
    var ratio: Double?
    /// La salle où la voir en vrai, si elle est exposée.
    var gallery: String?
    /// Sa vignette dans le paquet du musée : [décalage, longueur].
    var thumb: [Int]?
    /// Son image en grand (700 px) dans le paquet des grandes images : [décalage, longueur].
    var large: [Int]?
    /// Le musée (`met`).
    var museum: String
    /// L'adresse de sa vignette, chez le musée.
    var thumbURL: String? = nil
    /// Son identifiant chez le musée, quand `id` n'a pas pu le garder tel quel.
    var remoteID: String? = nil

    enum CodingKeys: String, CodingKey {
        case id = "i", title = "t", artist = "a", life = "v", date = "d", year = "y", medium = "m"
        case dimensions = "s", category = "c", origin = "o", text = "x", imageURL = "u", page = "w"
        case ratio = "r", gallery = "g", thumb = "p", museum = "k", large = "gr"
    }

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
    var works: [CollectionWork]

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
    case search(String)
    case all
}

/// Ce qui rattache une œuvre du monde à une exposition, au-delà de ses artistes
/// (outils/monde/liens_expositions.json, les règles du site) : les armures n'ont pas d'auteur.
struct WingRule: @unchecked Sendable {
    var artists: [String]
    /// Seulement les conditions : les artistes de l'exposition ne comptent pas.
    var conditionsOnly: Bool
    private var categories: Set<String>
    private var words, origin: NSRegularExpression?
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
        func pattern(_ key: String) -> NSRegularExpression? {
            (json[key] as? String).flatMap { try? NSRegularExpression(pattern: $0, options: .caseInsensitive) }
        }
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

    func matches(_ w: CollectionWork) -> Bool {
        func found(_ pattern: NSRegularExpression, _ text: String) -> Bool {
            pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
        }
        guard hasConditions, dates(w.year), categories.isEmpty || categories.contains(w.category ?? "Autres objets") else { return false }
        if let origin {
            guard let place = w.origin, found(origin, "\(place) \(w.artist)") else { return false }
        }
        guard let words else { return true }
        return found(words, inTitle ? w.title : "\(w.title) \(w.medium ?? "") \(w.origin ?? "")")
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

/// Les index des collections, calculés une fois (en arrière-plan) : par musée, par
/// catégorie, par siècle, par artiste, et le texte de recherche de chaque œuvre.
struct CollectionIndex: Sendable {
    let collections: WorldCollections
    private let positions: [String: Int]
    private let searchText: [String]
    private let byArtist: [String: [Int]]
    let categories: [(name: String, count: Int)]
    /// Les siècles (rang de `centuryRank`) et leur nombre d'œuvres, du plus ancien.
    let centuries: [(rank: Int, title: String, count: Int)]
    /// Les clés des artistes des collections (sans « Artiste inconnu »), pour les compter
    /// avec ceux des expositions (`ArtistKey`). Calculées une fois : l'accueil les compte à
    /// chaque affichage, et elles sont des dizaines de milliers.
    let artistKeys: Set<String>

    init(_ collections: WorldCollections) {
        self.collections = collections
        var positions: [String: Int] = [:]
        var searchText: [String] = []
        var byArtist: [String: [Int]] = [:]
        var categories: [String: Int] = [:]
        var centuries: [Int: (title: String, count: Int)] = [:]
        searchText.reserveCapacity(collections.works.count)
        let translated = AppLanguage.current != .fr
        // La clé de chaque nom d'artiste, calculée une fois par nom (des dizaines de milliers de
        // noms pour plus de cent mille œuvres).
        var keyOfName: [String: String] = [:]
        for (i, w) in collections.works.enumerated() {
            positions[w.id] = i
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
            byArtist[artist, default: []].append(i)
            categories[w.category ?? "Autres objets", default: 0] += 1
            if let y = w.year {
                let rank = centuryRank(y)
                centuries[rank, default: (centuryLabel(y), 0)].count += 1
            }
        }
        self.positions = positions
        self.searchText = searchText
        self.byArtist = byArtist
        self.categories = categories.map { ($0.key, $0.value) }.sorted { $0.count > $1.count }
        self.centuries = centuries.map { ($0.key, $0.value.title, $0.value.count) }.sorted { $0.rank < $1.rank }
        self.artistKeys = Set(byArtist.keys).subtracting(["", ArtistKey.of("Artiste inconnu")])
    }

    var count: Int { collections.works.count }

    /// Les artistes des collections : leur clé, le nom le plus fréquent et leur nombre d'œuvres.
    var artists: [(key: String, name: String, count: Int)] {
        let unknown = ArtistKey.of("Artiste inconnu")
        return byArtist.compactMap { key, indices in
            guard !key.isEmpty, key != unknown else { return nil }
            var names: [String: Int] = [:]
            for i in indices { names[collections.works[i].artist, default: 0] += 1 }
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
                let works = (byArtist[key] ?? []).map { collections.works[$0] }
                    .filter { flat.contains($0.category ?? "") && rule?.dates($0.year) != false && hangs($0) }
                result += spread(byDate(works), max(4, room / keys.count))
            }
            result = Array(result.prefix(limit))
        }
        if let rule, rule.hasConditions {
            let taken = Set(result.map(\.id))
            result += spread(byDate(collections.works.filter { rule.matches($0) && !taken.contains($0.id) && hangs($0) }), limit - result.count)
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
        byArtist[key]?.first.map { collections.works[$0] }
    }

    func work(_ id: String) -> CollectionWork? {
        positions[id].map { collections.works[$0] }
    }

    /// Les œuvres d'un filtre (au plus `limit`).
    func works(_ filter: CollectionFilter, limit: Int = .max) -> [CollectionWork] {
        let all = collections.works
        var result: [CollectionWork] = []
        func add(_ w: CollectionWork) -> Bool {
            result.append(w)
            return result.count < limit
        }
        switch filter {
        case .all:
            return Array(all.prefix(limit))
        case .museum(let key):
            for w in all where w.museum == key { if !add(w) { break } }
        case .category(let name):
            for w in all where (w.category ?? "Autres objets") == name { if !add(w) { break } }
        case .century(let rank):
            for w in all where w.year.map(centuryRank) == rank { if !add(w) { break } }
        case .artist(let name):
            return (byArtist[ArtistKey.of(name)] ?? []).prefix(limit).map { all[$0] }
        case .search(let query):
            let words = Self.searchWords(query)
            guard !words.isEmpty else { return [] }
            for (i, text) in searchText.enumerated() where words.allSatisfy({ text.contains($0) }) {
                if !add(all[i]) { break }
            }
        }
        return result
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
        case .search(let query):
            // Compter sans copier les œuvres trouvées.
            let words = Self.searchWords(query)
            guard !words.isEmpty else { return 0 }
            return searchText.count(where: { text in words.allSatisfy { text.contains($0) } })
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
        func hang(_ works: [CollectionWork], perArtist: Int) -> [CollectionWork] {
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
            .map { (name: $0.key, filter: CollectionFilter.artist(collections.works[$0.value[0]].artist)) }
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
