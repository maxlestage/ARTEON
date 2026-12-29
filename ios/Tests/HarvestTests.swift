// Le serveur de l'application et la moisson des musées, sans réseau : les réponses des musées
// sont données par le test.

import Foundation
import Testing

@testable import ARTEON

private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

private func folder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("arteon-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// La vraie description des musées, telle que le dépôt la publie.
private func realPlan() throws -> HarvestPlan {
    try #require(HarvestPlan.parse(Data(contentsOf: root.appendingPathComponent("outils/monde/moisson.json"))))
}

/// Un musée imaginaire de `count` œuvres, deux par page.
private func plan(version: Int = 1) throws -> HarvestPlan {
    let json = """
    {"musees":[{"cle":"essai","nom":"Essai","lots":["https://essai.org/?n={n}&o={offset}"],"par_page":2,"pause":0,"version":\(version),
      "champs":{"id":"id","titre":"t","artiste":"a","date":"d","annee":"d","mort":"m","image":"i","type":"k"},
      "exige":["image"],"vignette":"https://essai.org/{image}.jpg"}],
     "categories":[["Peinture","painting"],["Estampe","\\\\bprint"]],
     "affinage":[["Estampe japonaise",["Estampe"],null,"woodblock",null]]}
    """
    return try #require(HarvestPlan.parse(Data(json.utf8)))
}

private struct Refused: Error {}

/// Le musée qui répond : `count` œuvres, et les demandes reçues.
private actor FakeMuseum {
    var count: Int
    var failAt: Int?
    private(set) var asked: [Int] = []

    init(count: Int, failAt: Int? = nil) {
        self.count = count
        self.failAt = failAt
    }

    func set(count: Int? = nil, failAt: Int?) {
        self.count = count ?? self.count
        self.failAt = failAt
    }

    func answer(_ url: URL) throws -> Data {
        let offset = Int(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "o" }?.value ?? "") ?? -1
        asked.append(offset)
        if let failAt, offset >= failAt { throw Refused() }
        let works = (offset..<max(offset, min(offset + 2, count))).map {
            #"{"id":"n \#($0)","t":"Œuvre \#($0)","a":"Monet","d":"1880","m":1926,"i":"img\#($0)","k":"Painting"}"#
        }
        return Data("[\(works.joined(separator: ","))]".utf8)
    }
}

private func harvester(_ museum: FakeMuseum, _ folder: URL, version: Int = 1, lifetime: TimeInterval = 3600) throws -> Harvester {
    Harvester(plan: try plan(version: version), files: HarvestFiles(folder: folder),
              fetch: { url, _, _ in try await museum.answer(url) }, lifetime: lifetime, retries: [])
}

@Suite struct LocalServerTests {
    /// L'adresse directe d'une image de Commons, et l'officielle en secours.
    @Test func imagesOfCommonsAreAskedDirectly() async throws {
        #expect(Commons.md5([]) == "d41d8cd98f00b204e9800998ecf8427e")
        #expect(Commons.md5(Array("The quick brown fox jumps over the lazy dog".utf8)) == "9e107d9d372bb6826bd81d3542a419d6")
        #expect(Commons.md5(Array(String(repeating: "x", count: 64).utf8)).count == 32)
        let old = try #require(URL(string: "https://commons.wikimedia.org/wiki/Special:FilePath/Paul%20Bril%20-%20Pan%20and%20Syrinx%20-%20WGA3198.jpg?width=250"))
        let direct = "https://thumb.wikimedia.org/wikipedia/commons/thumb/8/82/Paul_Bril_-_Pan_and_Syrinx_-_WGA3198.jpg/250px-Paul_Bril_-_Pan_and_Syrinx_-_WGA3198.jpg"
        #expect(Commons.direct(old)?.absoluteString == direct)
        #expect(Commons.direct(URL(string: "https://met.org/a.jpg?width=250")!) == nil)
        #expect(Commons.direct(URL(string: "https://commons.wikimedia.org/wiki/Special:FilePath/Plan.tif?width=250")!) == nil)
        actor Asked { var all: [String] = []; func add(_ url: URL) { all.append(url.host ?? "") } }
        let asked = Asked()
        let data = try await Commons.data(old) { url in
            await asked.add(url)
            if url.host == "thumb.wikimedia.org" { throw HTTPFailure(status: 429, retryAfter: 0) }
            return Data([1])
        }
        #expect(await asked.all == ["thumb.wikimedia.org", "thumb.wikimedia.org", "thumb.wikimedia.org", "commons.wikimedia.org"] && data == Data([1]))
    }

    /// Ce qui est écrit se relit tel quel : guillemets, retours, accents, années d'avant notre ère.
    @Test func writtenWorksAreReadBack() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = HarvestFiles(folder: folder)
        let works = [
            CollectionWork(id: "e-1", title: "Le \"Rêve\", \\ dit\nl'Œuvre\t\u{1}", artist: "Émile 葛飾", date: "vers 1890", year: 1890, medium: "huile",
                           category: "Peinture", origin: "Japon", imageURL: "https://e.org/a,b]1.jpg", museum: "e", thumbURL: "https://e.org/1.jpg", remoteID: "1/2"),
            CollectionWork(id: "e-2", title: "[]", artist: "", year: -562, museum: "e"),
            CollectionWork(id: "e-3", title: "Sans titre", artist: "Artiste inconnu", museum: "e", thumbURL: "https://e.org/3.jpg"),
        ]
        try files.append(works, "e", pass: 1)
        // Une écriture coupée net, puis la suite.
        let file = folder.appendingPathComponent("e-1.jsonl"), handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd(); try handle.write(contentsOf: Data("[\"e-4\",\"coup".utf8)); try handle.close()
        try files.append([CollectionWork(id: "e-5", title: "Suite", artist: "", museum: "e")], "e", pass: 1)
        let read = files.read("e", pass: 1)
        #expect(read.map(\.id) == ["e-1", "e-2", "e-3", "e-5"] && Array(read.prefix(3)) == works)
        // Et une ligne de l'ancienne écriture, avec ses barres et ses échappements.
        try Data(#"["o-1","L\u00e9g\/ende \ud83d\ude00","A","",null,"","","","","",""]"#.utf8).write(to: folder.appendingPathComponent("o-1.jsonl"))
        #expect(files.read("o", pass: 1).first?.title == "Lég/ende 😀")
    }

    /// L'atlas : chaque musée a sa ville sur la carte, et une ville n'y est qu'une fois.
    @Test func everyMuseumIsOnTheAtlas() throws {
        let museums = try realPlan().museums.enumerated().map { i, m in
            CollectionMuseum(key: m.key, name: m.name, city: m.city, site: "", color: "", licence: "", count: i, place: m.place)
        }
        #expect(museums.filter { m in
            guard let place = m.place, place.count == 2 else { return true }
            return !(-60...75).contains(place[0]) || !(-180...180).contains(place[1])
        }.map(\.key) == [])
        let cities = AtlasCity.cities(museums)
        #expect(Set(cities.map(\.id)) == Set(museums.filter { $0.count > 0 }.map(\.city)) && cities.count == Set(cities.map(\.id)).count)
        // La plus riche est dessinée la dernière ; un musée sans œuvre n'y est pas.
        #expect(cities.map(\.count) == cities.map(\.count).sorted() && !cities.contains { $0.museums.contains { $0.count == 0 } })
        #expect(cities.reduce(0) { $0 + $1.count } == museums.reduce(0) { $0 + $1.count })
        // Une liste téléchargée avant l'atlas ne dit pas où sont ses musées : on le sait par la ville.
        var old = museums
        for i in old.indices { old[i].place = nil }
        #expect(AtlasCity.cities(old).isEmpty)
        let known = Dictionary(cities.map { ($0.id, [$0.latitude, $0.longitude]) }, uniquingKeysWith: { a, _ in a })
        #expect(AtlasCity.cities(old, known: known).map(\.id) == cities.map(\.id))
        let paris = try #require(cities.first { $0.id == "Paris, France" })
        #expect(paris.museums.count > 1 && abs(paris.latitude - 48.85) < 0.1 && abs(paris.longitude - 2.35) < 0.1)
    }

    @Test func theAppServesItsOwnMuseum() throws {
        let museum = try folder(), updates = try folder()
        defer { for f in [museum, updates] { try? FileManager.default.removeItem(at: f) } }
        try FileManager.default.createDirectory(at: museum.appendingPathComponent("en/van-gogh/galerie"), withIntermediateDirectories: true)
        try Data("page".utf8).write(to: museum.appendingPathComponent("en/van-gogh/galerie/index.html"))
        try Data("ancien".utf8).write(to: museum.appendingPathComponent("a b.json"))
        var server = LocalServer(root: museum)
        let page = try #require(server.answer(Site.url("en/van-gogh/galerie/").path))
        #expect(page.data == Data("page".utf8) && page.type.hasPrefix("text/html"))
        #expect(server.answer("a b.json")?.type.hasPrefix("application/json") == true)
        #expect(server.answer("absent.jpg") == nil && server.answer("en/") == nil)
        // Rien hors du musée.
        #expect(server.answer("../\(museum.lastPathComponent)/a b.json") == nil)
        #expect(LocalServer.type(of: "wasm") == "application/wasm" && LocalServer.type(of: "js").hasPrefix("text/javascript"))
        #expect(LocalServer(root: nil).answer("a b.json") == nil)
        // Une mise à jour passe avant le fichier embarqué.
        try Data("nouveau".utf8).write(to: updates.appendingPathComponent("a b.json"))
        server.updates = updates
        #expect(server.answer("a b.json")?.data == Data("nouveau".utf8))
        #expect(server.embedded.answer("a b.json")?.data == Data("ancien".utf8))
    }

    @Test func updatesAreCheckedAndKept() async throws {
        let target = try folder()
        defer { try? FileManager.default.removeItem(at: target) }
        let good = try Data(contentsOf: root.appendingPathComponent("outils/monde/moisson.json"))
        #expect(Updates.isSound(good, "moisson.json", good))
        #expect(!Updates.isSound(Data("<html>".utf8), "sujets.json", nil))
        #expect(!Updates.isSound(Data("[]".utf8), "annuaire.json", good))
        #expect(!Updates.isSound(Data(#"{"format":2,"musees":[{"cle":"a","lots":["b"]}]}"#.utf8), "moisson.json", nil))
        let asked = FakeMuseum(count: 0)
        for _ in 0..<2 {
            await Updates.run(to: target, embedded: LocalServer(root: nil)) { url, _, _ in
                _ = try await asked.answer(url)
                return good
            }
        }
        #expect(await asked.asked.count == Updates.files.count)
        #expect(LocalServer(root: nil, updates: target).answer("monde/moisson.json")?.data == good)
    }
}

/// Ce qui a été reçu une fois reste sur l'appareil d'une visite à l'autre.
@Suite struct WorkCacheTests {
    private let image = Data([0xFF, 0xD8, 0xFF, 0xE0] + [UInt8](repeating: 7, count: 996))

    @Test func whatWasReceivedIsKept() throws {
        let target = try folder()
        defer { try? FileManager.default.removeItem(at: target) }
        let record = Data("[\(String(repeating: "1,", count: 900))1]".utf8), empty = Data("[]".utf8), now = Date()
        let cache = WorkCache(folder: target)
        cache.put("https://a/1.jpg", image, now: now)
        cache.put("https://a/fiche", record, now: now)
        cache.put("https://a/vide", empty, now: now)
        cache.put("https://a/erreur", Data("<html>".utf8), now: now)
        cache.put("https://a/coupe", Data("[1, 2".utf8), now: now)
        // Une autre visite, plus tard.
        let again = WorkCache(folder: target)
        #expect(again.get("https://a/1.jpg", now: now)?.data == image && again.get("https://a/fiche", now: now)?.data == record)
        #expect(again.get("https://a/erreur") == nil && again.get("https://a/coupe") == nil && again.get("https://a/2.jpg") == nil)
        let day = 24.0 * 3600
        #expect(again.get("https://a/vide", now: now + 2 * day)?.fresh == false && again.get("https://a/fiche", now: now + 2 * day)?.fresh == true)
        #expect(again.get("https://a/fiche", now: now + 31 * day)?.fresh == false && again.get("https://a/1.jpg", now: now + 900 * day)?.fresh == true)
        #expect(again.size() > 2000)
        again.erase()
        #expect(again.size() == 0 && again.get("https://a/1.jpg") == nil)
    }

    @Test func theOldestLeavesFirst() throws {
        let target = try folder()
        defer { try? FileManager.default.removeItem(at: target) }
        let cache = WorkCache(folder: target, limit: 5000), start = Date(timeIntervalSince1970: 1_700_000_000)
        for i in 0..<8 { cache.put("\(i)", image, now: start + Double(i)) }
        // La première vient de resservir.
        _ = cache.get("0", now: start + 2 * 24 * 3600)
        cache.trim()
        #expect(cache.size() <= 5000)
        #expect((0..<8).filter { cache.get("\($0)") != nil } == [0, 5, 6, 7])
    }

    @Test func aKeptAnswerIsNotAskedAgainAndServesOffline() async throws {
        actor Museum {
            private(set) var asked = 0
            func answer(_ data: Data?) throws -> Data {
                asked += 1
                guard let data else { throw URLError(.notConnectedToInternet) }
                return data
            }
        }
        let target = try folder()
        defer { try? FileManager.default.removeItem(at: target) }
        let cache = WorkCache(folder: target), museum = Museum(), url = try #require(URL(string: "https://a/1.jpg"))
        cache.put(url.absoluteString, image)
        #expect(try await Api.data(url, cache: cache) { try await museum.answer(nil) } == image)
        #expect(await museum.asked == 0)
        // Une fiche trop ancienne : redemandée, mais elle sert encore si le musée ne répond pas.
        let old = try #require(URL(string: "https://a/fiche")), record = Data("[1]".utf8)
        cache.put(old.absoluteString, record, now: Date() - 90 * 24 * 3600)
        #expect(try await Api.data(old, cache: cache) { try await museum.answer(nil) } == record)
        #expect(try await Api.data(old, cache: cache) { try await museum.answer(Data("[2]".utf8)) } == Data("[2]".utf8))
        #expect(await museum.asked == 2)
    }
}

@Suite struct HarvestTests {
    @Test func everyWorkOfAMuseumIsCollectedAndKept() async throws {
        let target = try folder()
        defer { try? FileManager.default.removeItem(at: target) }
        let museum = FakeMuseum(count: 5)
        let h = try harvester(museum, target)
        #expect(h.isNeeded())
        await h.run { _ in }
        let works = h.collected().works
        #expect(works.map(\.title) == (0..<5).map { "Œuvre \($0)" })
        #expect(works[1].id == "essai-n-1" && works[1].remoteID == "n 1")
        #expect(works[1].year == 1880 && works[1].category == "Peinture" && works[1].thumbURL == "https://essai.org/img1.jpg")
        #expect(h.collected().museums.map(\.count) == [5])
        // Finie : rien n'est redemandé avant longtemps.
        #expect(!h.isNeeded())
        await h.run { _ in }
        #expect(await museum.asked == [0, 2, 4])
    }

    @Test func anInterruptedHarvestResumes() async throws {
        let target = try folder()
        defer { try? FileManager.default.removeItem(at: target) }
        let museum = FakeMuseum(count: 6, failAt: 4)
        let h = try harvester(museum, target)
        await h.run { _ in }
        #expect(h.collected().works.count == 4 && h.isNeeded())
        await museum.set(failAt: nil)
        await h.run { _ in }
        #expect(h.collected().works.count == 6 && !h.isNeeded())
        #expect(await museum.asked == [0, 2, 4, 4, 6])
    }

    /// Un serveur qui demande de ralentir n'est plus sollicité pour ses autres musées.
    @Test func aBusyServerIsLeftAlone() async throws {
        actor Busy {
            private(set) var asked = 0
            func answer() throws -> Data { asked += 1; throw HTTPFailure(status: 429) }
        }
        let target = try folder()
        defer { try? FileManager.default.removeItem(at: target) }
        var plan = try plan()
        var second = plan.museums[0]
        second.key = "essai-2"
        plan.museums.append(second)
        let server = Busy()
        let h = Harvester(plan: plan, files: HarvestFiles(folder: target), fetch: { _, _, _ in try await server.answer() }, retries: [0])
        await h.run { _ in }
        #expect(await server.asked == 2 && h.isNeeded())
    }

    /// Une liste pas encore publiée n'est demandée qu'une fois, n'arrête pas les autres musées, et
    /// arrive à l'ouverture suivante.
    @Test func aListNotPublishedYetIsAskedAgainNextTime() async throws {
        actor Lists {
            private(set) var asked = 0
            private var published = false
            func publish() { published = true }
            func answer(_ url: URL) throws -> Data {
                asked += 1
                if !published, url.absoluteString.contains("attendue") { throw HTTPFailure(status: 404) }
                return Data(#"[{"id":"1","t":"T","a":"Monet","d":"1880","m":1926,"i":"i","k":"Painting"}]"#.utf8)
            }
        }
        let target = try folder()
        defer { try? FileManager.default.removeItem(at: target) }
        var plan = try plan()
        var waiting = plan.museums[0]
        waiting.key = "attendue"
        waiting.lots = waiting.lots.map { $0 + "&attendue" }
        plan.museums.insert(waiting, at: 0)
        let lists = Lists()
        let h = Harvester(plan: plan, files: HarvestFiles(folder: target), fetch: { url, _, _ in try await lists.answer(url) }, retries: [0, 0])
        await h.run { _ in }
        #expect(await lists.asked == 1 + plan.museums[1].lots.count)
        #expect(h.collected().museums.map(\.key) == [plan.museums[1].key] && h.isNeeded())
        await lists.publish()
        await h.run { _ in }
        #expect(h.collected().museums.count == 2 && !h.isNeeded())
    }

    /// Une liste gardée n'est retéléchargée que si son empreinte a changé.
    @Test func anUnchangedListIsNotDownloadedAgain() async throws {
        actor Lists {
            private(set) var pages = 0, summaries = 0
            var content: String? = "a"
            func set(_ content: String?) { self.content = content }
            func answer(_ url: URL) throws -> Data {
                if url.lastPathComponent == "etat.json" {
                    summaries += 1
                    return Data((content.map { #"{"essai":{"date":"2026-12-27","oeuvres":1,"contenu":"\#($0)"}}"# } ?? "{}").utf8)
                }
                pages += 1
                return Data(#"[{"id":"1","t":"\#(content ?? "")","a":"Monet","d":"1880","m":1926,"i":"i","k":"Painting"}]"#.utf8)
            }
        }
        let target = try folder()
        defer { try? FileManager.default.removeItem(at: target) }
        var plan = try plan()
        plan.museums[0].summary = "https://essai.org/etat.json"
        let lists = Lists()
        // `lifetime: 0` : à vérifier à chaque ouverture.
        let h = Harvester(plan: plan, files: HarvestFiles(folder: target), fetch: { url, _, _ in try await lists.answer(url) }, lifetime: 0, retries: [])
        await lists.set(nil)
        await h.run { _ in }
        #expect(await lists.pages == 0)
        await lists.set("a")
        for _ in 0..<3 { await h.run { _ in } }
        #expect(await lists.pages == 1)
        #expect(await lists.summaries == 4)
        #expect(h.collected().works.map(\.title) == ["a"])
        await lists.set("b")
        await h.run { _ in }
        #expect(await lists.pages == 2)
        #expect(h.collected().works.map(\.title) == ["b"])
    }

    /// Application ouverte : les empreintes sont relues toutes les quelques minutes, une liste
    /// refaite arrive aussitôt, et seules ses œuvres nouvelles sont annoncées.
    @Test func aNewListArrivesLive() async throws {
        actor Lists {
            private(set) var pages: [String] = [], summaries = 0
            var ids = ["1", "2"], online = true
            func set(_ ids: [String]? = nil, online: Bool = true) { (self.ids, self.online) = (ids ?? self.ids, online) }
            func answer(_ url: URL) throws -> Data {
                guard online else { throw Refused() }
                if url.lastPathComponent == "etat.json" {
                    summaries += 1
                    return Data(#"{"essai":{"oeuvres":\#(ids.count),"contenu":"v\#(ids.count)"}}"#.utf8)
                }
                pages.append(url.absoluteString)
                let offset = Int(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "o" }?.value ?? "") ?? 0
                let rows = ids.dropFirst(offset).prefix(2).map { #"{"id":"\#($0)","t":"T","a":"Monet","d":"1880","m":1926,"i":"i","k":"Painting"}"# }
                return Data("[\(rows.joined(separator: ","))]".utf8)
            }
        }
        actor Last {
            var progress = HarvestProgress()
            func set(_ p: HarvestProgress) { progress = p }
        }
        let target = try folder()
        defer { try? FileManager.default.removeItem(at: target) }
        var plan = try plan()
        plan.museums[0].summary = "https://essai.org/etat.json"
        plan.museums[0].days = 1
        let lists = Lists()
        var h = Harvester(plan: plan, files: HarvestFiles(folder: target), fetch: { url, _, _ in try await lists.answer(url) }, retries: [])
        func visit() async -> HarvestProgress {
            let last = Last()
            await h.run { await last.set($0) }
            return await last.progress
        }
        var p = await visit()
        #expect(p.received == 2 && p.answered && p.museum == "Essai" && Set(p.latest.map(\.id)) == ["essai-1", "essai-2"])
        #expect(!h.isNeeded())
        // En direct : vérifiée de nouveau, sans rien redemander d'autre.
        h.listAge = 0
        let before = await lists.pages.count
        #expect(h.isNeeded())
        p = await visit()
        #expect(p.pages == 0 && p.received == 0 && p.answered && p.stopped.isEmpty)
        #expect(await lists.pages.count == before)
        // Hors connexion : rien n'est perdu ni redemandé.
        await lists.set(online: false)
        p = await visit()
        #expect(!p.answered && p.pages == 0 && h.collected().works.count == 2)
        // La liste s'agrandit : une seule œuvre est nouvelle, et l'adresse porte l'empreinte.
        await lists.set(["1", "2", "3"])
        p = await visit()
        #expect(p.received == 1 && p.pages == 2 && p.latest.map(\.id) == ["essai-3"])
        #expect(await lists.pages.last?.hasSuffix("empreinte=v3-3") == true)
        #expect(h.collected().works.count == 3)
    }

    /// Ce que l'écran montre en direct : le total, les dernières arrivées, celles du jour, l'heure
    /// de la visite ; et l'index n'est refait que s'il y a du nouveau.
    @MainActor @Test func theScreenFollowsTheMuseums() async throws {
        let target = try folder()
        defer { try? FileManager.default.removeItem(at: target) }
        let suite = "arteon-essai-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        actor Lists {
            var count = 3, online = true
            func set(_ count: Int, online: Bool = true) { (self.count, self.online) = (count, online) }
            func answer(_ url: URL) throws -> Data {
                guard online else { throw Refused() }
                if url.lastPathComponent == "etat.json" { return Data(#"{"essai":{"oeuvres":\#(count),"contenu":"v"}}"#.utf8) }
                let offset = Int(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "o" }?.value ?? "") ?? 0
                let rows = (offset..<max(offset, min(offset + 2, count))).map { #"{"id":"\#($0)","t":"T","a":"Monet","d":"1880","m":1926,"i":"i","k":"Painting"}"# }
                return Data("[\(rows.joined(separator: ","))]".utf8)
            }
        }
        var plan = try plan()
        plan.museums[0].summary = "https://essai.org/etat.json"
        plan.museums[0].days = 0
        let lists = Lists()
        let source = CatalogueStore.Source(files: HarvestFiles(folder: target), plan: plan, fetch: { url, _, _ in try await lists.answer(url) })
        let store = CatalogueStore(defaults: defaults, source: source)
        await store.loadCollections()
        #expect(store.harvested == 3 && store.collections?.count == 3 && store.arrivedToday == 3 && store.arrivals.count == 3)
        #expect(store.checkedAt != nil && !store.offline && !store.loadingCollections)
        // Rien de neuf : le même index, une nouvelle heure.
        func place() -> ObjectIdentifier? { store.collections.map { ObjectIdentifier($0.collections.works.packed) } }
        let (index, checked) = (place(), try #require(store.checkedAt))
        await store.loadCollections()
        #expect(place() == index)
        #expect(try #require(store.checkedAt) > checked)
        // Deux œuvres de plus.
        await lists.set(5)
        await store.loadCollections()
        #expect(store.harvested == 5 && store.collections?.count == 5 && store.arrivedToday == 5 && place() != index)
        #expect(store.arrivals.prefix(2).map(\.id).sorted() == ["essai-3", "essai-4"])
        // Hors connexion.
        await lists.set(5, online: false)
        await store.loadCollections()
        #expect(store.offline && store.harvested == 5 && store.collections?.count == 5)
        // À la prochaine ouverture, le total et les dernières arrivées sont là tout de suite.
        let next = CatalogueStore(defaults: defaults, source: source)
        #expect(next.harvested == 5 && next.arrivedToday == 5)
        await next.loadCollections()
        #expect(next.arrivals.map(\.id) == store.arrivals.map(\.id))
        #expect(next.museumTotal == store.museumTotal && next.artistTotal == store.artistTotal && store.museumTotal > 0)
    }

    /// Un serveur qui demande de ralentir est laissé tranquille.
    @Test func aRestingServerIsNotAsked() async throws {
        let target = try folder()
        defer { try? FileManager.default.removeItem(at: target) }
        let museum = FakeMuseum(count: 3)
        var h = try harvester(museum, target)
        h.resting = [h.plan.museums[0].host]
        #expect(!h.isNeeded())
        await h.run { _ in }
        #expect(await museum.asked.isEmpty)
    }

    /// Les listes, refaites chaque semaine sur GitHub, sont vérifiées chaque jour ; pas les musées
    /// interrogés directement.
    @Test func listsAreCheckedEveryDay() async throws {
        for m in try realPlan().museums {
            let list = m.lots[0].contains("/listes/")
            #expect((m.days == 1) == list && (m.summary != nil) == list, "\(m.key)")
        }
        let target = try folder()
        defer { try? FileManager.default.removeItem(at: target) }
        var h = try harvester(FakeMuseum(count: 3), target, lifetime: 30 * 24 * 3600)
        await h.run { _ in }
        let later = Date().addingTimeInterval(8 * 24 * 3600)
        #expect(!h.isNeeded(now: later))
        h.plan.museums[0].days = 7
        #expect(!h.isNeeded() && h.isNeeded(now: later))
    }

    @Test func theYearOfAFullDateIsNotItsDay() {
        #expect(HarvestMuseum.year("1 April 1830") == 1830)
        #expect(HarvestMuseum.year("[between 1800 and 1899?]") == 1800)
        #expect(HarvestMuseum.year("1st century") == 50)
        #expect(HarvestMuseum.year("-562") == -562)
    }

    @Test func namesWrittenBackwardsAreTurned() {
        #expect(HarvestMuseum.ordered("Scheidl, Franz Anton von, 1731-1801.") == "Franz Anton von Scheidl")
        #expect(HarvestMuseum.ordered("Depannemaeker, Pierre Joseph, active 1885.") == "Pierre Joseph Depannemaeker")
        #expect(HarvestMuseum.ordered("Dickson, R. W.") == "R. W. Dickson")
        #expect(HarvestMuseum.ordered("Hoola, Berthe van Nooten.") == "Berthe van Nooten Hoola")
        #expect(HarvestMuseum.ordered("John Curtis") == "John Curtis")
        #expect(HarvestMuseum.ordered("1885 Society") == "1885 Society")
        #expect(HarvestMuseum.ordered("") == "")
    }

    /// Le musée demande d'attendre : on attend au moins ce délai, et une trop longue attente
    /// remet la suite à la prochaine fois.
    @Test func theDelayAskedByAMuseumIsRespected() async throws {
        actor Limited {
            let delay: Double
            private(set) var asked: [Date] = []
            init(delay: Double) { self.delay = delay }
            func answer() throws -> Data {
                asked.append(Date())
                if asked.count == 1 { throw HTTPFailure(status: 429, retryAfter: delay) }
                return Data(#"[{"id":"1","t":"T","a":"Monet","d":"1880","m":1926,"i":"i","k":"Painting"}]"#.utf8)
            }
        }
        for (delay, answers) in [(0.4, 2), (3600.0, 1)] {
            let target = try folder()
            defer { try? FileManager.default.removeItem(at: target) }
            let museum = Limited(delay: delay)
            let h = Harvester(plan: try plan(), files: HarvestFiles(folder: target),
                              fetch: { _, _, _ in try await museum.answer() }, lifetime: 3600, retries: [0])
            await h.run { _ in }
            let asked = await museum.asked
            #expect(asked.count == answers)
            if asked.count == 2 { #expect(asked[1].timeIntervalSince(asked[0]) >= delay) }
        }
    }

    @Test func aNewHarvestReplacesTheOldOneOnlyWhenComplete() async throws {
        let target = try folder()
        defer { try? FileManager.default.removeItem(at: target) }
        let museum = FakeMuseum(count: 6)
        await (try harvester(museum, target)).run { _ in }
        // Un mois plus tard, le musée s'arrête en route : l'ancienne moisson reste entière.
        let old = try harvester(museum, target, lifetime: 0)
        await museum.set(failAt: 2)
        await old.run { _ in }
        #expect(old.collected().works.count == 6)
        // Il ne rend presque plus rien : on garde l'ancienne aussi.
        await museum.set(count: 1, failAt: nil)
        await old.run { _ in }
        #expect(old.collected().works.count == 6)
        // Une œuvre de plus : la nouvelle la remplace.
        await museum.set(count: 7, failAt: nil)
        await old.run { _ in }
        #expect(old.collected().works.count == 7)
    }

    @Test func aBrokenLineIsSkipped() throws {
        let target = try folder()
        defer { try? FileManager.default.removeItem(at: target) }
        let files = HarvestFiles(folder: target)
        let work = CollectionWork(id: "met-1", title: "Un", artist: "Monet", museum: "met")
        try files.append([work], "met", pass: 1)
        let file = target.appendingPathComponent("met-1.jsonl")
        try (Data(contentsOf: file) + Data(#"["met-2","De"#.utf8)).write(to: file)
        var next = work
        next.id = "met-3"
        try files.append([next], "met", pass: 1)
        #expect(files.read("met", pass: 1).map(\.id) == ["met-1", "met-3"])
        #expect(files.size() > 0)
        files.erase()
        #expect(files.read("met", pass: 1).isEmpty)
    }

    @Test func theRealMuseumsAreDescribed() throws {
        let plan = try realPlan()
        #expect(plan.museums.count >= 7)
        #expect(Set(plan.museums.map(\.key)).count == plan.museums.count)
        for museum in plan.museums {
            let country = museum.city.components(separatedBy: ", ").last ?? ""
            #expect(localizedCountry(country, in: .en) != nil, "\(museum.key) : pays inconnu, \(country)")
        }
        #expect(localizedCountry("Chine", in: .en) == "China" && localizedCountry("Chine", in: .fr) == "Chine")
        for m in plan.museums {
            for lot in m.lots {
                let address = lot.replacingOccurrences(of: "{n}", with: "10").replacingOccurrences(of: "{offset}", with: "0").replacingOccurrences(of: "{page}", with: "1")
                    .replacingOccurrences(of: "{apres}", with: "0")
                #expect(URL(string: address)?.scheme == "https", "\(m.key) : \(address)")
                #expect(!address.contains("{"), "\(m.key) : \(address)")
            }
            #expect(m.fields["id"] != nil && m.fields["titre"] != nil && !m.thumbnail.isEmpty && !m.licence.isEmpty)
            // L'image en grand vient de la fiche, ou de la moisson.
            #expect(m.record != nil || m.large != nil, "\(m.key)")
        }
        // Aucun appareil ne fait les longues requêtes de Wikidata : GitHub les prépare.
        #expect(!plan.museums.contains { $0.lots.contains { $0.contains("wikidata.org") } })
        #expect(plan.museum("met")?.lots == ["https://raw.githubusercontent.com/maxlestage/ARTEON/listes/met/{offset}.json"])
    }

    /// Une liste préparée par outils/listes_wikidata.py : des lignes sans noms de champs.
    @Test func aWeeklyListIsRead() throws {
        let louvre = try #require(try realPlan().museum("louvre"))
        let data = Data("""
        {"oeuvres":[
        ["Q12418","Mona Lisa","Leonardo da Vinci","1452","1519","1503","1516","painting","oil paint","Mona%20Lisa.jpg"],
        ["Q2","Trop récente","X","1900","1980","1925","1925","painting","","b.jpg"],
        ["Q3","Sans image","Y","","","1700","1700","painting","",""],
        ["Q4","Buste","","","","","","sculpture","marble","c.jpg"]
        ]}
        """.utf8)
        let page = try #require(louvre.page(data, try plan().categories))
        #expect(page.received == 4 && page.works.map(\.id) == ["louvre-Q12418", "louvre-Q4"])
        let work = page.works[0]
        #expect(work.artist == "Leonardo da Vinci" && work.year == 1503 && work.category == "Peinture")
        #expect(work.thumbURL == "https://commons.wikimedia.org/wiki/Special:FilePath/Mona%20Lisa.jpg?width=250")
        #expect(work.imageURL == "https://commons.wikimedia.org/wiki/Special:FilePath/Mona%20Lisa.jpg?width=1280")
        #expect(louvre.page(Data(#"{"oeuvres":[]}"#.utf8), try plan().categories)?.received == 0)
    }

    /// Les données ouvertes du Rijksmuseum : ses types sont en partie en néerlandais.
    @Test func theRijksmuseumIsRead() throws {
        let rijks = try #require(try realPlan().museum("rijks"))
        let data = Data("""
        {"oeuvres":[
        ["200439821","Boerenvrouw staand bij een haard","Emanuel Samson van Beever","1876","1912","1886","1912","print","paper, etching, aquatint","BpETz","","1886–1912"],
        ["1","Schets","","","","1700","1750","schetsboekblad","paper","a","","1700–1750"],
        ["2","Penning","","","","1700","1700","erepenning","silver","b","Amsterdam","1700"]
        ]}
        """.utf8)
        let rules = CategoryRules(["categories": [["Dessin", "drawing"], ["Monnaies et médailles", "coin|medal"]]])
        let works = try #require(rijks.page(data, rules)).works
        #expect(works.map(\.id) == ["rijks-200439821", "rijks-1", "rijks-2"])
        #expect(works[0].date == "1886–1912" && works[0].thumbURL == "https://iiif.micr.io/BpETz/full/250,/0/default.jpg")
        #expect(works[0].imageURL == "https://iiif.micr.io/BpETz/full/%5E1280,/0/default.jpg")
        #expect(works[1].category == "Dessin" && works[2].category == "Monnaies et médailles")
    }

    @Test func aRealAnswerIsReadAndFiltered() throws {
        let chicago = try #require(try realPlan().museum("chicago"))
        let rules = try plan().categories
        let data = Data("""
        {"oeuvres":[
          {"id":28560,"title":"The Bedroom","artist_title":"Vincent van Gogh","artist_display":"Vincent van Gogh (Dutch, 1853–1890)","medium_display":"Oil on canvas","date_display":"1889","date_start":1889,"date_end":1889,"artwork_type_title":"Painting","image_id":"abc"},
          {"id":2,"title":"<em>Vase</em>","artist_title":null,"artist_display":"Greek","date_display":"490-480 BCE","date_start":-490,"date_end":-480,"image_id":"def"},
          {"id":3,"title":"Trop récente","artist_title":"X","artist_display":"American, 1900–1980","date_display":"1925","date_start":1925,"date_end":1925,"image_id":"ghi"},
          {"id":4,"title":"Sans image","artist_title":"Y","date_display":"1700","image_id":null}]}
        """.utf8)
        let page = try #require(chicago.page(data, rules))
        #expect(page.received == 4 && page.last.isEmpty)
        // Un musée qui donne la page suivante d'après la dernière œuvre reçue.
        var followed = chicago
        followed.cursor = "id"
        #expect(followed.page(data, rules)?.last == "4")
        // La technique sert à la section « Techniques », même si le musée a une fiche où la relire.
        #expect(page.works[0].medium == "Oil on canvas" && page.works[1].medium == nil)
        #expect(page.works.map(\.id) == ["chicago-28560", "chicago-2"])
        #expect(page.works[0].category == "Peinture" && page.works[0].imageURL == nil)
        #expect(page.works[1].origin == nil)
        #expect(page.works[1].title == "Vase" && page.works[1].artist == "Artiste inconnu" && page.works[1].year == -490)
        #expect(chicago.page(Data("<html>".utf8), rules) == nil && chicago.page(Data(#"{"erreur":1}"#.utf8), rules) == nil)
        // Le détail d'une œuvre, avec son image en grand.
        let record = try #require(chicago.record)
        let detail = Data(#"{"data":{"medium_display":"Oil on canvas","dimensions":"73 × 92 cm","description":null,"short_description":"<p>His room.</p>","image_id":"abc"}}"#.utf8)
        let full = CollectionDetails.apply(detail, record, to: page.works[0])
        #expect(full.medium == "Oil on canvas" && full.text == "His room." && full.imageURL?.contains("/abc/full/843,/") == true)
    }

    @Test func rolesAreRemovedFromArtists() {
        #expect(HarvestMuseum.withoutRole("Silversmith: Paul Revere, Jr.") == "Paul Revere, Jr.")
        #expect(HarvestMuseum.withoutRole("Chief designer: Louis Sullivan") == "Louis Sullivan")
        for name in ["Hiroshige", "Master of the Prayer Book: Bruges", "Editor: "] { #expect(HarvestMuseum.withoutRole(name) == name) }
    }

    @Test func unknownArtistsAreNotNames() {
        for name in ["Unknown", "Artist unknown", "Unknown Maker", "Unidentified", "Anonymous", "Ubekendt KKS", "Ubekendt slutningen af 1700-tallet"] {
            #expect(HarvestMuseum.unknown(name) == "", "\(name)")
        }
        #expect(HarvestMuseum.unknown("Unidentified artist, Italy (Florence)") == "Italy Florence")
        #expect(HarvestMuseum.unknown("Unknown Florentine") == "Florentine")
        #expect(HarvestMuseum.unknown("Ubekendt dansk") == "Danish")
        for name in ["Anonymous Master M. Z.", "Rembrandt van Rijn", "Abraham Rademaker", "Artist Smith", ""] { #expect(HarvestMuseum.unknown(name) == nil, "\(name)") }
    }

    @Test func categoriesAreRefined() throws {
        let rules = try plan().categories
        #expect(rules.category(type: "Print", technique: "color woodblock print", title: "La Vague", origin: "Japan") == "Estampe japonaise")
        #expect(rules.category(type: "Print", technique: "etching", title: "Melencolia", origin: "") == "Estampe")
        #expect(rules.category(type: "", technique: "", title: "Painting", origin: "") == "Autres objets")
    }
}
