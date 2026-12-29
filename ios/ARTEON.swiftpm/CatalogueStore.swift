// Le musée de l'application : le catalogue embarqué (LocalServer.swift), les collections du
// monde que l'application récupère elle-même chez les musées (Harvest.swift), et les choix du
// visiteur : favoris, œuvres vues, réglages, score du jeu. Aucun serveur d'ARTEON.

import Foundation
import Observation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Les adresses du musée embarqué, servies par l'application elle-même.
enum Site {
    static let base = URL(string: "\(LocalServer.scheme)://musee/")!

    /// L'adresse complète d'un chemin du musée (`tableaux/van-gogh/iris.jpg`).
    static func url(_ path: String) -> URL {
        URL(string: path, relativeTo: base)?.absoluteURL ?? base
    }
}

@MainActor
@Observable
final class CatalogueStore {
    enum Phase {
        case loading
        case ready(Catalogue)
        case failed(String)
    }

    private(set) var phase: Phase = .loading
    private(set) var index: MuseumIndex?
    /// Les collections du monde (des dizaines de milliers d'œuvres), lues après le musée.
    private(set) var collections: CollectionIndex?
    /// Les thèmes, les techniques, les siècles, les musées et les expositions, avec les œuvres du
    /// monde : refaits à chaque index des collections.
    private(set) var sections = Sections.empty
    /// Tous les artistes : ceux des expositions et ceux des collections du monde. Compté avec les
    /// index, sans recopier leurs dizaines de milliers de clés à chaque affichage.
    var artistTotal: Int {
        // À l'ouverture, en attendant l'index : le compte de la dernière visite.
        guard let world = collections?.artistKeys else { return max(defaults.integer(forKey: Keys.artists), index?.artistKeys.count ?? 0) }
        return world.count + (index?.artistKeys ?? []).count { !world.contains($0) }
    }
    /// Les musées du monde dont l'application a des œuvres.
    var museumTotal: Int { collections?.collections.museums.count ?? defaults.integer(forKey: Keys.museums) }
    private var plan: SectionPlan?
    /// Les fichiers dont vient `plan`.
    private var planned: [Data?] = []
    private var relating: Task<Void, Never>?
    private var relatedAt = Date.distantPast
    /// Les expositions éphémères de la semaine, composées avec ces collections, et leur dernier jour.
    private(set) var weekly: [WeeklyShow] = []
    private(set) var weekEnd = Date()
    private(set) var favorites: [WorkKey] = []
    /// Les œuvres regardées, la plus récente d'abord.
    private(set) var history: [WorkKey] = []
    /// Le meilleur score du jeu.
    var quizBest: Int {
        didSet { defaults.set(quizBest, forKey: Keys.quizBest) }
    }

    private let defaults: UserDefaults

    private enum Keys {
        static let favorites = "favoris"
        static let history = "historique"
        static let quizBest = "meilleurScore"
        static let collected = "oeuvresGardees"
        static let arrivals = "dernieresArrivees"
        static let day = "jourDesArrivees"
        static let dayCount = "arriveesDuJour"
        static let artists = "artistesConnus"
        static let museums = "museesConnus"
    }

    /// D'où viennent les œuvres : dans les tests, un dossier et des musées d'essai.
    struct Source: Sendable {
        var files = HarvestFiles.standard
        /// `nil` : la description des musées de l'application, tenue à jour.
        var plan: HarvestPlan?
        var fetch: Harvester.Fetch = { try await Api.network($0, headers: $1, timeout: $2, background: true) }
    }
    private let source: Source

    init(defaults: UserDefaults = .standard, source: Source = Source()) {
        self.defaults = defaults
        self.source = source
        favorites = (defaults.stringArray(forKey: Keys.favorites) ?? []).compactMap(WorkKey.init)
        history = (defaults.stringArray(forKey: Keys.history) ?? []).compactMap(WorkKey.init)
        quizBest = defaults.integer(forKey: Keys.quizBest)
        harvested = defaults.integer(forKey: Keys.collected)
        (arrivalsDay, arrivedThatDay) = (defaults.integer(forKey: Keys.day), defaults.integer(forKey: Keys.dayCount))
    }

    var catalogue: Catalogue? {
        if case .ready(let c) = phase { c } else { nil }
    }

    /// Ouvre le musée embarqué, puis les collections du monde.
    func load() async {
        if catalogue == nil {
            phase = .loading
            do {
                let catalogue = try await Self.decode(try await Api.museum(AppLanguage.current.catalogueFile))
                index = await Task.detached(priority: .userInitiated) { MuseumIndex(catalogue) }.value
                await planSections(catalogue)
                phase = .ready(catalogue)
            } catch {
                phase = .failed(L("Le musée embarqué est absent ou illisible : réinstallez ARTEON.",
                                  "The built-in museum is missing or unreadable: please reinstall ARTEON.",
                                  "El museo integrado falta o no se puede leer: vuelva a instalar ARTEON.") + " (\(error.localizedDescription))")
                return
            }
        }
        await loadCollections()
    }

    /// Prépare les sections, au lancement, puis quand leurs mots ont changé (sinon rien n'est refait).
    @discardableResult
    private func planSections(_ catalogue: Catalogue) async -> Bool {
        guard let index else { return false }
        let done = await Task.detached(priority: .userInitiated) { [collections, planned] () -> (SectionPlan, Sections?, [Data?])? in
            let files = ["monde/sections.json", "monde/liens_expositions.json"].map { LocalServer.shared.answer($0)?.data }
            guard files != planned else { return nil }
            let plan = SectionPlan(index, catalogue, lexicon: files[0].flatMap(SectionLexicon.parse) ?? SectionLexicon(), links: files[1])
            return (plan, collections == nil ? Sections(plan) : nil, files)
        }.value
        guard let (plan, sections, files) = done else { return false }
        (self.plan, planned) = (plan, files)
        if let sections { self.sections = sections }
        return true
    }

    // MARK: Les collections du monde

    /// Les collections sont-elles en train d'arriver, ou les musées n'ont-ils pas répondu ?
    private(set) var loadingCollections = false
    private(set) var collectionsError = false
    /// Les œuvres gardées sur l'appareil, au fil de la moisson, et où en est chaque musée.
    private(set) var harvested = 0
    private(set) var harvest = HarvestProgress()
    private var harvesting: Task<Void, Never>?

    /// Les œuvres du monde sont-elles encore en préparation : l'index se fait, à l'ouverture ?
    var preparingWorld: Bool { collections == nil && loadingCollections }
    /// Et celles des expositions, rattachées un peu plus tard ?
    var preparingExhibitions: Bool { preparingWorld || (collections?.related.isEmpty == true && plan != nil) }

    // MARK: En direct

    /// Le temps entre deux visites aux musées, tant que l'application est ouverte. Une visite sans
    /// nouveauté ne demande que deux petits fichiers (les empreintes des listes).
    static let liveInterval: TimeInterval = 5 * 60
    /// La dernière fois que les musées ont répondu, et s'ils n'ont pas répondu depuis.
    private(set) var checkedAt: Date?
    private(set) var offline = false
    /// Les dernières œuvres arrivées, la plus récente d'abord.
    private(set) var arrivals: [CollectionWork] = []
    private var arrivalsDay = 0
    private var arrivedThatDay = 0
    /// Les serveurs qui ont demandé de ralentir, et jusqu'à quand les laisser tranquilles.
    private var resting: [String: Date] = [:]

    private static var today: Int { Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0 }
    /// Les œuvres arrivées aujourd'hui.
    var arrivedToday: Int { arrivalsDay == Self.today ? arrivedThatDay : 0 }

    /// Suit les musées tant que l'application est ouverte.
    func followLive() async {
        while !Task.isCancelled {
            if catalogue != nil { await loadCollections() }
            try? await Task.sleep(for: .seconds(catalogue == nil ? 1 : Self.liveInterval))
        }
    }

    private func arrived(_ progress: HarvestProgress, since before: HarvestProgress) {
        let new = progress.received - before.received
        guard new > 0 else { return }
        if arrivalsDay != Self.today { (arrivalsDay, arrivedThatDay) = (Self.today, 0) }
        arrivedThatDay += new
        var seen = Set<String>()
        arrivals = Array((progress.latest + arrivals).filter { seen.insert($0.id).inserted }.prefix(HarvestProgress.shown))
    }

    private func keepArrivals() {
        defaults.set(harvested, forKey: Keys.collected)
        if collections != nil {
            defaults.set(artistTotal, forKey: Keys.artists)
            defaults.set(museumTotal, forKey: Keys.museums)
        }
        defaults.set(arrivalsDay, forKey: Keys.day)
        defaults.set(arrivedThatDay, forKey: Keys.dayCount)
        if !arrivals.isEmpty { defaults.set(arrivals.map(\.id), forKey: Keys.arrivals) }
    }

    /// Les collections gardées sur l'appareil tout de suite, puis la suite de la moisson chez
    /// les musées, en arrière-plan. Sans effet si elle est déjà en cours.
    func loadCollections() async {
        guard harvesting == nil else { return }
        let task = Task {
            await runHarvest()
            harvesting = nil
        }
        harvesting = task
        await task.value
    }

    /// Arrête la moisson et attend qu'elle n'écrive plus ; elle reprendra au même endroit.
    func stopCollections() async {
        guard let harvesting else { return }
        harvesting.cancel()
        await harvesting.value
    }

    private func runHarvest() async {
        var known = source.plan
        if known == nil { known = await MuseumMemo.shared.plan() }
        guard let known else { collectionsError = true; return }
        var harvester = Harvester(plan: known, files: source.files, fetch: source.fetch)
        harvester.listAge = Self.liveInterval * 0.8
        resting = resting.filter { $0.value > Date() }
        harvester.resting = Set(resting.keys)
        loadingCollections = true
        collectionsError = false
        harvest = HarvestProgress()
        // D'abord ce qui est déjà sur l'appareil, sans attendre le réseau.
        if collections == nil {
            await showCollections(harvester)
            harvested = collections?.count ?? 0
            if arrivals.isEmpty, let index = collections {
                arrivals = (defaults.stringArray(forKey: Keys.arrivals) ?? []).compactMap(index.work)
            }
        }
        var outdated = false
        if source.plan == nil, await Updates.run() {
            await MuseumMemo.shared.refresh()
            if let plan = await MuseumMemo.shared.plan() {
                outdated = plan.museums.map { [$0.key, $0.name] } != harvester.plan.museums.map { [$0.key, $0.name] }
                harvester.plan = plan
            }
            if let catalogue, await planSections(catalogue) { outdated = true }
            if !directory.isEmpty {
                directory = [:]
                await loadDirectory()
            }
        }
        if await Task.detached(operation: { [harvester] in harvester.isNeeded() }).value {
            let start = harvested
            var shown = harvested
            var shownAt = Date()
            // Seul le dernier état compte : ceux arrivés pendant qu'un index se fait sont sautés.
            let (states, continuation) = AsyncStream.makeStream(of: HarvestProgress.self, bufferingPolicy: .bufferingNewest(1))
            // La toute première fois, on attend devant l'écran : à pleine vitesse.
            let work = Task.detached(priority: start < 1000 ? .userInitiated : .utility) { [harvester] in
                await harvester.run { continuation.yield($0) }
                continuation.finish()
            }
            for await progress in states {
                arrived(progress, since: harvest)
                harvest = progress
                harvested = start + progress.received
                // L'index est refait quand la collection a doublé (souvent au début), puis
                // toutes les trente secondes s'il y a du nouveau : il prend une seconde ou deux pour
                // des centaines de milliers d'œuvres.
                let grown = harvested >= max(400, shown * 2)
                if grown || (harvested >= shown + 400 && Date().timeIntervalSince(shownAt) > 30) {
                    shown = harvested
                    await showCollections(harvester, last: false)
                    // Fermée au milieu d'une moisson, l'application garde le compte du jour.
                    keepArrivals()
                    shownAt = Date()
                }
            }
            if Task.isCancelled { work.cancel() }
            await work.value
            for host in harvest.busy { resting[host] = Date().addingTimeInterval(30 * 60) }
            offline = !harvest.answered
            if harvest.answered { checkedAt = Date() }
            // Sans une page reçue, rien n'a changé : l'index (une seconde ou deux) reste bon.
            if !Task.isCancelled, harvest.pages > 0 || outdated || collections == nil {
                await showCollections(harvester)
                if !Task.isCancelled { harvested = collections?.count ?? 0 }
            }
        } else {
            if outdated { await showCollections(harvester) }
            checkedAt = checkedAt ?? Date()
        }
        keepArrivals()
        loadingCollections = false
        collectionsError = collections == nil
    }

    private func showCollections(_ harvester: Harvester, last: Bool = true) async {
        let week = WeeklyShow.week(of: Date())
        await relating?.value
        let (index, shows, sections) = await Task.detached(priority: .utility) { [plan, collections] () -> (CollectionIndex?, [WeeklyShow], Sections?) in
            let works = harvester.collected()
            guard !works.works.isEmpty else { return (nil, [], plan.map { Sections($0) }) }
            let index = CollectionIndex(works, plan: plan, previous: collections)
            return (index, index.weeklyShows(week: week.number), plan.map { Sections($0, index) })
        }.value
        guard !Task.isCancelled else { return }
        collections = index
        if let sections { self.sections = sections }
        // À la fin d'une moisson ; pendant, au plus toutes les deux minutes.
        if let index, let plan, last || Date().timeIntervalSince(relatedAt) > 120 { relate(index, plan) }
        (weekly, weekEnd) = (shows, week.end)
        harvested = max(harvested, index?.count ?? 0)
    }

    /// Rattache les œuvres du monde aux expositions, une fois l'index montré.
    private func relate(_ index: CollectionIndex, _ plan: SectionPlan) {
        relatedAt = Date()
        relating = Task {
            let work = Task.detached(priority: .utility) { () -> (CollectionIndex, Sections)? in
                let related = await index.related(to: plan)
                return Task.isCancelled ? nil : (related, Sections(plan, related))
            }
            let done = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard let done, !Task.isCancelled else { return }
            (collections, sections) = done
        }
    }

    /// Efface les œuvres gardées sur l'appareil et recommence la moisson.
    func restartCollections() async {
        await stopCollections()
        relating?.cancel()
        await relating?.value
        await Task.detached { [source] in source.files.erase() }.value
        collections = nil
        harvested = 0
        arrivals = []
        resting = [:]
        await loadCollections()
    }

    /// L'annuaire de tous les artistes (des dizaines de milliers), embarqué avec le musée.
    private(set) var directory: [String: DirectoryArtist] = [:]
    private var loadingDirectory = false

    func loadDirectory() async {
        guard directory.isEmpty, !loadingDirectory else { return }
        loadingDirectory = true
        defer { loadingDirectory = false }
        guard let data = try? await Api.museum("monde/annuaire.json") else { return }
        directory = await Task.detached(priority: .utility) {
            Dictionary(DirectoryArtist.parse(data).map { ($0.key, $0) }, uniquingKeysWith: { a, b in a.works >= b.works ? a : b })
        }.value
    }

    /// Le détail d'une œuvre des collections (technique, texte, image en grand…).
    func details(_ work: CollectionWork) async -> CollectionWork {
        guard let museum = await MuseumMemo.shared.plan()?.museum(work.museum) else { return work }
        return await CollectionDetails.complete(work, museum)
    }

    // MARK: Favoris

    func isFavorite(_ key: WorkKey) -> Bool { favorites.contains(key) }

    func toggleFavorite(_ key: WorkKey) {
        if let i = favorites.firstIndex(of: key) {
            favorites.remove(at: i)
        } else {
            favorites.append(key)
        }
        defaults.set(favorites.map(\.text), forKey: Keys.favorites)
    }

    func clearFavorites() {
        favorites = []
        defaults.set([String](), forKey: Keys.favorites)
    }

    // MARK: Historique

    /// Note qu'une œuvre a été regardée (les 40 dernières sont gardées).
    func visited(_ key: WorkKey) {
        history.removeAll { $0 == key }
        history.insert(key, at: 0)
        if history.count > 40 { history.removeLast(history.count - 40) }
        defaults.set(history.map(\.text), forKey: Keys.history)
    }

    func clearHistory() {
        history = []
        defaults.set([String](), forKey: Keys.history)
    }

    // MARK: Fichiers

    private nonisolated static func decode(_ data: Data) async throws -> Catalogue {
        try Catalogue.decode(data)
    }
}

/// Les octets des images : lus dans le musée embarqué, ou demandés au musée qui conserve
/// l'œuvre et gardés sur l'appareil (WorkCache).
actor ImageStore {
    static let shared = ImageStore()

    private var running: [URL: Task<Data?, Never>] = [:]
    /// Les octets reçus, peu de temps (l'image décodée est gardée par ImagePipeline, et les
    /// octets par WorkCache) : de quoi redécoder à une autre taille.
    private let memory: NSCache<NSURL, NSData> = {
        let cache = NSCache<NSURL, NSData>()
        cache.totalCostLimit = 32 * 1024 * 1024
        return cache
    }()
    /// Huit téléchargements à la fois : dans une galerie de 2 000 vignettes qu'on fait défiler,
    /// des centaines de demandes partaient ensemble, celles de l'écran derrière toutes les
    /// autres (et Wikimedia en refusait une partie).
    private let turns = Turns(limit: 8)

    /// Les octets d'une image du musée embarqué (`tableaux/van-gogh/iris.jpg`) ou d'une adresse complète.
    /// `nil` aussi quand la tâche est annulée avant son tour (l'image a quitté l'écran).
    func data(for path: String) async -> Data? {
        let absolute = path.hasPrefix("https://") || path.hasPrefix("http://")
        let url = absolute ? (URL(string: path) ?? Site.url(path)) : Site.url(path)
        // Le musée embarqué répond tout de suite, sans prendre le tour d'un téléchargement.
        if url.scheme == LocalServer.scheme { return try? await Api.data(url) }
        if let data = memory.object(forKey: url as NSURL) { return data as Data }
        if let task = running[url] { return await task.value }
        guard await turns.enter() else { return nil }
        // Pendant l'attente, une autre vue a pu demander la même image.
        if let data = memory.object(forKey: url as NSURL) {
            await turns.leave()
            return data as Data
        }
        if let task = running[url] {
            await turns.leave()
            return await task.value
        }
        // Le téléchargement commencé va au bout, même si la vue disparaît : il sert au retour.
        let task = Task<Data?, Never> {
            if let data = try? await Api.data(url) { return data }
            // Un refus passager (Wikimedia limite les rafales) : un second essai, un peu après.
            try? await Task.sleep(for: .milliseconds(1200))
            return try? await Api.data(url)
        }
        running[url] = task
        let data = await task.value
        running[url] = nil
        await turns.leave()
        if let data { memory.setObject(data as NSData, forKey: url as NSURL, cost: data.count) }
        return data
    }
}

/// Des tours : au plus `limit` travaux à la fois. Quand ils sont tous pris, le dernier arrivé
/// passe le premier (dans une galerie qu'on fait défiler, c'est ce qui est à l'écran), et un
/// demandeur annulé en attendant (sa vue a quitté l'écran) sort de la file.
actor Turns {
    private let limit: Int
    private var active = 0
    private var next: UInt64 = 0
    private var waiting: [(id: UInt64, continuation: CheckedContinuation<Bool, Never>)] = []

    init(limit: Int) {
        self.limit = max(1, limit)
    }

    /// Attend son tour. `false` : la tâche a été annulée en attendant, et n'a pas de tour à
    /// rendre ; `true` : à elle de jouer, puis d'appeler `leave()`.
    func enter() async -> Bool {
        if active < limit {
            active += 1
            return true
        }
        let id = next
        next += 1
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume(returning: false)
                } else {
                    waiting.append((id, continuation))
                }
            }
        } onCancel: {
            Task { await self.abandon(id) }
        }
    }

    /// Rend son tour : il passe au dernier arrivé, s'il y en a un.
    func leave() {
        if let last = waiting.popLast() {
            last.continuation.resume(returning: true)
        } else {
            active -= 1
        }
    }

    private func abandon(_ id: UInt64) {
        if let i = waiting.firstIndex(where: { $0.id == id }) {
            waiting.remove(at: i).continuation.resume(returning: false)
        }
    }

    /// Combien attendent leur tour (pour les tests).
    var waitingCount: Int { waiting.count }
}
