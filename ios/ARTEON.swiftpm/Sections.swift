// Les sections d'ARTEON (thèmes, techniques, siècles, musées, expositions) tenues à jour avec les
// œuvres du monde : chacune réunit les œuvres des expositions et toutes celles qui arrivent des musées.
//
// Les mots qui les rangent sont dans `monde/sections.json` (outils/sections.py) : ceux d'un thème se
// cherchent dans le titre et l'origine d'une œuvre, ceux d'une technique dans sa technique. Rien que
// Foundation : ce fichier se teste aussi sous Linux.

import Foundation

/// Un groupe d'œuvres : celles des expositions et celles des musées du monde.
struct LiveGroup: Identifiable, Sendable {
    var id: String
    var title: String
    /// Les œuvres des expositions.
    var works: [WorkKey]
    /// Où trouver les autres, et leur nombre.
    var filter: CollectionFilter?
    var world = 0
    /// Quelques-unes de celles du monde, prises sur toute la liste.
    var samples: [CollectionWork] = []

    var total: Int { works.count + world }
}

/// Des mots et des suites de mots, cherchés tous à la fois dans un texte plié (`folded`).
struct WordTable: Sendable {
    private var found: [UInt64: [Int32]] = [:]
    /// Les débuts des suites de mots.
    private var beginnings: Set<UInt64> = []
    private(set) var isEmpty = true

    private static let seed: UInt64 = 0xCBF2_9CE4_8422_2325
    private static func add(_ byte: UInt8, _ hash: UInt64) -> UInt64 { (hash ^ UInt64(byte)) &* 0x100_0000_01B3 }
    /// « ^or » n'est trouvé qu'au début du texte : sa clé commence autrement.
    private static let start = add(0x5E, seed)

    private static func isWord(_ byte: UInt8) -> Bool {
        byte >= 0x80 || (0x61...0x7A).contains(byte) || (0x30...0x39).contains(byte)
    }

    mutating func add(_ words: String, _ value: Int) {
        let first = words.hasPrefix("^")
        var hash = first ? Self.start : Self.seed
        let parts = words.utf8.split { !Self.isWord($0) }
        guard !parts.isEmpty else { return }
        for (i, part) in parts.enumerated() {
            if i > 0 {
                beginnings.insert(hash)
                hash = Self.add(0x20, hash)
            }
            for byte in part { hash = Self.add(byte, hash) }
        }
        isEmpty = false
        if found[hash]?.contains(Int32(value)) != true { found[hash, default: []].append(Int32(value)) }
    }

    /// Chaque valeur dont un mot est dans le texte (la même peut venir plusieurs fois).
    func forEach(in text: String, _ body: (Int) -> Void) {
        guard !isEmpty else { return }
        // Les suites commencées : au plus quatre, c'est la plus longue.
        var open: [UInt64] = []
        var inside = false
        func close() {
            var kept = 0
            for i in open.indices {
                let hash = open[i]
                for value in found[hash] ?? [] { body(Int(value)) }
                if beginnings.contains(hash) {
                    open[kept] = Self.add(0x20, hash)
                    kept += 1
                }
            }
            open.removeSubrange(kept...)
            inside = false
        }
        var atStart = true
        for byte in text.utf8 {
            guard Self.isWord(byte) else {
                if inside { close() }
                continue
            }
            if !inside {
                inside = true
                open.append(Self.seed)
                if atStart { open.append(Self.start) }
                atStart = false
            }
            for i in open.indices { open[i] = Self.add(byte, open[i]) }
        }
        if inside { close() }
    }
}

/// `monde/sections.json` : les mots des thèmes et des techniques, et les noms des musées.
struct SectionLexicon: Decodable, Sendable {
    struct Technique: Decodable, Sendable {
        var cle: String
        var fr, en, es, de, it, pt: String
        var mots, sauf, categories: [String]

        func name(in language: AppLanguage) -> String {
            switch language {
            case .fr: fr
            case .en: en
            case .es: es
            case .de: de
            case .it: it
            case .pt: pt
            }
        }
    }
    struct Holder: Decodable, Sendable {
        var cles, noms: [String]
    }

    /// `n` : les noms du thème, en français, en anglais et en espagnol ; `m` : les mots à chercher.
    struct Theme: Decodable, Sendable {
        var n, m: [String]
    }

    var themes: [Theme] = []
    var techniques: [Technique] = []
    var musees: [Holder] = []

    init() {}

    static func parse(_ data: Data) -> SectionLexicon? { try? JSONDecoder().decode(SectionLexicon.self, from: data) }
}

/// Les sections du musée embarqué, et de quoi y ranger les œuvres du monde. Fait une fois, à
/// l'ouverture du musée.
struct SectionPlan: Sendable {
    let themes: [WorkGroup]
    /// Les grandes techniques d'abord (leur clé), puis celles des expositions qui n'en sont pas.
    let techniques: [(key: String, group: WorkGroup)]
    let centuries: [WorkGroup]
    let collections: [WorkGroup]
    let exhibitions: [Exhibition]
    /// Ce qui rattache les œuvres du monde aux expositions (`liens_expositions.json`).
    let rules: [String: WingRule]

    let themeWords: WordTable
    private let techniqueWords, techniqueVetoes: WordTable
    /// Les techniques que dit la catégorie d'une œuvre sans technique.
    private let techniqueCategories: [String: [Int]]
    private let holders: [String: [String]]

    init(_ index: MuseumIndex, _ catalogue: Catalogue, lexicon: SectionLexicon, links: Data? = nil,
         language: AppLanguage = .current) {
        themes = index.themes
        centuries = index.centuries
        collections = index.collections
        exhibitions = catalogue.exhibitions

        // Un thème s'écrit en français, en anglais ou en espagnol selon la langue du catalogue : tous
        // les thèmes qui portent ce nom prêtent leurs mots.
        var named: [String: Set<String>] = [:]
        for theme in lexicon.themes {
            for name in theme.n { named[MuseumIndex.themeKey(Self.plain(name)), default: []].formUnion(theme.m) }
        }
        var themeWords = WordTable()
        for (i, group) in themes.enumerated() {
            let name = Self.plain(group.title)
            // Un thème que le fichier ne connaît pas encore se cherche tel quel, s'il est assez long.
            for word in named[MuseumIndex.themeKey(name)] ?? (name.count > 4 ? [name] : []) { themeWords.add(word, i) }
        }
        self.themeWords = themeWords

        var words = WordTable(), vetoes = WordTable()
        var categories: [String: [Int]] = [:]
        for (i, t) in lexicon.techniques.enumerated() {
            for word in t.mots { words.add(word, i) }
            for word in t.sauf { vetoes.add(word, i) }
            for category in t.categories { categories[category, default: []].append(i) }
        }
        (techniqueWords, techniqueVetoes, techniqueCategories) = (words, vetoes, categories)
        var known: [[WorkKey]] = Array(repeating: [], count: lexicon.techniques.count)
        var others: [WorkGroup] = []
        for group in index.techniques {
            let found = Self.techniques(folded(group.title), words, vetoes)
            if found.isEmpty { others.append(group) }
            for i in found { known[i] += group.works }
        }
        techniques = zip(lexicon.techniques, known).map { ($0.cle, WorkGroup(title: $0.name(in: language), works: $1)) }
            + others.map { ("", $0) }

        holders = Dictionary(lexicon.musees.flatMap { h in h.noms.map { (Self.plain($0), h.cles) } }, uniquingKeysWith: { a, _ in a })
        let json = links.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any] ?? [:]
        rules = json.compactMapValues { ($0 as? [String: Any]).map(WingRule.init) }
    }

    /// Les mots d'un nom, séparés par une espace (« trompe-l'œil » → « trompe l oeil »).
    private static func plain(_ name: String) -> String {
        folded(name).split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }

    private static func techniques(_ medium: String, _ words: WordTable, _ vetoes: WordTable) -> Set<Int> {
        var found = Set<Int>()
        words.forEach(in: medium) { found.insert($0) }
        if !found.isEmpty { vetoes.forEach(in: medium) { found.remove($0) } }
        return found
    }

    /// Les rangs des techniques d'une œuvre du monde.
    func techniques(medium: String?, category: String?) -> [Int] {
        if let medium { return Self.techniques(folded(medium), techniqueWords, techniqueVetoes).sorted() }
        return category.flatMap { techniqueCategories[$0] } ?? []
    }

    /// Les clés du musée du monde qui conserve une œuvre des expositions (« Musée du Louvre, Paris »,
    /// « National Gallery of Art, Washington (collection Rosenwald) »).
    func museums(of collection: String) -> [String] {
        holders[Self.plain(collection.components(separatedBy: " (").first ?? collection)] ?? []
    }

    /// « …, Washington (collection Rosenwald) » → « …, Washington ».
    static func name(of collection: String) -> String {
        guard collection.hasSuffix(")"), let open = collection.range(of: " (", options: .backwards) else { return collection }
        return String(collection[..<open.lowerBound])
    }
}

/// Les familles de sections de l'onglet Explorer.
enum SectionKind: Hashable, Sendable { case themes, museums, techniques, centuries }

/// Toutes les sections, prêtes à montrer.
struct Sections: Sendable {
    let themes: [LiveGroup]
    let techniques: [LiveGroup]
    let museums: [LiveGroup]
    /// Du plus ancien siècle au plus récent.
    let centuries: [LiveGroup]
    /// Le nombre d'œuvres du monde rattachées à chaque exposition.
    let exhibitions: [String: Int]

    static let empty = Sections()

    func groups(_ kind: SectionKind) -> [LiveGroup] {
        switch kind {
        case .themes: themes
        case .museums: museums
        case .techniques: techniques
        case .centuries: centuries
        }
    }
    private init() { (themes, techniques, museums, centuries, exhibitions) = ([], [], [], [], [:]) }

    init(_ plan: SectionPlan, _ world: CollectionIndex? = nil) {
        func richest(_ groups: [LiveGroup]) -> [LiveGroup] {
            groups.map { (group: $0, sort: folded($0.title)) }
                .sorted { ($1.group.total, $0.sort) < ($0.group.total, $1.sort) }
                .map(\.group)
        }
        func group(_ id: String, _ title: String, _ works: [WorkKey], _ filter: CollectionFilter, samples: Int = 1) -> LiveGroup {
            let list = world?.works(filter) ?? .empty
            return LiveGroup(id: id, title: title, works: works, filter: list.isEmpty ? nil : filter, world: list.count,
                             samples: works.count >= samples ? [] : Self.spread(list, samples))
        }
        themes = richest(plan.themes.enumerated().map { group($1.id, $1.title, $1.works, .theme($0)) })
        techniques = richest(plan.techniques.enumerated().map { group("\($0)-\($1.key)", $1.group.title, $1.group.works, .technique($0)) }
            .filter { $0.total > 0 })
        exhibitions = world?.related.mapValues(\.count) ?? [:]

        // Les siècles des expositions et ceux des musées, réunis par leur nom.
        var byTitle: [String: LiveGroup] = [:]
        var ranks: [String: Int] = [:]
        for (i, century) in plan.centuries.enumerated() {
            byTitle[century.title] = LiveGroup(id: century.title, title: century.title, works: century.works)
            // Avant l'histoire d'abord ; les autres suivent leur rang.
            ranks[century.title] = century.rank ?? .min + i
        }
        for century in world?.centuries ?? [] {
            var group = byTitle[century.title] ?? LiveGroup(id: century.title, title: century.title, works: [])
            group.filter = .century(century.rank)
            group.world = century.count
            group.samples = Self.spread(world?.works(.century(century.rank)) ?? .empty, 12)
            byTitle[century.title] = group
            ranks[century.title] = century.rank
        }
        centuries = byTitle.values.sorted { (ranks[$0.title] ?? 0) < (ranks[$1.title] ?? 0) }

        // Les musées : ceux des expositions, avec tout ce qu'ils ouvrent, puis les autres.
        var holders: [String: LiveGroup] = [:]
        var taken = Set<String>()
        var museums: [LiveGroup] = []
        for collection in plan.collections {
            let keys = plan.museums(of: collection.title)
            guard let first = keys.first else {
                museums.append(LiveGroup(id: collection.id, title: collection.title, works: collection.works))
                continue
            }
            taken.formUnion(keys)
            // Plusieurs noms (« …, Washington (collection Rosenwald) ») pour un seul musée : le plus fourni.
            if holders[first] == nil {
                holders[first] = group(first, SectionPlan.name(of: collection.title),
                                       collection.works, .museums(keys))
            } else {
                holders[first]?.works += collection.works
            }
        }
        museums += holders.values
        for museum in world?.collections.museums ?? [] where !taken.contains(museum.key) {
            museums.append(group(museum.key, museum.name, [], .museums([museum.key])))
        }
        self.museums = richest(museums)
    }

    /// Des œuvres prises sur toute la liste, à intervalles réguliers.
    static func spread(_ works: WorkList, _ n: Int) -> [CollectionWork] {
        let n = min(n, works.count)
        return (0..<n).map { works[$0 * works.count / n] }
    }
}
