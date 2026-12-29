// Les index du musée, calculés une fois à partir du catalogue : tous les artistes de
// toutes les expositions, la chronologie par siècle, les thèmes, les collections, l'œuvre
// du jour et les questions du jeu. Rien que Foundation : ce fichier se teste aussi sous
// Linux.

import Foundation

// MARK: - Les dates

/// L'année d'une date écrite comme sur un cartel, dans les trois langues du catalogue :
/// « 1888 », « vers 2090 av. J.-C. », « 1615–1705 », « XIIᵉ siècle », « IIIᵉ siècle – 1899 » ;
/// « c. 2090 BC », « 12th century » ; « hacia 2090 a. C. », « siglo XII ». `nil` quand il
/// n'y en a pas.
func yearValue(_ text: String) -> Int? {
    let lower = text.lowercased()
    if lower.contains("milliard") || lower.contains("million") || lower.contains("billion")
        || lower.contains("millones") || lower.contains("millón") {
        return -1_000_000
    }
    let before = lower.contains("av. j.-c") || lower.contains("av. j-c") || lower.contains("avant j")
        || lower.range(of: #"\bb\.? ?c\.?(e\.?)?(\W|$)|\ba\. ?c\.|antes de cristo"#, options: .regularExpression) != nil
    let chars = Array(text)

    // Le premier nombre écrit en chiffres, et sa place.
    var number: Int?
    var numberStart = chars.count
    var k = 0
    while k < chars.count {
        if chars[k].isASCII, chars[k].isNumber {
            var digits = ""
            numberStart = k
            while k < chars.count, chars[k].isASCII, chars[k].isNumber {
                digits.append(chars[k])
                k += 1
            }
            number = Int(digits)
            break
        }
        k += 1
    }

    // Un siècle en anglais (« 12th century », « 3rd–2nd century BC »).
    if let number, number >= 1, number <= 30, lower.contains("centur") {
        let suffix = String(chars[k..<min(k + 2, chars.count)]).lowercased()
        if ["st", "nd", "rd", "th"].contains(suffix) {
            let middle = (number - 1) * 100 + 50
            return before ? -middle : middle
        }
    }

    // Un siècle en chiffres romains (« XIIᵉ », « IXe siècle »), s'il vient avant.
    if let century = romanCentury(in: chars), century.offset < numberStart {
        let middle = (century.value - 1) * 100 + 50
        return before ? -middle : middle
    }
    guard let number else { return nil }
    return before ? -number : number
}

/// Le premier siècle écrit en chiffres romains suivi de « ᵉ » (ou « e », « er »), ou
/// précédé de « siglo » (« siglo XII », en espagnol), et sa place dans le texte.
private func romanCentury(in chars: [Character]) -> (value: Int, offset: Int)? {
    let values: [Character: Int] = ["I": 1, "V": 5, "X": 10, "L": 50, "C": 100]
    var start = 0
    while start < chars.count {
        guard values[chars[start]] != nil, start == 0 || !chars[start - 1].isLetter else {
            start += 1
            continue
        }
        var end = start
        while end < chars.count, values[chars[end]] != nil { end += 1 }
        var total = 0
        var previous = 0
        for c in chars[start..<end].reversed() {
            let v = values[c]!
            total += v < previous ? -v : v
            previous = max(previous, v)
        }
        // En espagnol : « siglo XII », « siglos XV-XVI ».
        let head = String(chars[..<start]).lowercased().trimmingCharacters(in: .whitespaces)
        if head.hasSuffix("siglo") || head.hasSuffix("siglos"),
           end == chars.count || !chars[end].isLetter, total > 0, total <= 30 {
            return (total, start)
        }
        // Le suffixe : « ᵉ », « ᵉʳ », « e », « er » (pour le premier siècle seulement).
        var after = end
        if after < chars.count, chars[after] == "ᵉ" || chars[after] == "e" {
            after += 1
            if after < chars.count, chars[after] == "ʳ" || chars[after] == "r" {
                after = total == 1 ? after + 1 : chars.count + 1
            }
            let ends = after == chars.count || (after < chars.count && !chars[after].isLetter)
            if ends, total > 0, total <= 30 { return (total, start) }
        }
        start = end
    }
    return nil
}

/// « XIXᵉ siècle », « Vᵉ siècle av. J.-C. », « Avant l'histoire » ; « 19th century »,
/// « 5th century BC », « Prehistory » ; « Siglo XIX », « Siglo V a. C. », « Prehistoria »
/// (comme le site, outils/monde/commun.js).
func centuryLabel(_ year: Int, in language: AppLanguage = .current) -> String {
    // Avant l'écriture : un nom pour tous ces siècles, que peu d'œuvres se partagent.
    if year < -4000 { return language.pick("Avant l'histoire", "Prehistory", "Prehistoria") }
    let before = year < 0
    let n = max(before ? (-year - 1) / 100 + 1 : (year - 1) / 100 + 1, 1)
    let roman = romanNumeral(n)
    switch language {
    case .fr:
        return "\(roman)\(n == 1 ? "ᵉʳ" : "ᵉ") siècle" + (before ? " av. J.-C." : "")
    case .en:
        let suffix = (11...13).contains(n % 100) ? "th" : [1: "st", 2: "nd", 3: "rd"][n % 10] ?? "th"
        return "\(n)\(suffix) century" + (before ? " BC" : "")
    case .es:
        return "Siglo \(roman)" + (before ? " a. C." : "")
    case .de:
        return "\(n). Jahrhundert" + (before ? " v. Chr." : "")
    case .it:
        return "\(roman) secolo" + (before ? " a.C." : "")
    case .pt:
        return "Século \(roman)" + (before ? " a.C." : "")
    }
}

func romanNumeral(_ n: Int) -> String {
    let table: [(Int, String)] = [
        (1000, "M"), (900, "CM"), (500, "D"), (400, "CD"), (100, "C"), (90, "XC"),
        (50, "L"), (40, "XL"), (10, "X"), (9, "IX"), (5, "V"), (4, "IV"), (1, "I"),
    ]
    var n = n
    var out = ""
    for (value, letters) in table {
        while n >= value {
            out += letters
            n -= value
        }
    }
    return out
}

/// Le rang d'un siècle pour le tri (`centuryLabel` d'une année).
func centuryRank(_ year: Int) -> Int {
    if year < -4000 { return Int.min / 2 }
    return year < 0 ? -((-year - 1) / 100 + 1) : (year - 1) / 100 + 1
}

// MARK: - Les index

/// Un artiste et toutes ses œuvres, dans toutes les expositions.
struct ArtistEntry: Identifiable, Hashable, Sendable {
    var name: String
    var life: String
    var style: String
    var biography: String
    var works: [WorkKey]
    var exhibitions: [String]
    /// Les années de ses œuvres (pour trouver ses contemporains).
    var years: [Int] = []

    var id: String { name }

    /// La lettre de l'index (« É » → « E »).
    var initial: String {
        let first = folded(displayArtist(name)).first.map(String.init)?.uppercased() ?? "#"
        return first.first?.isLetter == true ? first : "#"
    }
}

/// Un groupe d'œuvres sous un titre (un siècle, un thème, une collection).
struct WorkGroup: Identifiable, Hashable, Sendable {
    var title: String
    var works: [WorkKey]
    /// Pour un siècle : son rang (`centuryRank`).
    var rank: Int?

    var id: String { title }
}

/// Les index du musée, calculés une fois pour toutes.
struct MuseumIndex: Sendable {
    let artists: [ArtistEntry]
    let centuries: [WorkGroup]
    let undated: [WorkKey]
    let themes: [WorkGroup]
    let collections: [WorkGroup]
    let techniques: [WorkGroup]
    let buildings: [Building]
    let countries: [CountryGroup]
    let wings: [Wing]
    /// Les clés (`ArtistKey`) des artistes des expositions, pour les compter avec ceux des
    /// collections du monde (l'accueil).
    let artistKeys: Set<String>
    /// La place de chaque artiste par son nom, et son nom et son style pliés pour la recherche.
    private let artistPlaces: [String: Int]
    private let artistSearch: [String]

    init(_ catalogue: Catalogue) {
        // Les places des œuvres et les textes de recherche du catalogue, calculés ici, en
        // arrière-plan, plutôt qu'à la première demande de l'affichage.
        catalogue.prepareLookup()
        // Les noms traduits des artistes (notices et cartels), pour tout l'affichage.
        var labels: [String: String] = [:]
        for ex in catalogue.exhibitions {
            for a in ex.artists { if let label = a.nameLabel { labels[a.name] = label } }
            for w in ex.works { if let label = w.artistLabel { labels[w.artist] = label } }
        }
        ArtistNames.learn(labels)
        // Les artistes : ceux des notices et ceux des cartels.
        var byName: [String: ArtistEntry] = [:]
        var order: [String] = []
        for ex in catalogue.exhibitions {
            for a in ex.artists {
                if var entry = byName[a.name] {
                    if entry.biography.count < a.biography.count {
                        entry.biography = a.biography
                        entry.life = a.life.isEmpty ? entry.life : a.life
                        entry.style = a.style.isEmpty ? entry.style : a.style
                    }
                    byName[a.name] = entry
                } else {
                    byName[a.name] = ArtistEntry(
                        name: a.name, life: a.life, style: a.style, biography: a.biography,
                        works: [], exhibitions: []
                    )
                    order.append(a.name)
                }
            }
            for w in ex.works where !w.artist.isEmpty {
                if byName[w.artist] == nil {
                    byName[w.artist] = ArtistEntry(
                        name: w.artist, life: "", style: "", biography: "", works: [], exhibitions: []
                    )
                    order.append(w.artist)
                }
                byName[w.artist]!.works.append(ex.key(w))
                if let y = yearValue(w.year) { byName[w.artist]!.years.append(y) }
                if !byName[w.artist]!.exhibitions.contains(ex.slug) {
                    byName[w.artist]!.exhibitions.append(ex.slug)
                }
            }
        }
        // Les noms pliés une fois chacun, pas à chaque comparaison du tri.
        artists = order.compactMap { byName[$0] }
            .filter { !$0.works.isEmpty }
            .map { (key: folded(displayArtist($0.name)), entry: $0) }
            .sorted { $0.key.compare($1.key) == .orderedAscending }
            .map(\.entry)
        artistKeys = Set(artists.map { ArtistKey.of($0.name) })
        artistPlaces = Dictionary(artists.enumerated().map { ($1.name, $0) }, uniquingKeysWith: { first, _ in first })
        // Le nom affiché et le nom français : on trouve « Caravaggio » comme « Le Caravage ».
        artistSearch = artists.map { a in
            let label = displayArtist(a.name)
            return folded(label == a.name ? "\(a.name) \(a.style)" : "\(label) \(a.name) \(a.style)")
        }

        // La chronologie.
        var dated: [(year: Int, key: WorkKey)] = []
        var undated: [WorkKey] = []
        for (ex, w) in catalogue.allWorks {
            if let y = yearValue(w.year) {
                dated.append((y, ex.key(w)))
            } else {
                undated.append(ex.key(w))
            }
        }
        dated.sort { $0.year < $1.year }
        var centuries: [WorkGroup] = []
        var lastRank: Int?
        for (year, key) in dated {
            let rank = centuryRank(year)
            if rank != lastRank {
                centuries.append(WorkGroup(title: centuryLabel(year), works: [], rank: rank))
                lastRank = rank
            }
            centuries[centuries.count - 1].works.append(key)
        }
        self.centuries = centuries
        self.undated = undated

        themes = Self.groups(catalogue, key: Self.themeKey) { $0.notice.themes }
        collections = Self.groups(catalogue) { w in
            w.collection.isEmpty ? [] : [w.collection]
        }
        techniques = Self.groups(catalogue) { w in
            let t = Self.material(w.technique)
            return t.isEmpty ? [] : [t]
        }
        buildings = Self.buildings(catalogue)
        countries = Self.countries(buildings)
        wings = Self.wings(catalogue)
    }

    /// « femme » et « femmes », « cheval » et « chevaux », « woman » et « women » : un seul thème.
    static func themeKey(_ theme: String) -> String {
        let name = folded(theme)
        // « Les Lumières » ne sont pas la lumière, ni « Paris » un pari.
        guard name.count > 3, !name.hasSuffix("ss"), !["lumieres", "paris"].contains(name) else { return name }
        let endings: KeyValuePairs = ["women": "woman", "horsemen": "horseman", "eaux": "eau", "aux": "al", "ales": "al"]
        for (many, one) in endings where name.hasSuffix(many) {
            return name.dropLast(many.count) + one
        }
        return name.hasSuffix("s") ? String(name.dropLast()) : name
    }

    /// Les groupes d'œuvres qui partagent une valeur, les plus fournis d'abord ; un groupe porte le
    /// nom le plus employé.
    private static func groups(_ catalogue: Catalogue, key: (String) -> String = folded, _ values: (Work) -> [String]) -> [WorkGroup] {
        var map: [String: [WorkKey]] = [:]
        // Les œuvres déjà rangées dans chaque groupe (un ensemble : pas de recherche dans la liste).
        var members: [String: Set<WorkKey>] = [:]
        var names: [String: [String: Int]] = [:]
        for (ex, w) in catalogue.allWorks {
            for value in values(w) {
                let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !clean.isEmpty else { continue }
                let id = key(clean)
                names[id, default: [:]][clean, default: 0] += 1
                let work = ex.key(w)
                if members[id, default: []].insert(work).inserted {
                    map[id, default: []].append(work)
                }
            }
        }
        // Les titres pliés une fois chacun, pas à chaque comparaison du tri.
        let sortable: [(group: WorkGroup, sort: String)] = map.map { id, works in
            let group = WorkGroup(title: names[id]?.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? id, works: works)
            return (group, folded(group.title))
        }
        return sortable
            .sorted { a, b in
                a.group.works.count != b.group.works.count
                    ? a.group.works.count > b.group.works.count
                    : a.sort < b.sort
            }
            .map(\.group)
    }

    /// « Huile sur toile, 73 × 92 cm » → « Huile sur toile ».
    static func material(_ technique: String) -> String {
        var t = technique
        if let i = t.firstIndex(where: { $0 == "," || $0 == ";" || $0 == "(" }) {
            t = String(t[..<i])
        }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        // Pas de mesures seules (« 73 × 92 cm »).
        if t.first?.isNumber == true { return "" }
        guard let first = t.first else { return "" }
        return first.uppercased() + t.dropFirst()
    }

    /// Le thème d'une œuvre, sous le nom de son groupe (« femme » → « femmes »).
    func theme(named name: String) -> WorkGroup? {
        let key = Self.themeKey(name)
        return themes.first { Self.themeKey($0.title) == key }
    }

    func artist(named name: String) -> ArtistEntry? {
        artistPlaces[name].map { artists[$0] }
    }

    /// Les artistes dont le nom contient la recherche.
    func searchArtists(_ query: String) -> [ArtistEntry] {
        let q = folded(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !q.isEmpty else { return [] }
        return artists.indices.filter { artistSearch[$0].contains(q) }.map { artists[$0] }
    }
}

extension Catalogue {
    /// L'œuvre du jour : la même toute la journée, une autre le lendemain.
    func workOfTheDay(_ date: Date = Date(), calendar: Calendar = .current) -> (Exhibition, Work)? {
        // (Sans faire la liste de toutes les œuvres : l'accueil la demande à chaque affichage.)
        let count = exhibitions.reduce(0) { total, ex in total + ex.works.count(where: { $0.kind == .painting }) }
        guard count > 0 else { return nil }
        let day = calendar.ordinality(of: .day, in: .era, for: date) ?? 0
        // Un pas premier avec le nombre d'œuvres : on fait le tour sans répétition.
        let index = (day &* 7919) % count
        var remaining = (index + count) % count
        for ex in exhibitions {
            for w in ex.works where w.kind == .painting {
                if remaining == 0 { return (ex, w) }
                remaining -= 1
            }
        }
        return nil
    }

    /// Les autres œuvres d'un artiste, ailleurs dans le musée.
    func works(by artist: String, except key: WorkKey? = nil) -> [(Exhibition, Work)] {
        guard !artist.isEmpty else { return [] }
        return exhibitions.flatMap { ex in
            ex.works.filter { $0.artist == artist && ex.key($0) != key }.map { (ex, $0) }
        }
    }

    /// Les œuvres de ces clés, dans leur ordre.
    func works(_ keys: [WorkKey]) -> [(WorkKey, Exhibition, Work)] {
        keys.compactMap { key in work(key).map { (key, $0.0, $0.1) } }
    }
}

// MARK: - Les bâtiments

/// Un vrai musée reproduit dans ARTEON, et les expositions qu'il abrite.
struct Building: Identifiable, Hashable, Sendable {
    var museum: Museum
    var exhibitions: [String]

    var id: String { museum.name }

    /// Le pays : la dernière partie de la ville (« Paris, France » → « France »).
    var country: String { Building.country(of: museum.city) }

    static func country(of city: String) -> String {
        var text = city
        while let open = text.firstIndex(of: "("), let close = text[open...].firstIndex(of: ")") {
            text.removeSubrange(open...close)
        }
        let last = text.split(separator: ",").last.map(String.init) ?? text
        let trimmed = last.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? L("Ailleurs", "Elsewhere", "Otros lugares") : trimmed
    }
}

/// Les musées d'un pays.
struct CountryGroup: Identifiable, Hashable, Sendable {
    var name: String
    var buildings: [Building]

    var id: String { name }
}

/// Une aile du Grand Musée ARTEON : les expositions d'une époque.
struct Wing: Identifiable, Hashable, Sendable {
    var title: String
    var subtitle: String
    var exhibitions: [String]

    var id: String { title }
}

extension MuseumIndex {
    /// Les ailes du Grand Musée ARTEON, le bâtiment imaginaire qui réunit toutes les
    /// expositions, de la plus ancienne à la plus récente (l'année médiane de leurs œuvres).
    static func wings(_ catalogue: Catalogue) -> [Wing] {
        let plan: [(title: String, subtitle: String, until: Int)] = [
            (L("L'aile des origines", "The Wing of Origins", "El ala de los orígenes"),
             L("De la Terre aux premiers empires", "From the Earth to the first empires", "De la Tierra a los primeros imperios"), 500),
            (L("L'aile des cathédrales", "The Wing of Cathedrals", "El ala de las catedrales"),
             L("Byzance, l'Islam, le Moyen Âge, l'Asie", "Byzantium, Islam, the Middle Ages, Asia", "Bizancio, el islam, la Edad Media, Asia"), 1400),
            (L("L'aile des palais", "The Wing of Palaces", "El ala de los palacios"),
             L("Renaissance et Baroque", "Renaissance and Baroque", "Renacimiento y Barroco"), 1700),
            (L("L'aile des salons", "The Wing of Salons", "El ala de los salones"),
             L("Des Lumières au romantisme", "From the Enlightenment to Romanticism", "De la Ilustración al Romanticismo"), 1850),
            (L("L'aile de la lumière", "The Wing of Light", "El ala de la luz"),
             L("La seconde moitié du XIXᵉ siècle", "The second half of the 19th century", "La segunda mitad del siglo XIX"), 1900),
            (L("L'aile moderne", "The Modern Wing", "El ala moderna"),
             L("Le XXᵉ siècle et aujourd'hui", "The 20th century and today", "El siglo XX y la actualidad"), Int.max),
        ]
        let dated = catalogue.exhibitions.map { ex -> (String, Int) in
            let years = ex.works.compactMap { yearValue($0.year) }.sorted()
            return (ex.slug, years.isEmpty ? 1900 : years[years.count / 2])
        }.sorted { $0.1 < $1.1 }
        var wings = plan.map { Wing(title: $0.title, subtitle: $0.subtitle, exhibitions: []) }
        for (slug, year) in dated {
            let i = plan.firstIndex { year < $0.until } ?? plan.count - 1
            wings[i].exhibitions.append(slug)
        }
        return wings.filter { !$0.exhibitions.isEmpty }
    }

    /// Les vrais musées reproduits, un par nom, dans l'ordre des expositions.
    static func buildings(_ catalogue: Catalogue) -> [Building] {
        var result: [Building] = []
        for ex in catalogue.exhibitions {
            guard let museum = ex.museum, !museum.name.isEmpty else { continue }
            if let i = result.firstIndex(where: { $0.museum.name == museum.name }) {
                result[i].exhibitions.append(ex.slug)
            } else {
                result.append(Building(museum: museum, exhibitions: [ex.slug]))
            }
        }
        return result
    }

    /// Les musées par pays, les pays les plus représentés d'abord.
    static func countries(_ buildings: [Building]) -> [CountryGroup] {
        var groups: [CountryGroup] = []
        for b in buildings {
            if let i = groups.firstIndex(where: { $0.name == b.country }) {
                groups[i].buildings.append(b)
            } else {
                groups.append(CountryGroup(name: b.country, buildings: [b]))
            }
        }
        return groups.sorted {
            $0.buildings.count != $1.buildings.count
                ? $0.buildings.count > $1.buildings.count
                : folded($0.name) < folded($1.name)
        }
    }

    func building(named name: String) -> Building? {
        buildings.first { $0.museum.name == name }
    }
}

// MARK: - Le jeu : « Qui l'a fait ? »

struct QuizQuestion: Hashable, Sendable {
    /// Une œuvre des expositions, ou une œuvre des musées du monde.
    enum Subject: Hashable, Sendable {
        case shown(WorkKey)
        case world(CollectionWork)
    }

    var work: Subject
    var answer: String
    var choices: [String]
}

enum Quiz {
    /// Une question : une œuvre et quatre artistes, dont le bon. Seules comptent les
    /// œuvres d'artistes nommés (pas « Atelier anonyme »). Une fois sur deux, l'œuvre vient des
    /// musées du monde : le jeu grandit avec elles.
    static func question(
        from catalogue: Catalogue,
        index: MuseumIndex,
        world: CollectionIndex? = nil,
        using rng: inout some RandomNumberGenerator
    ) -> QuizQuestion? {
        let artists = index.artists.map(\.name).filter(isNamed)
        guard artists.count >= 4 else { return nil }
        let works = catalogue.allWorks.filter { isNamed($0.1.artist) }
        guard let (ex, shown) = works.randomElement(using: &rng) else { return nil }
        var subject = QuizQuestion.Subject.shown(ex.key(shown))
        var (answer, date) = (shown.artist, yearValue(shown.year))
        // L'artiste d'abord, l'œuvre ensuite : les plus représentés ne prennent pas toute la place.
        if let world, Bool.random(using: &rng),
           let artist = artists.filter({ world.count(.artist($0)) > 0 }).randomElement(using: &rng),
           let work = world.works(.artist(artist)).randomElement(using: &rng) {
            (subject, answer, date) = (.world(work), artist, work.year)
        }
        var choices = [answer]
        // Des artistes de la même époque, de préférence : la question est moins facile.
        let near = index.artists.filter { entry in
            guard isNamed(entry.name), entry.name != answer else { return false }
            guard let date else { return true }
            return entry.years.contains { abs($0 - date) < 120 }
        }.map(\.name)
        var pool = (near.count >= 3 ? near : artists.filter { $0 != answer }).shuffled(using: &rng)
        while choices.count < 4, let next = pool.popLast() {
            if !choices.contains(next) { choices.append(next) }
        }
        guard choices.count == 4 else { return nil }
        return QuizQuestion(work: subject, answer: answer, choices: choices.shuffled(using: &rng))
    }

    /// Un artiste nommé, pas un atelier ni une culture.
    static func isNamed(_ name: String) -> Bool {
        let f = folded(name)
        let generic = ["anonyme", "atelier", "ateliers", "epoque", "dynastie", "empire", "royaume",
                       "manufacture", "fours", "tradition", "style", "moines", "scriptorium", "faiencerie",
                       "maison ", "mines", "gisement", "formation", "falaises", "recifs", "forets", "coulees",
                       "massif", "schistes", "orfevres", "tisserands", "couturieres", "armuriers", "peintres-",
                       "enlumineurs", "tapissiers", "mosaistes", "ceramistes", "studios",
                       // Les mêmes, dans les catalogues anglais et espagnol.
                       "anonymous", "workshop", "period", "dynasty", "kingdom", "kilns", "monks", "pottery",
                       "deposit", "cliffs", "reefs", "forests", "lava flows", "goldsmiths", "weavers",
                       "seamstresses", "armourers", "armorers", "illuminators", "tapestry", "mosaicists",
                       "ceramists", "anonimo", "taller", "epoca", "dinastia", "imperio", "reino ", "hornos",
                       "tradicion", "estilo", "monjes", "yacimiento", "acantilados", "arrecifes", "bosques",
                       "coladas", "macizo", "esquistos", "orfebres", "tejedores", "costureras", "armeros",
                       "iluminadores", "tapiceros", "mosaistas", "ceramistas", "estudios"]
        if generic.contains(where: { f.contains($0) }) { return false }
        // Une culture ou un lieu (« Japon, époque d'Edo », « Inde du Sud »).
        return !name.contains(",") && name.split(separator: " ").count >= 2
    }
}

/// Un générateur de nombres pseudo-aléatoires reproductible (tests, tirages du jour).
struct SplitMix64: RandomNumberGenerator, Sendable {
    var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

// MARK: - L'audioguide

extension Work {
    /// Le texte que lit l'audioguide : le cartel, puis la notice.
    /// Ce que dit la voix pendant une visite commentée : le cartel, la note et l'anecdote (celle-ci n'est
    /// pas encore traduite en allemand, italien et portugais, où elle est en anglais).
    func spokenLabel(in language: AppLanguage = .current) -> String {
        let anecdote = [.fr, .en, .es].contains(language) ? notice.anecdote : ""
        return [title, artistName, year, note, anecdote].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    func spokenText(in exhibition: Exhibition, language: AppLanguage = .current) -> String {
        var parts = ["\(title)."]
        if !artist.isEmpty { parts.append("\(artist).") }
        if !year.isEmpty { parts.append("\(year).") }
        if !note.isEmpty { parts.append(note) }
        for section in notice.sections(in: language) {
            parts.append("\(section.title). \(section.text)")
        }
        if !notice.details.isEmpty {
            parts.append(language.pick("À regarder de près. ", "Look closely. ", "Para mirar de cerca. ")
                + notice.details.joined(separator: " "))
        }
        if !notice.anecdote.isEmpty {
            parts.append(language.pick("Le saviez-vous ? ", "Did you know? ", "¿Sabía que…? ") + notice.anecdote)
        }
        return parts.joined(separator: "\n")
    }
}
