// La moisson : l'application récupère elle-même, chez les musées, toutes les œuvres libres de
// leurs collections ouvertes (des centaines de milliers), sans serveur entre les deux.
//
// Le moteur est générique : chaque musée est décrit dans `monde/moisson.json`
// (outils/monde/moisson.json) ; un musée de plus = une entrée, sans code. Les pages sont
// demandées l'une après l'autre, chaque œuvre est écrite aussitôt sur l'appareil (une ligne
// par œuvre), et l'endroit atteint est noté : une moisson interrompue (application quittée,
// réseau coupé) reprend où elle en était. Finie, elle est refaite au bout d'un mois, l'ancienne
// restant en place jusqu'à ce que la nouvelle soit complète.
//
// Rien que Foundation : ce fichier se teste aussi sous Linux.

import Foundation

// MARK: - La description des musées

/// Un musée à moissonner (une entrée de `moisson.json`).
struct HarvestMuseum: Sendable {
    var key: String
    var name: String
    var city: String
    /// La latitude et la longitude de sa ville.
    var place: [Double]?
    var site: String
    var color: String
    var licence: String
    /// Les adresses à parcourir ({n}, {offset}, {page} et {apres} restent à remplir).
    var lots: [String]
    /// Les œuvres par page ; `nil` : une seule page par lot.
    var perPage: Int?
    /// Le champ dont la dernière valeur donne la page suivante ({apres}).
    var cursor: String?
    var list: String?
    var headers: [String: String]
    var fields: [String: String]
    var required: [String]
    var equals: [String: String]
    var artistCut: String?
    /// Le musée écrit « Goya, Francisco, 1746-1828. » : à remettre dans l'ordre.
    var artistReversed: Bool
    var types: [String: String]
    var thumbnail: String
    var thumbnailSwap: [String]
    var large: String?
    var largeSwap: [String]
    var link: String?
    var pause: Double
    var timeout: Double
    var version: Int
    /// Le nombre de jours après lequel ses œuvres sont relues (90 sans précision).
    var days: Double?
    /// Les chemins des champs, découpés une fois pour toutes.
    private var paths: [(name: String, choices: [[[PathStep]]])] = []
    /// L'adresse où est écrite l'empreinte de chaque liste : une liste qui n'a pas changé n'est
    /// pas retéléchargée.
    var summary: String?
    var record: Record?

    /// Le détail d'une œuvre, demandé au musée quand on l'ouvre.
    struct Record: Sendable {
        var address: String
        var root: String?
        var fields: [String: String]
        var large: String
    }

    /// Le serveur interrogé : deux musées sur le même serveur passent l'un après l'autre.
    var host: String {
        guard let first = lots.first, let start = first.range(of: "://") else { return key }
        return String(first[start.upperBound...].prefix { $0 != "/" })
    }

    init?(_ json: [String: Any]) {
        guard let key = json["cle"] as? String, let templates = json["lots"] as? [String] else { return nil }
        func text(_ name: String) -> String { json[name] as? String ?? "" }
        func number(_ name: String) -> Double? { (json[name] as? Double) ?? (json[name] as? Int).map(Double.init) }
        self.key = key
        name = json["nom"] as? String ?? key
        (city, site, color, licence) = (text("ville"), text("site"), text("couleur"), text("licence"))
        place = (json["lieu"] as? [Any])?.compactMap { ($0 as? Double) ?? ($0 as? Int).map(Double.init) }
        let values = json["valeurs"] as? [String] ?? [""]
        let query = json["requete"] as? String ?? ""
        lots = templates.flatMap { template in
            (template + query).contains("{v}")
                ? values.map { Self.fill(template, query, $0) }
                : [Self.fill(template, query, "")]
        }
        perPage = json["par_page"] as? Int
        cursor = json["curseur"] as? String
        list = json["liste"] as? String
        headers = json["entetes"] as? [String: String] ?? [:]
        fields = json["champs"] as? [String: String] ?? [:]
        required = json["exige"] as? [String] ?? []
        equals = json["egal"] as? [String: String] ?? [:]
        artistCut = json["artiste_jusqua"] as? String
        artistReversed = json["artiste_inverse"] as? Bool ?? false
        types = json["types"] as? [String: String] ?? [:]
        thumbnail = text("vignette")
        thumbnailSwap = json["vignette_remplace"] as? [String] ?? []
        large = json["grande"] as? String
        largeSwap = json["grande_remplace"] as? [String] ?? []
        link = json["lien"] as? String
        pause = number("pause") ?? 1
        timeout = number("delai") ?? 30
        version = json["version"] as? Int ?? 1
        days = number("jours")
        summary = json["etat"] as? String
        paths = fields.map { ($0.key, Self.choices($0.value)) }
        if let r = json["fiche"] as? [String: Any], let address = r["adresse"] as? String {
            record = Record(address: address, root: r["racine"] as? String,
                            fields: r["champs"] as? [String: String] ?? [:], large: r["grande"] as? String ?? "")
        }
    }

    private static func fill(_ template: String, _ query: String, _ value: String) -> String {
        let sparql = LiveWorks.encode(query.replacingOccurrences(of: "{v}", with: value))
        return template.replacingOccurrences(of: "{v}", with: value)
            .replacingOccurrences(of: "{sparql}", with: sparql)
            .replacingOccurrences(of: "[", with: "%5B").replacingOccurrences(of: "]", with: "%5D")
    }
}

/// `moisson.json` en entier : les musées et les règles de catégories.
struct HarvestPlan: Sendable {
    var museums: [HarvestMuseum]
    var categories: CategoryRules

    static func parse(_ data: Data) -> HarvestPlan? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (json["format"] as? Int ?? 1) <= 1,
              let list = json["musees"] as? [[String: Any]] else { return nil }
        return HarvestPlan(museums: list.compactMap(HarvestMuseum.init), categories: CategoryRules(json))
    }

    func museum(_ key: String) -> HarvestMuseum? { museums.first { $0.key == key } }
}

/// Les catégories (outils/categories.py) : la grande, d'après ce que dit le musée, puis une
/// plus fine quand le titre, la technique et l'origine le permettent.
struct CategoryRules: @unchecked Sendable {
    // NSRegularExpression ne change plus une fois faite : plusieurs tâches la lisent ensemble.
    private struct Rule {
        var name: String
        var from: Set<String>
        var title, technique, origin: NSRegularExpression?
    }

    private let broad: [(name: String, pattern: NSRegularExpression)]
    private let fine: [Rule]
    /// Pour chaque grande catégorie, tous les motifs de ses règles fines en un seul : la plupart des titres n'en
    /// contiennent aucun, et une recherche suffit.
    private let anyTitle, anyTechnique: [String: NSRegularExpression]
    /// Ce qu'on a déjà répondu à un type ou à une technique : les mêmes reviennent sans cesse.
    private final class Memory: @unchecked Sendable {
        private let lock = NSLock()
        private var known: [String: Substring?] = [:]
        func value(_ key: String, _ find: () -> String?) -> String? {
            lock.lock()
            if let known = known[key] { lock.unlock(); return known.map(String.init) }
            lock.unlock()
            let found = find()
            lock.lock()
            if known.count > 30_000 { known.removeAll(keepingCapacity: true) }
            known[key] = .some(found.map { $0[...] })
            lock.unlock()
            return found
        }
    }
    private let memory = Memory()
    static let other = "Autres objets"

    var isEmpty: Bool { broad.isEmpty }

    init(_ json: [String: Any]) {
        func pattern(_ value: Any?) -> NSRegularExpression? {
            (value as? String).flatMap { try? NSRegularExpression(pattern: $0) }
        }
        broad = (json["categories"] as? [[String]] ?? []).compactMap { rule in
            guard rule.count == 2, let p = pattern(rule[1]) else { return nil }
            return (rule[0], p)
        }
        fine = (json["affinage"] as? [[Any]] ?? []).compactMap { rule in
            guard rule.count == 5, let name = rule[0] as? String, let from = rule[1] as? [String] else { return nil }
            return Rule(name: name, from: Set(from), title: pattern(rule[2]), technique: pattern(rule[3]), origin: pattern(rule[4]))
        }
        func any(_ part: KeyPath<Rule, NSRegularExpression?>, _ rules: [Rule]) -> [String: NSRegularExpression] {
            var all: [String: NSRegularExpression] = [:]
            for base in Set(rules.flatMap(\.from)) {
                let patterns = rules.filter { $0.from.contains(base) }.compactMap { $0[keyPath: part]?.pattern }
                if !patterns.isEmpty { all[base] = try? NSRegularExpression(pattern: patterns.map { "(?:\($0))" }.joined(separator: "|")) }
            }
            return all
        }
        (anyTitle, anyTechnique) = (any(\.title, fine), any(\.technique, fine))
    }

    func category(type: String, technique: String, title: String, origin: String) -> String {
        func matches(_ pattern: NSRegularExpression?, _ text: String) -> Bool {
            guard let pattern, !text.isEmpty else { return false }
            return pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
        }
        let (type, technique, title, origin) = (type.lowercased(), technique.lowercased(), title.lowercased(), origin.lowercased())
        // Le type d'abord (« Print »), la technique seulement s'il ne dit rien (« ink on paper »).
        func large(_ text: String) -> String? {
            text.isEmpty ? nil : memory.value(text) { broad.first { matches($0.pattern, text) }?.name }
        }
        let base = large(type) ?? large(technique) ?? Self.other
        let titled = matches(anyTitle[base], title)
        let made = !technique.isEmpty && memory.value("\(base)\n\(technique)") { matches(anyTechnique[base], technique) ? "oui" : nil } != nil
        guard titled || made else { return base }
        for rule in fine where rule.from.contains(base) {
            if rule.origin != nil, !matches(rule.origin, origin) { continue }
            if titled && matches(rule.title, title) || made && matches(rule.technique, technique) { return rule.name }
        }
        return base
    }
}

// MARK: - Une page de résultats

extension HarvestMuseum {
    /// Une page lue : ses œuvres libres, le nombre de fiches reçues (libres ou non) et la
    /// dernière valeur du curseur.
    struct Page: Sendable {
        var works: [CollectionWork]
        var received: Int
        var last: String
    }

    /// Les œuvres d'une réponse ; `nil` si ce n'est pas une réponse du musée.
    func page(_ data: Data, _ rules: CategoryRules) -> Page? {
        guard let json = try? JSONSerialization.jsonObject(with: data) else { return nil }
        let body: Any? = if let list { LiveWorks.path(json, list) } else { json }
        guard let records = body as? [Any] else { return nil }
        let last = cursor.flatMap { c in records.last.map { value($0, c) } } ?? ""
        return Page(works: records.compactMap { work($0, rules) }, received: records.count, last: last)
    }

    /// Un pas dans une fiche : une clé, et le rang qu'elle dit dans une liste.
    private struct PathStep: Sendable {
        var key: String
        var index: Int?
    }

    private static func choices(_ spec: String) -> [[[PathStep]]] {
        spec.split(separator: "|").map { choice in
            choice.split(separator: "+").map { path in path.split(separator: ".").map { PathStep(key: String($0), index: Int($0)) } }
        }
    }

    private static func read(_ record: Any, _ choices: [[[PathStep]]]) -> String {
        for choice in choices {
            var whole = ""
            for path in choice {
                var value: Any? = record
                for step in path {
                    if let i = step.index, let list = value as? [Any] { value = list.indices.contains(i) ? list[i] : nil } else {
                        value = (value as? [String: Any])?[step.key]
                    }
                }
                let text = LiveWorks.text(value)
                if !text.isEmpty { whole = whole.isEmpty ? text : whole + " " + text }
            }
            if !whole.isEmpty { return whole }
        }
        return ""
    }

    /// La valeur d'un champ : « a.0.b » ; « a|b », b si a est vide ; « a+b », les deux.
    static func read(_ record: Any, _ spec: String) -> String {
        for choice in spec.split(separator: "|") {
            let parts = choice.split(separator: "+").map { LiveWorks.text(LiveWorks.path(record, String($0))) }
            let text = parts.filter { !$0.isEmpty }.joined(separator: " ")
            if !text.isEmpty { return text }
        }
        return ""
    }

    private func value(_ record: Any, _ field: String) -> String {
        fields[field].map { Self.read(record, $0) } ?? ""
    }

    /// Une année : un nombre (négatif avant notre ère), une date ISO, ou ce que dit le cartel.
    static func year(_ text: String) -> Int? {
        var y = Int(text) ?? yearValue(text)
        // « 1 April 1830 » : le premier nombre est le jour.
        if let day = y, (1...31).contains(day), let year = LiveWorks.years(text).first { y = year }
        guard let y, y != 0, y < 2100 else { return nil }
        return y
    }

    /// L'œuvre d'une fiche ; `nil` si elle n'est pas libre, ou sans image.
    func work(_ record: Any, _ rules: CategoryRules) -> CollectionWork? {
        var values: [String: String] = [:]
        for (name, choices) in paths { values[name] = Self.read(record, choices) }
        func v(_ name: String) -> String { values[name] ?? "" }
        guard !v("id").isEmpty, required.allSatisfy({ !v($0).isEmpty && v($0) != "false" }),
              equals.allSatisfy({ v($0.key) == $0.value }) else { return nil }
        var artist = LiveWorks.withoutTags(v("artiste"))
        if let artistCut, let cut = artist.range(of: artistCut) { artist = String(artist[..<cut.lowerBound]) }
        artist = Self.withoutRole(artist)
        if artistReversed { artist = Self.ordered(artist) }
        // « Unknown Florentine » n'est pas un artiste ; son origine sert si la fiche n'en dit pas.
        let unknownFrom = Self.unknown(artist)
        if unknownFrom != nil { artist = "" }
        let origin = v("origine").isEmpty ? unknownFrom ?? "" : v("origine")
        var (birth, death) = (LiveWorks.year(v("ne")), LiveWorks.year(v("mort")))
        if birth == nil, death == nil { (birth, death) = LiveWorks.life(v("vie")) }
        let year = Self.year(v("annee")) ?? Self.year(v("date"))
        let end = Self.year(v("fin")) ?? year
        guard LiveWorks.isFree(date: v("date"), end: end, death: death, birth: birth) else { return nil }
        let type = v("type").lowercased()
        let known = types.filter { type.contains($0.key) }.map(\.value).joined(separator: " ")
        let title = LiveWorks.withoutTags(v("titre"))
        var thumb = LiveWorks.fill(thumbnail, values)
        thumb = Self.swapped(thumb, thumbnailSwap)
        let full = large.map { Self.swapped(LiveWorks.fill($0, values), largeSwap) }
        let clean = Self.identifier(v("id"))
        return CollectionWork(
            id: "\(key)-\(clean)", title: title.isEmpty ? "Sans titre" : String(title.prefix(200)),
            artist: artist.isEmpty ? "Artiste inconnu" : artist,
            // Une année seule avant notre ère (« -562 », Wikidata) : le siècle le dit mieux.
            date: v("date").isEmpty || v("date").hasPrefix("-") ? year.flatMap { $0 < 0 ? centuryLabel($0) : nil } : v("date"), year: year,
            // Elle range l'œuvre dans la section « Techniques », même quand le musée a une fiche où la relire.
            medium: v("technique").isEmpty ? nil : String(v("technique").prefix(160)),
            category: rules.category(type: known.isEmpty ? "\(type) \(v("classement"))" : known, technique: v("technique"),
                                     title: title, origin: origin),
            origin: origin.isEmpty ? nil : String(origin.prefix(80)),
            imageURL: self.record == nil ? full : nil,
            museum: key, thumbURL: thumb,
            remoteID: clean == v("id") ? nil : v("id")
        )
    }

    /// Une adresse dont des textes sont remplacés : [ancien, nouveau, ancien, nouveau…].
    private static func swapped(_ address: String, _ texts: [String]) -> String {
        stride(from: 0, to: texts.count - 1, by: 2).reduce(address) { $0.replacingOccurrences(of: texts[$1], with: texts[$1 + 1]) }
    }

    /// « Silversmith: Paul Revere » → « Paul Revere » : un métier d'un ou deux mots, suivi de deux points.
    static func withoutRole(_ name: String) -> String {
        guard let colon = name.range(of: ": ") else { return name }
        let role = name[..<colon.lowerBound]
        let isRole = role.split(separator: " ").count <= 2 && role.allSatisfy { $0.isLetter || $0 == " " }
        return isRole && colon.upperBound < name.endIndex ? String(name[colon.upperBound...]) : name
    }

    /// « Unknown », « Unidentified artist, Italy », « Ubekendt dansk » : un auteur que le musée ne connaît pas. Ce qu'il
    /// en dit d'autre (« Italy »), ou `nil` si c'est un nom (« Anonymous Master M. Z. » en reste un).
    static func unknown(_ name: String) -> String? {
        var words = name.split { " ,()".contains($0) }.map(String.init)
        func drop(_ list: Set<String>) -> Bool {
            guard let first = words.first, list.contains(first.lowercased()) else { return false }
            words.removeFirst()
            return true
        }
        let nobody: Set = ["unknown", "unidentified", "anonymous", "ubekendt"], role: Set = ["artist", "maker", "illuminator", "kunstner"]
        if drop(role) { return words.count == 1 && drop(nobody) ? "" : nil }
        guard drop(nobody), words.first?.lowercased() != "master" else { return nil }
        _ = drop(role)
        // « KKS » : le cabinet des estampes ; « 1700-tallet » : une époque.
        if words.contains(where: { $0 == "KKS" || $0.contains(where: \.isNumber) }) { return "" }
        let place = words.joined(separator: " ").lowercased()
        return danish[place] ?? words.joined(separator: " ")
    }

    private static let danish = [
        "dansk": "Danish", "tysk": "German", "italiensk": "Italian", "florentinsk": "Italian, Florentine", "norditaliensk": "Northern Italian",
        "nederlandsk": "Netherlandish", "venetiansk": "Italian, Venetian", "romersk": "Italian, Roman", "hollandsk": "Dutch",
        "napolitansk": "Italian, Neapolitan", "fransk": "French", "flamsk": "Flemish", "sienesisk": "Italian, Sienese",
        "lombardisk": "Italian, Lombard", "genuesisk": "Italian, Genoese", "bolognesisk": "Italian, Bolognese", "engelsk": "English",
    ]

    /// « Goya, Francisco, 1746-1828. » → « Francisco Goya » ; un nom déjà dans l'ordre reste tel quel.
    static func ordered(_ name: String) -> String {
        // Les dates (« 1746-1828. », « active 1885 », « approximately 1505- ») et ce qui les suit.
        let parts = name.components(separatedBy: ", ")
        let kept = Array(parts.prefix { !$0.contains(where: \.isNumber) })
        guard let last = kept.first, !last.isEmpty else { return name }
        // Le point final, sauf celui d'une initiale (« Dickson, R. W. »).
        func clean(_ text: String) -> String {
            let word = text.split(separator: " ").last ?? ""
            return word.count > 2 && word.hasSuffix(".") ? String(text.dropLast()) : text
        }
        guard kept.count > 1 else { return clean(last) }
        return ([clean(kept[1]), last] + kept.dropFirst(2).map(clean)).joined(separator: " ")
    }

    /// Un identifiant sans espace ni barre (« KMSB 39 103.4 »), le même que celui du site
    /// (`identifiant`, outils/collections_monde.py) : les favoris déjà choisis se retrouvent.
    static func identifier(_ text: String) -> String {
        // Presque tous le sont déjà.
        if let first = text.utf8.first, let last = text.utf8.last, first != 0x2D, last != 0x2D, text.utf8.allSatisfy({
            (0x30...0x39).contains($0) || (0x41...0x5A).contains($0) || (0x61...0x7A).contains($0) || $0 == 0x2E || $0 == 0x5F || $0 == 0x2D
        }) { return text }
        return text.replacingOccurrences(of: "[^A-Za-z0-9._-]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }
}

// MARK: - Ce qui est gardé sur l'appareil

/// Les œuvres moissonnées, dans un dossier de l'appareil : par musée, un fichier d'une ligne
/// par œuvre (`met-1.jsonl`) et l'endroit atteint (`met.etat.json`).
struct HarvestFiles: Sendable {
    let folder: URL

    /// Où en est la moisson d'un musée.
    struct State: Codable, Equatable, Sendable {
        var version = 1
        /// Le numéro de la moisson en cours, et celui de la dernière complète.
        var pass = 1
        var complete: Int?
        var finished: Date?
        /// Le lot, le décalage et le curseur de la prochaine page.
        var lot = 0
        var offset = 0
        var after = "0"
        /// L'empreinte de la liste reçue, quand le musée en publie une (`HarvestMuseum.summary`).
        var content: String?
    }

    init(folder: URL) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #if canImport(Darwin)
        // Tout se retrouve chez les musées : inutile dans la sauvegarde iCloud de l'appareil.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var folder = folder
        try? folder.setResourceValues(values)
        #endif
    }

    /// Le dossier de l'application.
    static let standard = HarvestFiles(
        folder: (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("collections", isDirectory: true)
    )

    private func rows(_ museum: String, _ pass: Int) -> URL { folder.appendingPathComponent("\(museum)-\(pass).jsonl") }
    private func stateFile(_ museum: String) -> URL { folder.appendingPathComponent("\(museum).etat.json") }

    func state(_ museum: String) -> State? {
        (try? Data(contentsOf: stateFile(museum))).flatMap { try? JSONDecoder().decode(State.self, from: $0) }
    }

    func save(_ state: State, _ museum: String) throws {
        try JSONEncoder().encode(state).write(to: stateFile(museum), options: .atomic)
    }

    /// Un texte en JSON, sans passer par `JSONSerialization` : quatre fois plus vite, pour des centaines de milliers de lignes.
    private static func write(_ text: String, _ out: inout Data) {
        out.append(0x22)
        if text.utf8.contains(where: { $0 < 0x20 || $0 == 0x22 || $0 == 0x5C }) {
            for byte in text.utf8 {
                switch byte {
                case 0x22: out.append(contentsOf: [0x5C, 0x22])
                case 0x5C: out.append(contentsOf: [0x5C, 0x5C])
                case 0x0A: out.append(contentsOf: [0x5C, 0x6E])
                case ..<0x20: out.append(contentsOf: "\\u00\(byte < 16 ? "0" : "")\(String(byte, radix: 16))".utf8)
                default: out.append(byte)
                }
            }
        } else {
            out.append(contentsOf: text.utf8)
        }
        out.append(0x22)
    }

    /// Ajoute des œuvres à une moisson.
    func append(_ works: [CollectionWork], _ museum: String, pass: Int) throws {
        guard !works.isEmpty else { return }
        var lines = Data()
        for w in works {
            lines.append(0x5B)
            Self.write(w.id, &lines)
            for text in [w.title, w.artist, w.date ?? ""] { lines.append(0x2C); Self.write(text, &lines) }
            lines.append(contentsOf: ",\(w.year.map(String.init) ?? "null")".utf8)
            for text in [w.category, w.thumbURL, w.imageURL, w.medium, w.remoteID, w.origin] { lines.append(0x2C); Self.write(text ?? "", &lines) }
            lines.append(contentsOf: [0x5D, 0x0A])
        }
        let file = rows(museum, pass)
        if !FileManager.default.fileExists(atPath: file.path) { try Data().write(to: file) }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        let end = try handle.seekToEnd()
        // Une écriture coupée net a pu laisser une ligne inachevée : la suite commence à la ligne.
        if end > 0 { lines.insert(0x0A, at: 0) }
        try handle.write(contentsOf: lines)
    }

    /// Les œuvres d'une moisson, l'une après l'autre. Une ligne illisible (une écriture coupée net) est
    /// sautée.
    func forEach(_ museum: String, pass: Int, _ body: (CollectionWork) -> Void) {
        guard let data = try? Data(contentsOf: rows(museum, pass), options: .mappedIfSafe) else { return }
        data.withUnsafeBytes { bytes in
            var start = 0
            while start < bytes.count {
                var end = start
                while end < bytes.count, bytes[end] != 0x0A { end += 1 }
                if end > start, let work = Self.work(UnsafeRawBufferPointer(rebasing: bytes[start..<end]), museum) { body(work) }
                start = end + 1
            }
        }
    }

    func read(_ museum: String, pass: Int) -> [CollectionWork] {
        var works: [CollectionWork] = []
        forEach(museum, pass: pass) { works.append($0) }
        return works
    }

    /// Les identifiants d'une moisson.
    func ids(_ museum: String, pass: Int) -> Set<String> {
        var ids = Set<String>()
        forEach(museum, pass: pass) { ids.insert($0.id) }
        return ids
    }

    /// Une ligne écrite par `append` : `["id","titre",…,1890,…]`, lue d'un trait (`JSONSerialization` mettait dix fois
    /// plus de temps, à chaque ouverture de l'application).
    private static func work(_ line: UnsafeRawBufferPointer, _ museum: String) -> CollectionWork? {
        var texts: [String?] = []
        texts.reserveCapacity(11)
        var year: Int?
        var i = 0
        guard line.count > 2, line[0] == 0x5B, line[line.count - 1] == 0x5D else { return nil }
        i = 1
        while i < line.count {
            if line[i] == 0x22 {
                let start = i + 1
                var end = start, escaped = false
                while end < line.count, line[end] != 0x22 {
                    if line[end] == 0x5C { escaped = true; end += 1 }
                    end += 1
                }
                guard end < line.count else { return nil }
                if escaped {
                    // Rare (un guillemet dans un titre) : la lecture ordinaire.
                    let quoted = Data(line[(start - 1)...end])
                    guard let text = (try? JSONSerialization.jsonObject(with: quoted, options: .fragmentsAllowed)) as? String else { return nil }
                    texts.append(text)
                } else {
                    texts.append(end == start ? nil : String(decoding: line[start..<end], as: UTF8.self))
                }
                i = end + 1
            } else {
                var value = 0, negative = false, isNumber = false
                while i < line.count, line[i] != 0x2C, line[i] != 0x5D {
                    if line[i] == 0x2D { negative = true }
                    if (0x30...0x39).contains(line[i]) { (value, isNumber) = (value &* 10 &+ Int(line[i] - 0x30), true) }
                    i += 1
                }
                if texts.count == 4, isNumber { year = negative ? -value : value }
                texts.append(nil)
            }
            guard i < line.count else { return nil }
            if line[i] == 0x5D { break }
            guard line[i] == 0x2C else { return nil }
            i += 1
            while i < line.count, line[i] == 0x20 { i += 1 }
        }
        guard texts.count >= 10, let id = texts[0] else { return nil }
        return CollectionWork(
            id: id, title: texts[1] ?? "Sans titre", artist: texts[2] ?? "", date: texts[3], year: year, medium: texts[8],
            category: texts[5], origin: texts.count > 10 ? texts[10] : nil, imageURL: texts[7], museum: museum, thumbURL: texts[6], remoteID: texts[9]
        )
    }

    /// Les œuvres à montrer pour un musée : la dernière moisson complète, et ce que celle en
    /// cours y ajoute.
    func works(_ museum: String, _ body: (CollectionWork) -> Void) {
        guard let state = state(museum) else { return }
        // Une liste complète n'a pas de doublon : `append` n'y écrit que des œuvres nouvelles.
        if state.complete == state.pass { return forEach(museum, pass: state.pass, body) }
        var seen = Set<String>()
        for pass in Set([state.complete ?? state.pass, state.pass]).sorted() {
            forEach(museum, pass: pass) { if seen.insert($0.id).inserted { body($0) } }
        }
    }

    func remove(_ museum: String, pass: Int) {
        try? FileManager.default.removeItem(at: rows(museum, pass))
    }

    /// Efface toutes les œuvres gardées.
    func erase() {
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// La place prise, en octets.
    func size() -> Int64 {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.reduce(0) { total, file in
            total + ((try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.int64Value ?? 0)
        }
    }
}

// MARK: - Le moteur

/// Où en est la moisson, pour l'affichage.
struct HarvestProgress: Sendable, Equatable {
    /// Les œuvres nouvelles reçues à cette visite (une liste refaite rend surtout des œuvres déjà
    /// là : elles ne comptent pas), et par quels musées elles sont finies ou arrêtées.
    var received = 0
    var finished: Set<String> = []
    var stopped: Set<String> = []
    /// Les pages lues : sans aucune, rien n'a changé et l'index reste bon.
    var pages = 0
    /// Un musée au moins a répondu : l'appareil est en ligne.
    var answered = false
    /// Le nom du dernier musée qui a envoyé des œuvres nouvelles, et les dernières arrivées.
    var museum: String?
    var latest: [CollectionWork] = []
    /// Les serveurs qui demandent de ralentir.
    var busy: Set<String> = []

    static let shown = 12

    mutating func add(_ new: [CollectionWork], from name: String) {
        pages += 1
        answered = true
        guard !new.isEmpty else { return }
        received += new.count
        museum = name
        // Trois œuvres de la page : au début, au milieu et à la fin.
        let picks = [0, new.count / 2, new.count - 1].map { new[$0] }.filter { $0.thumbURL != nil }
        var seen = Set<String>()
        latest = Array((picks + latest).filter { seen.insert($0.id).inserted }.prefix(Self.shown))
    }
}

/// Parcourt les musées. `run` rend la main quand tous sont finis, ou n'ont plus répondu.
struct Harvester: Sendable {
    typealias Fetch = @Sendable (URL, [String: String], TimeInterval) async throws -> Data

    var plan: HarvestPlan
    var files: HarvestFiles
    var fetch: Fetch
    /// L'âge auquel une moisson complète est refaite, sauf si le musée en demande un plus court
    /// (les listes de Wikidata changent chaque semaine : leur empreinte est vérifiée chaque jour).
    var lifetime: TimeInterval = 90 * 24 * 3600
    /// L'âge auquel les empreintes des listes sont relues, quand l'application suit les musées en
    /// direct ; sinon, celui que chaque liste demande.
    var listAge: TimeInterval?
    /// Les serveurs laissés tranquilles : ils ont demandé de ralentir il y a peu.
    var resting: Set<String> = []
    /// Les attentes avant de redemander une page refusée, en secondes.
    var retries: [Double] = [3, 15, 40]

    /// Toutes les œuvres gardées sur l'appareil.
    func collected() -> WorldCollections {
        var museums: [CollectionMuseum] = []
        var works = Packer()
        for m in plan.museums {
            let before = works.count
            files.works(m.key) { works.append($0) }
            guard works.count > before else { continue }
            museums.append(CollectionMuseum(key: m.key, name: m.name, city: m.city, site: m.site, color: m.color,
                                            licence: m.licence, count: works.count - before, place: m.place))
        }
        return WorldCollections(version: 1, date: "", museums: museums, works: works.finish())
    }

    /// Reste-t-il quelque chose à demander aux musées ?
    func isNeeded(now: Date = Date()) -> Bool {
        plan.museums.contains { !resting.contains($0.host) && !isFresh(files.state($0.key), $0, now, live: true) }
    }

    /// `live` : à l'âge d'une liste suivie en direct (`listAge`).
    private func isFresh(_ state: HarvestFiles.State?, _ museum: HarvestMuseum, _ now: Date, live: Bool) -> Bool {
        guard let state, state.version == museum.version, state.complete == state.pass, let finished = state.finished else { return false }
        var age = min(lifetime, (museum.days ?? .infinity) * 24 * 3600)
        if live, museum.summary != nil, let listAge { age = min(age, listAge) }
        return now.timeIntervalSince(finished) < age
    }

    /// La moisson : chaque serveur à son rythme, tous en même temps.
    func run(_ report: @escaping @Sendable (HarvestProgress) async -> Void) async {
        let hosts = Dictionary(grouping: plan.museums.filter { !resting.contains($0.host) }, by: \.host)
        let (events, continuation) = AsyncStream.makeStream(of: Event.self)
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                await withTaskGroup(of: Void.self) { workers in
                    for museums in hosts.values { workers.addTask { await visit(museums, continuation) } }
                }
                continuation.finish()
            }
            var progress = HarvestProgress()
            for await event in events {
                switch event {
                case .answered: progress.answered = true
                case .page(let name, let new): progress.add(new, from: name)
                case .end(let museum, complete: true): progress.finished.insert(museum)
                case .end(let museum, complete: false): progress.stopped.insert(museum)
                case .busy(let host): progress.busy.insert(host)
                }
                await report(progress)
            }
        }
    }

    /// Les listes préparées par GitHub se lisent plusieurs à la fois ; un musée, lui, une page après l'autre.
    private static let together = 6

    /// Les musées d'un même serveur.
    private func visit(_ museums: [HarvestMuseum], _ events: AsyncStream<Event>.Continuation) async {
        var waiting = museums.filter { !isFresh(files.state($0.key), $0, Date(), live: true) }
        for museum in museums where !waiting.contains(where: { $0.key == museum.key }) { events.yield(.end(museum.key, complete: true)) }
        // Les empreintes d'abord : quelques petits fichiers, qui disent aussi la taille de chaque liste.
        var summaries: [String: [String: String]] = [:]
        await withTaskGroup(of: (String, [String: String]?).self) { group in
            for address in Set(waiting.compactMap(\.summary)) { group.addTask { (address, await summary(address)) } }
            for await (address, content) in group where content != nil {
                summaries[address] = content
                events.yield(.answered)
            }
        }
        func size(_ museum: HarvestMuseum) -> Int {
            museum.summary.flatMap { summaries[$0]?[museum.key]?.split(separator: "-").last }.flatMap { Int($0) } ?? 0
        }
        let lists = waiting.allSatisfy { $0.summary != nil && $0.pause == 0 }
        // Les plus longues d'abord : à la fin, aucune ne reste seule à se faire attendre.
        if lists { waiting = waiting.map { ($0, size($0)) }.sorted { $0.1 > $1.1 }.map(\.0) }
        await withTaskGroup(of: (HarvestMuseum, End).self) { group in
            var next = waiting.makeIterator()
            func start() {
                guard !Task.isCancelled, let museum = next.next() else { return }
                let content = museum.summary.flatMap { summaries[$0] }
                group.addTask { (museum, await harvest(museum, content) { events.yield(.page(museum.name, $0)) }) }
            }
            for _ in 0..<(lists ? Self.together : 1) { start() }
            var tired = false
            for await (museum, end) in group {
                events.yield(.end(museum.key, complete: end == .complete))
                // Ce serveur demande de ralentir : ses autres musées attendront la prochaine fois.
                if end == .slowDown, !tired { tired = true; events.yield(.busy(museum.host)) }
                if !tired { start() }
            }
        }
    }

    /// Ce qui arrive pendant la moisson.
    private enum Event: Sendable {
        case answered
        case page(String, [CollectionWork])
        case end(String, complete: Bool)
        case busy(String)
    }

    /// La fin d'une moisson : complète, arrêtée (la prochaine fois reprendra là), ou refusée par un
    /// serveur trop sollicité.
    private enum End { case complete, stopped, slowDown }

    /// Moissonne un musée, depuis l'endroit atteint.
    private func harvest(_ museum: HarvestMuseum, _ summary: [String: String]?, _ received: @Sendable ([CollectionWork]) -> Void) async -> End {
        let key = museum.key
        var state = files.state(key) ?? HarvestFiles.State(version: museum.version)
        if isFresh(state, museum, Date(), live: true) { return .complete }
        if let summary {
            // Pas encore publiée : ce sera pour la prochaine fois.
            guard let content = summary[key] else { return .stopped }
            // La même qu'à la dernière visite : elle est déjà sur l'appareil.
            if state.complete == state.pass, state.version == museum.version, state.content == content {
                // Suivie en direct, elle est vérifiée toutes les quelques minutes : la date n'est
                // réécrite qu'une fois par heure.
                if let listAge, let finished = state.finished, Date().timeIntervalSince(finished) < max(listAge, 3600) { return .complete }
                state.finished = Date()
                return (try? files.save(state, key)) == nil ? .stopped : .complete
            }
        } else if museum.summary != nil, state.version == museum.version, state.complete == state.pass {
            // Les empreintes n'ont pas répondu (hors connexion) : la liste gardée reste bonne.
            return isFresh(state, museum, Date(), live: false) ? .complete : .stopped
        }
        if state.complete == state.pass || state.version != museum.version {
            // Une nouvelle moisson : la précédente reste affichée en attendant.
            if state.complete != state.pass { files.remove(key, pass: state.pass) }
            state = HarvestFiles.State(version: museum.version, pass: state.pass + 1, complete: state.complete, finished: state.finished)
        }
        if state.lot == 0, state.offset == 0 { state.content = summary?[key] }
        var known = files.ids(key, pass: state.pass)
        // Les œuvres de la moisson précédente ne sont pas des nouveautés.
        let before = state.complete.map { files.ids(key, pass: $0) } ?? []
        do {
            while state.lot < museum.lots.count {
                try Task.checkCancellation()
                let start = Date()
                let page = try await page(museum, state)
                // Une page lourde pour le musée : une pause aussi longue que sa réponse.
                let pause = max(museum.pause, min(Date().timeIntervalSince(start), 60))
                let new = page.works.filter { known.insert($0.id).inserted }
                try files.append(new, key, pass: state.pass)
                if let perPage = museum.perPage, page.received >= perPage, museum.cursor == nil || page.last != state.after {
                    state.offset += page.received
                    state.after = page.last
                } else {
                    (state.lot, state.offset, state.after) = (state.lot + 1, 0, "0")
                }
                try files.save(state, key)
                received(new.filter { !before.contains($0.id) })
                if state.lot < museum.lots.count { try await Task.sleep(for: .seconds(museum.pause > 0 ? pause : 0)) }
            }
            // Pas une seule œuvre : ce n'était pas une vraie réponse. À refaire la prochaine fois.
            guard !known.isEmpty else {
                (state.lot, state.offset, state.after) = (0, 0, "0")
                try files.save(state, key)
                return .stopped
            }
            if let old = state.complete, known.count * 2 < files.ids(key, pass: old).count {
                // Bien moins d'œuvres qu'avant : le musée a changé sa façon de répondre plutôt que
                // sa collection. On garde l'ancienne moisson.
                files.remove(key, pass: state.pass)
                state.pass = old
            } else {
                if let old = state.complete { files.remove(key, pass: old) }
                state.complete = state.pass
            }
            state.finished = Date()
            try files.save(state, key)
            return .complete
        } catch {
            return (error as? HTTPFailure)?.status == 429 ? .slowDown : .stopped
        }
    }

    /// Les empreintes des listes (`etat.json`, outils/listes_wikidata.py), ou `nil` sans réponse.
    private func summary(_ address: String) async -> [String: String]? {
        guard let url = URL(string: address), let data = try? await fetch(url, [:], 30),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]] else { return nil }
        return json.mapValues { "\($0["contenu"] as? String ?? $0["date"] as? String ?? "")-\($0["oeuvres"] as? Int ?? 0)" }
    }

    /// La page où en est la moisson, redemandée si le musée la refuse.
    private func page(_ museum: HarvestMuseum, _ state: HarvestFiles.State) async throws -> HarvestMuseum.Page {
        var address = museum.lots[state.lot]
            .replacingOccurrences(of: "{n}", with: String(museum.perPage ?? 0))
            .replacingOccurrences(of: "{offset}", with: String(state.offset))
            .replacingOccurrences(of: "{page}", with: String(state.offset / max(museum.perPage ?? 1, 1) + 1))
            .replacingOccurrences(of: "{apres}", with: state.after)
        // Une liste qui vient d'être refaite : son empreinte dans l'adresse évite de recevoir
        // l'ancienne, que le réseau de GitHub garde quelques minutes.
        if museum.summary != nil, let content = state.content {
            address += (address.contains("?") ? "&" : "?") + "empreinte=" + LiveWorks.encode(content)
        }
        guard let url = URL(string: address) else { throw URLError(.badURL) }
        var attempt = 0
        while true {
            do {
                let data = try await fetch(url, museum.headers, museum.timeout)
                guard let page = museum.page(data, plan.categories) else { throw URLError(.cannotParseResponse) }
                return page
            } catch {
                try Task.checkCancellation()
                // Pas encore publiée (une liste en préparation) : insister n'y change rien, elle
                // sera redemandée à la prochaine ouverture.
                if let status = (error as? HTTPFailure)?.status, status == 404 || status == 410 { throw error }
                guard attempt < retries.count else { throw error }
                // Le musée dit parfois combien attendre : jamais moins ; trop long, ce sera pour la
                // prochaine fois.
                let asked = (error as? HTTPFailure)?.retryAfter ?? 0
                guard asked <= 300 else { throw error }
                try await Task.sleep(for: .seconds(max(retries[attempt], asked)))
                attempt += 1
            }
        }
    }
}

// MARK: - Le détail d'une œuvre

/// Le détail d'une œuvre des collections (vie de l'artiste, technique, mesures, origine, texte
/// du musée, image en grand, page) : demandé au musée quand on l'ouvre.
enum CollectionDetails {
    static func complete(_ work: CollectionWork, _ museum: HarvestMuseum) async -> CollectionWork {
        let id = work.remoteID ?? String(work.id.dropFirst(work.museum.count + 1))
        var w = work
        w.page = w.page ?? museum.link.map { LiveWorks.fill($0, ["id": LiveWorks.encode(id)]) }
        guard let record = museum.record,
              let url = URL(string: LiveWorks.fill(record.address, ["id": LiveWorks.encode(id)])),
              let data = try? await Api.data(url, headers: museum.headers) else { return w }
        return apply(data, record, to: w)
    }

    static func apply(_ data: Data, _ record: HarvestMuseum.Record, to work: CollectionWork) -> CollectionWork {
        guard let json = try? JSONSerialization.jsonObject(with: data),
              let root = record.root == nil ? json : LiveWorks.path(json, record.root ?? "") else { return work }
        var values: [String: String] = [:]
        for (name, spec) in record.fields { values[name] = HarvestMuseum.read(root, spec) }
        func value(_ name: String) -> String? {
            values[name].map(LiveWorks.withoutTags).flatMap { $0.isEmpty ? nil : $0 }
        }
        var w = work
        w.life = value("vie") ?? w.life
        w.medium = value("technique") ?? w.medium
        w.dimensions = value("mesures") ?? w.dimensions
        w.origin = value("origine") ?? w.origin
        w.text = value("texte") ?? w.text
        w.gallery = value("salle") ?? w.gallery
        w.page = value("page") ?? w.page
        // L'image en grand, si la fiche en donne une.
        let needed = record.large.contains("{image}") ? "image" : "id"
        if value(needed) != nil { w.imageURL = LiveWorks.fill(record.large, values) }
        return w
    }
}
