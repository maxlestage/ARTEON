// L'application est son propre serveur : elle ne dépend d'aucun service d'ARTEON.
//
// - Le musée (catalogue, images, galeries 3D) est embarqué : LocalServer.swift.
// - Les collections du monde sont récupérées chez les musées et gardées : Harvest.swift.
// - Toutes les œuvres d'un artiste ou d'un sujet, et les images des musées, sont demandées ici,
//   directement aux musées et à Wikidata. Les musées sont décrits dans
//   outils/monde/sources.json, embarqué avec le musée.
//
// Une seule session réseau, éphémère : ni cookies ni traces. Ce que les musées envoient est
// gardé par l'application elle-même, pour ne pas le retélécharger : WorkCache.swift. Rien que
// Foundation : ce fichier se teste aussi sous Linux.

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Du JSON lu par JSONSerialization, passé d'une tâche à l'autre (il n'est jamais modifié).
struct Json: @unchecked Sendable {
    let value: Any
}

/// Une réponse refusée par un musée (404, 429, 500…).
struct HTTPFailure: Error {
    var status: Int
    /// L'attente que le musée demande (`Retry-After`), en secondes.
    var retryAfter: Double?
}

enum Api {
    /// La session de toute l'application : en mémoire seulement.
    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        // Pas de cache d'URLSession : WorkCache garde déjà chaque réponse sur l'appareil.
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 120
        configuration.httpAdditionalHeaders = ["User-Agent": "ARTEON/3.0 (application iOS)"]
        return URLSession(configuration: configuration)
    }()

    /// Les octets d'une adresse : ceux gardés sur l'appareil si elle a déjà été demandée, à cette
    /// visite ou à une autre ; sinon ceux du musée (une erreur s'il ne répond pas 200).
    static func data(_ url: URL, headers: [String: String] = [:], timeout: TimeInterval = 20) async throws -> Data {
        // Le musée embarqué : le serveur de l'application.
        if url.scheme == LocalServer.scheme { return try await museum(url.path) }
        return try await data(url, cache: .shared) {
            try await Commons.data(url) { try await network($0, headers: headers, timeout: timeout) }
        }
    }

    static func data(_ url: URL, cache: WorkCache, ask: () async throws -> Data) async throws -> Data {
        let key = url.absoluteString
        let kept = cache.get(key)
        if let kept, kept.fresh { return kept.data }
        do {
            let data = try await ask()
            // Sans faire attendre celui qui la demande (la compression d'un gros fichier prend du temps).
            Task.detached(priority: .utility) { cache.put(key, data) }
            return data
        } catch {
            // Hors connexion, ou un musée en panne : ce qu'on avait, même un peu ancien.
            guard let kept, !Task.isCancelled else { throw error }
            return kept.data
        }
    }

    /// Une demande au réseau, sans rien garder. `background` : un travail de fond, que le mode
    /// « Données réduites » de l'appareil arrête.
    static func network(_ url: URL, headers: [String: String], timeout: TimeInterval, background: Bool = false) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        #if canImport(Darwin)
        if background { request.allowsConstrainedNetworkAccess = false }
        #endif
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        if url.host?.hasSuffix("artic.edu") == true {
            request.setValue("ARTEON/3.0 (application iOS)", forHTTPHeaderField: "AIC-User-Agent")
        }
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw HTTPFailure(status: http.statusCode, retryAfter: http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init))
        }
        return data
    }

    /// Un fichier du musée embarqué (`catalogue.json`, `monde/annuaire.json`), lu hors du fil
    /// d'affichage.
    static func museum(_ path: String) async throws -> Data {
        guard let answer = LocalServer.shared.answer(path) else { throw URLError(.fileDoesNotExist) }
        return answer.data
    }
}

// MARK: - L'annuaire de tous les artistes

/// Un artiste de l'annuaire (`monde/annuaire.json`, outils/annuaire.py) : tous les artistes du
/// domaine public dont un musée montre une œuvre. Son catalogue vient de l'API, en direct.
struct DirectoryArtist: Sendable, Equatable {
    let key: String
    let name: String
    let life: String
    let works: Int
    /// Le nom sans accents ni majuscules, pour le tri et la recherche.
    let sort: String

    /// L'annuaire tel que le site le publie : `[[nom, naissance, mort, œuvres], …]`.
    static func parse(_ data: Data, language: AppLanguage = .current) -> [DirectoryArtist] {
        guard let rows = try? JSONSerialization.jsonObject(with: data) as? [[Any]] else { return [] }
        return rows.compactMap { row in
            guard row.count >= 4, let name = row[0] as? String, !name.isEmpty else { return nil }
            let born = row[1] as? Int, died = row[2] as? Int
            let life: String
            switch (born, died) {
            case let (b?, d?): life = "\(b)–\(d)"
            case let (nil, d?): life = language.pick("mort en \(d)", "died \(d)", "murió en \(d)")
            case let (b?, nil): life = language.pick("né en \(b)", "born \(b)", "nació en \(b)")
            default: life = ""
            }
            return DirectoryArtist(key: ArtistKey.of(name), name: name, life: life, works: row[3] as? Int ?? 0, sort: folded(name))
        }
    }
}

// MARK: - Les descriptions des musées, lues une fois

/// Les fichiers du musée embarqué que plusieurs pages lisent : la description des musées
/// interrogés pour un artiste (`monde/sources.json`) et celle de la moisson
/// (`monde/moisson.json`), décodées une fois.
actor MuseumMemo {
    static let shared = MuseumMemo()

    private var sourcesTask: Task<Json?, Never>?
    private var planTask: Task<HarvestPlan?, Never>?

    /// La liste `sources` de `monde/sources.json`.
    func sources() async -> Json? {
        let task = sourcesTask ?? Task {
            guard let data = try? await Api.museum("monde/sources.json"),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let list = json["sources"] as? [[String: Any]]
            else { return nil }
            return Json(value: list)
        }
        sourcesTask = task
        return await task.value
    }

    /// Les descriptions viennent d'être mises à jour : elles sont relues à la prochaine demande.
    func refresh() { (sourcesTask, planTask) = (nil, nil) }

    func plan() async -> HarvestPlan? {
        let task = planTask ?? Task {
            let embedded = LocalServer.shared.embedded.answer("monde/moisson.json").flatMap { HarvestPlan.parse($0.data) }
            guard var plan = (try? await Api.museum("monde/moisson.json")).flatMap(HarvestPlan.parse) else { return embedded }
            // Les règles de catégories ne sont que dans la liste embarquée (outils/moisson.py).
            if plan.categories.isEmpty, let embedded { plan.categories = embedded.categories }
            return plan
        }
        planTask = task
        return await task.value
    }
}

// MARK: - Toutes les œuvres d'un artiste, en direct des musées

/// Une œuvre trouvée en direct dans un musée.
struct LiveWork: Decodable, Hashable, Sendable, Identifiable {
    var id: String
    var title: String
    var date: String
    var year: Int?
    var medium: String
    var museum: String
    var thumbnail: String
    var image: String
    var link: String
    /// Le musée qui conserve l'œuvre, quand elle vient d'un agrégateur (Europeana).
    var provider: String? = nil
    /// Son auteur (utile pour un style ou un genre, qui réunit des artistes).
    var artist: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, title = "titre", date, year = "annee", medium = "technique", museum = "musee"
        case thumbnail = "vignette", image, link = "lien", provider = "fournisseur", artist = "artiste"
    }
}

// MARK: - Les styles, les genres, les techniques et les sujets

/// Un sujet (un style, un genre, une technique, un sujet représenté) : une entrée de
/// `monde/sujets.json` (outils/monde/sujets.json, le même fichier que le site).
struct Subject: Hashable, Sendable, Identifiable {
    var key: String
    var fr: String
    var en: String
    var es: String
    /// Ses éléments de Wikidata (« wd:Q40415 wd:Q… »).
    var ids: String = ""
    /// Le nombre de ses œuvres libres dans Wikidata.
    var count: Int = 0
    /// Une de ses œuvres (pour les premiers de chaque famille seulement).
    var image: String? = nil

    var id: String { key }
    var name: String { L(fr, en, es) }
}

/// Une famille de sujets : « Styles et mouvements », « Genres », « Techniques »…
struct SubjectFamily: Hashable, Sendable, Identifiable {
    var key: String
    var fr: String
    var en: String
    var es: String
    var subjects: [Subject]
    /// Comment une œuvre se rattache à un sujet de la famille (SPARQL, {id} : ses éléments).
    var pattern: String = ""

    var id: String { key }
    var name: String { L(fr, en, es) }

    /// Toutes les catégories confondues : chacune une fois (un sujet peut être dans deux
    /// familles, il garde la première), des plus riches aux moins riches ; à égalité, l'ordre
    /// des familles et des sujets choisis à la main.
    static func merged(_ families: [SubjectFamily]) -> [(subject: Subject, family: String)] {
        var seen = Set<String>()
        let all = families.flatMap { family in family.subjects.map { (subject: $0, family: family.name) } }
            .filter { seen.insert($0.subject.key).inserted }
        return all.enumerated()
            .sorted { ($0.element.subject.count, -$0.offset) > ($1.element.subject.count, -$1.offset) }
            .map(\.element)
    }

    /// Les familles de `sujets.json`.
    static func parse(_ data: Data) -> [SubjectFamily] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let families = json["familles"] as? [[String: Any]] else { return [] }
        return families.compactMap { family in
            guard let key = family["cle"] as? String else { return nil }
            let subjects = (family["sujets"] as? [[String: Any]] ?? []).compactMap { subject -> Subject? in
                guard let key = subject["cle"] as? String, let fr = subject["fr"] as? String else { return nil }
                return Subject(key: key, fr: fr, en: subject["en"] as? String ?? fr, es: subject["es"] as? String ?? fr,
                               ids: subject["id"] as? String ?? "", count: subject["n"] as? Int ?? 0,
                               image: subject["image"] as? String)
            }
            let fr = family["fr"] as? String ?? key
            return SubjectFamily(key: key, fr: fr, en: family["en"] as? String ?? fr, es: family["es"] as? String ?? fr,
                                 subjects: subjects, pattern: family["wikidata"] as? String ?? "")
        }
    }

    /// La requête qui donne les œuvres d'un sujet (QLever, puis le service officiel).
    static func queries(_ data: Data) -> [String] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let wikidata = (json["requetes"] as? [String: Any])?["wikidata"] as? [String: Any] else { return [] }
        return [wikidata["sujet"], wikidata["sujet_repli"]].compactMap { $0 as? String }
    }
}

/// Les sujets : leur liste est embarquée, les œuvres de chacun viennent de Wikidata.
enum Subjects {
    static func families() async -> [SubjectFamily] {
        guard let data = try? await Api.museum("monde/sujets.json") else { return [] }
        return SubjectFamily.parse(data)
    }

    /// Les œuvres d'un sujet demandées à Wikidata (la même requête que le site).
    static func works(_ key: String) async -> [LiveWork]? {
        guard let data = try? await Api.museum("monde/sujets.json") else { return nil }
        let families = SubjectFamily.parse(data)
        guard let family = families.first(where: { $0.subjects.contains { $0.key == key } }),
              let subject = family.subjects.first(where: { $0.key == key }) else { return nil }
        let pattern = family.pattern.replacingOccurrences(of: "{id}", with: subject.ids)
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.~")
        let encoded = pattern.addingPercentEncoding(withAllowedCharacters: allowed) ?? pattern
        for template in SubjectFamily.queries(data) {
            guard let url = URL(string: template.replacingOccurrences(of: "{s}", with: encoded)),
                  let answer = try? await Api.data(url, headers: ["Accept": "application/sparql-results+json"], timeout: 90),
                  let works = parse(answer) else { continue }
            return works
        }
        return nil
    }

    /// Les œuvres d'une réponse SPARQL de la requête des sujets : les plus connues d'abord.
    static func parse(_ data: Data) -> [LiveWork]? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = (json["results"] as? [String: Any])?["bindings"] as? [[String: Any]] else { return nil }
        func value(_ row: [String: Any], _ key: String) -> String {
            (row[key] as? [String: Any])?["value"] as? String ?? ""
        }
        let ranked: [(LiveWork, Int)] = rows.compactMap { row in
            let entity = value(row, "oeuvre"), image = value(row, "image")
            guard !entity.isEmpty, !image.isEmpty else { return nil }
            // Une œuvre d'après 1930 n'est pas encore libre (la requête a déjà écarté les artistes morts après 1955).
            if let end = Int(value(row, "fin")), end > LiveWorks.lastYear { return nil }
            let year = value(row, "annee")
            let collection = value(row, "collection")
            let work = LiveWork(id: "wikidata-\(entity)", title: value(row, "titre"), date: year, year: Int(year), medium: "",
                                museum: "wikidata", thumbnail: "\(image)?width=250", image: "\(image)?width=1280", link: entity,
                                provider: collection.isEmpty ? nil : collection, artist: value(row, "nom"))
            return (work, Int(value(row, "liens")) ?? 0)
        }
        return ranked.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : ($0.0.year ?? .max) < ($1.0.year ?? .max) }.map(\.0)
    }
}

/// Toutes les œuvres libres d'un artiste, trouvées dans les musées.
struct LiveCatalogue: Sendable {
    var name: String
    var total: Int
    var works: [LiveWork]
}

enum LiveWorks {
    static let lastYear = 1930, lastDeath = 1955

    /// Les noms des musées décrits (`chicago` → « Art Institute of Chicago »).
    static func museumNames() async -> [String: String] {
        guard let sources = await sources() else { return [:] }
        return Dictionary(uniqueKeysWithValues: sources.compactMap { s in
            (s["cle"] as? String).map { ($0, s["nom"] as? String ?? $0) }
        })
    }

    // Le moteur générique, comme src/api.rs et outils/monde/direct.js.

    private static func sources() async -> [[String: Any]]? {
        await MuseumMemo.shared.sources()?.value as? [[String: Any]]
    }

    static func years(_ text: String) -> [Int] {
        var found: [Int] = []
        var digits = ""
        for c in text + " " {
            if c.isASCII, c.isNumber { digits.append(c); continue }
            if digits.count == 4, let y = Int(digits), (1000...2100).contains(y) { found.append(y) }
            digits = ""
        }
        return found
    }

    static func text(_ value: Any?) -> String {
        switch value {
        case let s as String: s
        case let n as Int: String(n)
        case let d as Double: d == d.rounded() ? String(Int(d)) : String(d)
        case let b as Bool: b ? "true" : "false"
        default: ""
        }
    }

    static func year(_ value: Any?) -> Int? {
        let y = (value as? Int) ?? years(text(value)).first
        guard let y, y != 0, y < 9999 else { return nil }
        return y
    }

    static func path(_ value: Any?, _ path: String) -> Any? {
        path.split(separator: ".").reduce(value) { current, key in
            if let i = Int(key), let list = current as? [Any] { return list.indices.contains(i) ? list[i] : nil }
            return (current as? [String: Any])?[String(key)]
        }
    }

    static func isFree(date: String, end: Int?, death: Int?, birth: Int?) -> Bool {
        if (years(date) + (end.map { [$0] } ?? [])).contains(where: { $0 > lastYear }) { return false }
        if let death { return death <= lastDeath }
        if let birth { return birth <= 1890 }
        return true
    }

    static func life(_ text: String) -> (birth: Int?, death: Int?) {
        let y = years(text)
        switch y.count {
        case 0: return (nil, nil)
        case 1: return text.contains("born") || text.hasSuffix("–") || text.hasSuffix("-") ? (y[0], nil) : (nil, y[0])
        default: return (y[0], y[1])
        }
    }

    /// Le nom d'un musée correspond-il à l'artiste demandé ?
    static func sameArtist(_ asked: String, _ found: String) -> Bool {
        if let comma = found.range(of: ", "), !found[comma.upperBound...].contains(Character(",")) {
            let turned = "\(found[comma.upperBound...]) \(found[..<comma.lowerBound])"
            if sameArtist(asked, turned) { return true }
        }
        let k = ArtistKey.of(asked), t = ArtistKey.of(found)
        if k == t { return true }
        let f = folded(found)
        if f.contains("after ") || f.hasPrefix("follower") || f.contains("imitator") { return false }
        let words: [String] = k.split(separator: " ").map(String.init).filter { $0.count > 2 }
        let inside: Set<String> = Set(t.split(separator: " ").map(String.init))
        let lastAsked = k.split(separator: " ").last.map(String.init)
        let lastFound = t.split(separator: " ").last.map(String.init)
        return !words.isEmpty && words.allSatisfy { inside.contains($0) } && lastAsked == lastFound
    }

    static func fill(_ template: String, _ values: [String: String]) -> String {
        // D'un trait, sans chercher chaque valeur dans le modèle : il sert des centaines de milliers de fois.
        var filled = "", rest = template[...]
        while let open = rest.firstIndex(of: "{") {
            filled += rest[..<open]
            guard let close = rest[open...].firstIndex(of: "}") else { return filled + rest[open...] }
            if let value = values[String(rest[rest.index(after: open)..<close])] { filled += value } else { filled += rest[open...close] }
            rest = rest[rest.index(after: close)...]
        }
        return filled + rest
    }

    /// Une valeur dans une adresse.
    static func encode(_ text: String) -> String {
        var allowed = CharacterSet(charactersIn: "-_.~")
        allowed.formUnion(CharacterSet(charactersIn: "a"..."z"))
        allowed.formUnion(CharacterSet(charactersIn: "A"..."Z"))
        allowed.formUnion(CharacterSet(charactersIn: "0"..."9"))
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }

    /// Un titre sans balises HTML ni entités (comme `sans_balises` de src/api.rs).
    static func withoutTags(_ text: String) -> String {
        guard text.contains("<") || text.contains("&") else { return text }
        var clean = text.replacingOccurrences(of: "</?[a-zA-Z][^>]*>", with: "", options: .regularExpression)
        for (entity, sign) in [("&amp;", "&"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">")] {
            clean = clean.replacingOccurrences(of: entity, with: sign)
        }
        return clean.split(whereSeparator: { $0 == " " || $0 == "\n" }).joined(separator: " ")
    }

    /// Sans les doublons (comme `sans_doublons` de src/api.rs) : une œuvre qu'un musée interrogé
    /// donne lui-même et qu'un agrégateur (Wikidata, Europeana) donne aussi : même titre, même
    /// année, et la collection indiquée par l'agrégateur est ce musée. La fiche du musée reste.
    static func withoutDuplicates(_ works: [LiveWork], sources: [[String: Any]]) -> [LiveWork] {
        let fold = { (s: String) in
            folded(s).map { $0.isLetter || $0.isNumber ? String($0) : " " }.joined()
                .split(separator: " ").joined(separator: " ")
        }
        let names = sources.map { (key: $0["cle"] as? String ?? "", name: fold($0["nom"] as? String ?? "")) }
        // La clé de chaque œuvre, calculée une fois (le titre plié servait jusqu'à quatre fois).
        let keys: [String?] = works.map { w in
            guard let year = w.year else { return nil }
            let title = fold(w.title)
            return title.isEmpty ? nil : "\(title)|\(year)"
        }
        let held = Set(zip(works, keys).compactMap { w, k in k.map { "\($0)|\(w.museum)" } })
        return zip(works, keys).filter { w, k in
            guard let collection = w.provider.map(fold), collection.count >= 8, let k else { return true }
            return !names.contains { $0.key != w.museum && $0.name.contains(collection) && held.contains("\(k)|\($0.key)") }
        }.map(\.0)
    }

    /// Toutes les œuvres libres de l'artiste, demandées aux musées tous ensemble. `partial` reçoit
    /// ce qui est déjà là chaque fois qu'un musée a répondu : le plus lent ne fait pas attendre
    /// les autres.
    static func of(_ name: String, partial: (@Sendable (LiveCatalogue) async -> Void)? = nil) async -> LiveCatalogue? {
        guard let sources = await sources() else { return nil }
        let key = ArtistKey.of(name)
        let names = [name] + ArtistKey.aliases.filter { $0.value == key }.map(\.key)
        let descriptions = sources.map(Json.init)
        return await withTaskGroup(of: [LiveWork].self) { group in
            for description in descriptions {
                group.addTask { await ask(description, name: name, names: names) }
            }
            var found: [LiveWork] = []
            var result = LiveCatalogue(name: name, total: 0, works: [])
            for await list in group where !list.isEmpty {
                found += list
                result = gather(name, found, descriptions)
                await partial?(result)
            }
            return result
        }
    }

    /// Les réponses des musées réunies : sans doublons, de la plus ancienne à la plus récente.
    static func gather(_ name: String, _ found: [LiveWork], _ sources: [Json]) -> LiveCatalogue {
        var seen = Set<String>()
        let works = withoutDuplicates(found.filter { seen.insert($0.id).inserted }, sources: sources.compactMap { $0.value as? [String: Any] })
            .sorted { ($0.year ?? .max, $0.id) < ($1.year ?? .max, $1.id) }
        return LiveCatalogue(name: name, total: works.count, works: works)
    }

    private static func ask(_ description: Json, name: String, names: [String]) async -> [LiveWork] {
        guard let source = description.value as? [String: Any] else { return [] }
        let museum = source["cle"] as? String ?? ""
        let perPage = source["par_page"] as? Int ?? 100
        let pages = source["pages"] as? Int ?? 1
        let delay = TimeInterval(source["delai"] as? Int ?? 20)
        let headers = (source["entetes"] as? [String: String]) ?? [:]
        let fields = (source["champs"] as? [String: String]) ?? [:]
        var records: [Any] = []
        var ids: [String] = []
        // Une recherche limitée en pages (Chicago : 10 pages de 100) qui les a toutes remplies :
        // « au_dela », la même dans l'ordre inverse, donne les suivantes (comme src/api.rs).
        for q in names {
            var templates = [source["recherche"] as? String ?? ""]
            var m = 0
            while m < templates.count {
            var full = false
            for page in 1...max(1, pages) {
                let encoded = q.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? q
                let address = templates[m]
                    .replacingOccurrences(of: "{q}", with: encoded)
                    .replacingOccurrences(of: "{n}", with: String(perPage))
                    .replacingOccurrences(of: "{page}", with: String(page))
                    .replacingOccurrences(of: "{offset}", with: String((page - 1) * perPage))
                    .replacingOccurrences(of: "{debut}", with: String((page - 1) * perPage + 1))
                    .replacingOccurrences(of: "[", with: "%5B").replacingOccurrences(of: "]", with: "%5D")
                guard let url = URL(string: address), let data = try? await Api.data(url, headers: headers, timeout: delay),
                      let json = try? JSONSerialization.jsonObject(with: data)
                else { break }
                // Des identifiants (le Met : 500 par page au plus), puis les fiches une par une.
                if let key = source["ids"] as? String {
                    let found = (path(json, key) as? [Any]) ?? []
                    ids += found.map(text)
                    if found.count < perPage { break }
                    continue
                }
                let list = (source["liste"] as? String).map { path(json, $0) as? [Any] ?? [] } ?? (json as? [Any] ?? [])
                records += list
                if list.count < perPage { break }
                if page == pages { full = true }
            }
            if full, m == 0, let more = source["au_dela"] as? String { templates.append(more) }
            m += 1
            }
        }
        if let detail = source["detail"] as? String {
            var seen = Set<String>()
            let wanted = ids.filter { seen.insert($0).inserted }.prefix(min(source["max"] as? Int ?? 3000, 1000))
            // Seize à la fois : mille demandes lancées ensemble attendraient leur tour dans
            // URLSession, et les dernières dépasseraient leur délai avant même de partir.
            let wantedIds = Array(wanted)
            var all: [Any] = []
            for start in stride(from: 0, to: wantedIds.count, by: 16) {
                if Task.isCancelled { break }
                let batch = wantedIds[start..<min(start + 16, wantedIds.count)]
                let found = await withTaskGroup(of: Json?.self) { group in
                    for id in batch {
                        group.addTask {
                            guard let url = URL(string: detail.replacingOccurrences(of: "{id}", with: id)),
                                  let data = try? await Api.data(url, headers: headers),
                                  let json = try? JSONSerialization.jsonObject(with: data)
                            else { return nil }
                            return Json(value: json)
                        }
                    }
                    var some: [Any] = []
                    for await r in group { if let r { some.append(r.value) } }
                    return some
                }
                all += found
            }
            records = all
        }
        let required = (source["exige"] as? [String]) ?? []
        return records.compactMap { record in
            func field(_ k: String) -> Any? { fields[k].flatMap { path(record, $0) } }
            for k in required {
                let v = field(k)
                if v == nil || (v as? Bool) == false || text(v).isEmpty { return nil }
            }
            for (k, expected) in (source["egal"] as? [String: Any]) ?? [:] where text(field(k)) != text(expected) {
                return nil
            }
            var artist = text(field("artiste"))
            if let cut = source["artiste_jusqua"] as? String, let r = artist.range(of: cut) {
                artist = String(artist[..<r.lowerBound])
            }
            if !sameArtist(name, artist) {
                // Les autres noms possibles (Europeana : les libellés de ses entités).
                let others = ((field("artistes") as? [Any]) ?? []).map { v in
                    (v as? [String: Any]).map { text($0["def"]) } ?? text(v)
                }
                // Seulement quand le créateur est un identifiant (une adresse) : un photographe
                // nommé qui a photographié l'œuvre n'en est pas l'auteur.
                let identifier = artist.isEmpty || artist.hasPrefix("http")
                guard identifier, let found = others.first(where: { sameArtist(name, $0) }) else { return nil }
                artist = found
            }
            var (birth, death) = (year(field("ne")), year(field("mort")))
            if birth == nil, death == nil { (birth, death) = life(text(field("vie"))) }
            let date = text(field("date"))
            guard isFree(date: date, end: year(field("fin")), death: death, birth: birth) else { return nil }
            var values: [String: String] = [:]
            for k in fields.keys { values[k] = text(field(k)) }
            return LiveWork(
                id: "\(museum)-\(values["id"] ?? "")", title: withoutTags(values["titre"] ?? ""), date: date,
                year: year(field("annee")), medium: values["technique"] ?? "", museum: museum,
                thumbnail: fill(source["vignette"] as? String ?? "", values),
                image: fill(source["grande"] as? String ?? "", values),
                link: fill(source["lien"] as? String ?? "", values),
                provider: values["fournisseur"].flatMap { $0.isEmpty || $0.hasPrefix("http") ? nil : $0 }
            )
        }
    }
}
