// Les index du musée (artistes, chronologie, thèmes, collections), le jeu, l'audioguide et
// le client des musées. Sous Linux comme sur le simulateur.

import Foundation
import Testing

@testable import ARTEON

private func fixture() throws -> Catalogue {
    let url = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures/catalogue.json")
    return try Catalogue.decode(Data(contentsOf: url))
}

/// Le musée embarqué, quand ios/preparer-musee.sh l'a rempli (la CI le fait).
private let embedded = LocalServer(
    root: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("ARTEON.swiftpm/Musee")
)
private let live: Catalogue? = embedded.answer("catalogue.json").flatMap { try? Catalogue.decode($0.data) }

@Test func lesDatesDesCartelsSeLisent() {
    #expect(yearValue("1888") == 1888)
    #expect(yearValue("vers 1503-1519") == 1503)
    #expect(yearValue("1615–1705") == 1615)
    #expect(yearValue("vers 2090 av. J.-C.") == -2090)
    #expect(yearValue("XIIᵉ siècle") == 1150)
    #expect(yearValue("IXe siècle") == 850)
    #expect(yearValue("Iᵉʳ siècle av. J.-C.") == -50)
    #expect(yearValue("IIIᵉ siècle – 1899") == 250)
    #expect(yearValue("Vers 1500") == 1500)
    #expect(yearValue("Il y a 4,5 milliards d'années") == -1_000_000)
    #expect(yearValue("") == nil)
    #expect(yearValue("date inconnue") == nil)
}

@Test func lesDatesDesCartelsTraduitsSeLisent() {
    // Les catalogues anglais et espagnol (en/catalogue.json, es/catalogue.json).
    #expect(yearValue("c. 2090 BC") == -2090)
    #expect(yearValue("c. 1386–1330 B.C.") == -1386)
    #expect(yearValue("AD 90–120") == 90)
    #expect(yearValue("12th century") == 1150)
    #expect(yearValue("early 20th century (?)") == 1950)
    #expect(yearValue("1st century AD") == 50)
    #expect(yearValue("3rd–2nd century BC") == -250)
    #expect(yearValue("c. 1890") == 1890)
    #expect(yearValue("1870s") == 1870)
    #expect(yearValue("Formed about 4.5 billion years ago") == -1_000_000)
    #expect(yearValue("hacia 2090 a. C.") == -2090)
    #expect(yearValue("siglo I d. C.") == 50)
    #expect(yearValue("Siglo XIX") == 1850)
    #expect(yearValue("finales del siglo XII – principios del XIII") == 1150)
    #expect(yearValue("hoja del siglo XVIII; empuñadura y vaina fechadas en 1819") == 1750)
    #expect(yearValue("Formado hace unos 4500 millones de años") == -1_000_000)
    #expect(yearValue("hacia 1540–1570") == 1540)
}

@Test func lesSieclesSEcriventEnChiffresRomains() {
    #expect(centuryLabel(1888, in: .fr) == "XIXᵉ siècle")
    #expect(centuryLabel(1900, in: .fr) == "XIXᵉ siècle")
    #expect(centuryLabel(1901, in: .fr) == "XXᵉ siècle")
    #expect(centuryLabel(50, in: .fr) == "Iᵉʳ siècle")
    #expect(centuryLabel(-2090, in: .fr) == "XXIᵉ siècle av. J.-C.")
    #expect(centuryLabel(-1_000_000, in: .fr) == "Avant l'histoire")
    #expect(centuryLabel(1888, in: .en) == "19th century")
    #expect(centuryLabel(50, in: .en) == "1st century")
    #expect(centuryLabel(1150, in: .en) == "12th century")
    #expect(centuryLabel(-2090, in: .en) == "21st century BC")
    #expect(centuryLabel(250, in: .en) == "3rd century")
    #expect(centuryLabel(-1_000_000, in: .en) == "Prehistory")
    #expect(centuryLabel(1888, in: .es) == "Siglo XIX")
    #expect(centuryLabel(-450, in: .es) == "Siglo V a. C.")
    #expect(centuryLabel(-1_000_000, in: .es) == "Prehistoria")
    #expect(romanNumeral(1494) == "MCDXCIV")
    #expect(centuryRank(-1_000_000) < centuryRank(-2090))
    #expect(centuryRank(-50) < centuryRank(50))
}

@Test func lIndexReunitArtistesSieclesEtThemes() throws {
    let c = try fixture()
    let index = MuseumIndex(c)
    let vanGogh = try #require(index.artist(named: "Vincent van Gogh"))
    #expect(!vanGogh.biography.isEmpty)
    #expect(vanGogh.works.count == c.exhibition("van-gogh")?.works.count)
    #expect(vanGogh.exhibitions == ["van-gogh"])
    // Chaque œuvre est une fois dans la chronologie (ou sans date).
    let placed = index.centuries.reduce(0) { $0 + $1.works.count } + index.undated.count
    #expect(placed == c.workCount)
    // La chronologie va du plus ancien au plus récent.
    let years = index.centuries.flatMap(\.works).compactMap { c.work($0).flatMap { yearValue($0.1.year) } }
    #expect(years == years.sorted())
    // Les thèmes et les collections, les plus fournis d'abord.
    #expect(!index.themes.isEmpty)
    // « femme » et « femmes » : un seul thème, sans confondre la lumière et les Lumières.
    #expect(Set(index.themes.map { MuseumIndex.themeKey($0.title) }).count == index.themes.count)
    #expect(c.allWorks.prefix(200).flatMap(\.1.notice.themes).allSatisfy { index.theme(named: $0) != nil })
    #expect(MuseumIndex.themeKey("Chevaux") == MuseumIndex.themeKey("cheval"))
    #expect(MuseumIndex.themeKey("Women") == MuseumIndex.themeKey("woman"))
    #expect(MuseumIndex.themeKey("lumières") != MuseumIndex.themeKey("lumière"))
    #expect(MuseumIndex.themeKey("Paris") != MuseumIndex.themeKey("pari"))
    #expect(zip(index.themes, index.themes.dropFirst()).allSatisfy { $0.works.count >= $1.works.count })
    #expect(!index.collections.isEmpty)
    #expect(MuseumIndex.material("Huile sur toile, 73 × 92 cm") == "Huile sur toile")
    #expect(MuseumIndex.material("73 × 92 cm") == "")
    #expect(index.searchArtists("GOGH").first?.name == "Vincent van Gogh")
}

@Test func laRechercheCombineLesMots() throws {
    let c = try fixture()
    let both = c.search("gogh tournesols")
    #expect(both.first?.1.slug == "tournesols")
    #expect(c.search("gogh nympheas").isEmpty)
    #expect(c.searchExhibitions("monet").contains { $0.slug == "monet" })
}

@Test func lOeuvreDuJourChangeChaqueJour() throws {
    let c = try fixture()
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    let day = Date(timeIntervalSince1970: 1_800_000_000)
    let today = try #require(c.workOfTheDay(day, calendar: calendar))
    #expect(c.workOfTheDay(day.addingTimeInterval(3600), calendar: calendar)?.1 == today.1)
    var seen = Set<String>()
    for d in 0..<10 {
        if let w = c.workOfTheDay(day.addingTimeInterval(Double(d) * 86_400), calendar: calendar) {
            seen.insert(w.0.key(w.1).text)
        }
    }
    #expect(seen.count > 5)
}

@Test func leJeuProposeQuatreArtistesDontLeBon() throws {
    let c = try fixture()
    let index = MuseumIndex(c)
    var rng = SplitMix64(seed: 42)
    for _ in 0..<20 {
        guard let q = Quiz.question(from: c, index: index, using: &rng) else {
            // L'extrait n'a peut-être pas quatre artistes nommés.
            #expect(index.artists.filter { Quiz.isNamed($0.name) }.count < 4)
            return
        }
        #expect(q.choices.count == 4)
        #expect(Set(q.choices).count == 4)
        #expect(q.choices.contains(q.answer))
        guard case .shown(let key) = q.work else { Issue.record("sans les musées du monde, une œuvre exposée"); return }
        #expect(c.work(key)?.1.artist == q.answer)
    }
    #expect(Quiz.isNamed("Claude Monet"))
    #expect(!Quiz.isNamed("Japon, époque d'Edo"))
    #expect(!Quiz.isNamed("Atelier anonyme"))
}

@Test func lAudioguideLitLeCartelPuisLaNotice() throws {
    let c = try fixture()
    let ex = try #require(c.exhibition("van-gogh"))
    let work = try #require(ex.works.first { $0.slug == "tournesols" })
    let text = work.spokenText(in: ex, language: .fr)
    #expect(text.hasPrefix("Les Tournesols."))
    #expect(text.contains("Ce que l'on voit."))
    #expect(text.contains(work.notice.description))
    #expect(work.spokenText(in: ex, language: .en).contains("What we see."))
    #expect(work.spokenText(in: ex, language: .es).contains("Lo que vemos."))
}

@MainActor
@Test func lHistoriqueGardeLesDernieresOeuvres() throws {
    let defaults = try #require(UserDefaults(suiteName: "arteon-tests-\(UUID().uuidString)"))
    let store = CatalogueStore(defaults: defaults)
    for i in 0..<50 {
        store.visited(WorkKey(exhibition: "x", work: "w\(i)"))
    }
    store.visited(WorkKey(exhibition: "x", work: "w10"))
    #expect(store.history.count == 40)
    #expect(store.history.first?.work == "w10")
    #expect(store.history.filter { $0.work == "w10" }.count == 1)
    #expect(CatalogueStore(defaults: defaults).history.first?.work == "w10")
    store.quizBest = 7
    #expect(CatalogueStore(defaults: defaults).quizBest == 7)
}

/// Le vrai musée embarqué : les index couvrent tout.
@Test(.enabled(if: live != nil))
func leVraiMuseeEmbarqueEstComplet() throws {
    let c = try #require(live)
    #expect(c.exhibitions.count >= 50)
    #expect(c.workCount >= 500)

    let index = MuseumIndex(c)
    #expect(index.artists.count > 300)
    // Presque toutes les œuvres ont une date lisible.
    #expect(index.undated.count * 20 < c.workCount, "sans date : \(index.undated.map(\.text))")
    #expect(index.centuries.count >= 20)
    var rng = SplitMix64(seed: 7)
    for _ in 0..<200 {
        let q = try #require(Quiz.question(from: c, index: index, using: &rng))
        #expect(Set(q.choices).count == 4 && q.choices.contains(q.answer))
    }
    #expect(c.search("nuit etoilee").contains { $0.1.slug == "nuit-etoilee" })
}

/// Les catalogues traduits du musée embarqué.
private let translated: [Catalogue] = AppLanguage.allCases.filter { $0 != .fr }.compactMap { language in
    embedded.answer(language.catalogueFile).flatMap { try? Catalogue.decode($0.data) }
}

@Test(.enabled(if: !translated.isEmpty))
func lesCataloguesTraduitsSeLisent() throws {
    for c in translated {
        #expect(c.exhibitions.count >= 50)
        let index = MuseumIndex(c)
        // Les dates traduites (« c. 1890 », « 12th century », « siglo XII ») se lisent aussi.
        #expect(index.undated.count * 20 < c.workCount, "sans date : \(index.undated.map(\.text))")
        #expect(index.wings.flatMap(\.exhibitions).count == c.exhibitions.count)
        // Les images sont les mêmes dans toutes les langues (des chemins sans la langue).
        #expect(c.allWorks.allSatisfy { !$0.1.image.hasPrefix("en/") && !$0.1.image.hasPrefix("es/") })
        if let fr = live {
            #expect(Set(c.allWorks.map(\.1.image)) == Set(fr.allWorks.map(\.1.image)))
        }
    }
}

@Test func lesMuseesSeRangentParPays() throws {
    #expect(Building.country(of: "Paris, France (Jardin des Plantes)") == "France")
    #expect(Building.country(of: "Rochester, New York, États-Unis") == "États-Unis")
    #expect(Building.country(of: "Bombay (Mumbai), Inde") == "Inde")
    let c = try fixture()
    let index = MuseumIndex(c)
    // Chaque exposition qui a un bâtiment est dans un musée, une seule fois.
    let hosted = index.buildings.flatMap(\.exhibitions)
    #expect(hosted.count == c.exhibitions.filter { $0.museum != nil }.count)
    #expect(Set(hosted).count == hosted.count)
    #expect(index.countries.flatMap(\.buildings).count == index.buildings.count)
    // Le Grand Musée réunit toutes les expositions.
    #expect(index.wings.flatMap(\.exhibitions).sorted() == c.exhibitions.map(\.slug).sorted())
}

/// Le vrai catalogue porte le plan de chaque bâtiment.
@Test(.enabled(if: live != nil))
func lesPlansDesBatimentsSontLa() throws {
    let c = try #require(live)
    for ex in c.exhibitions {
        #expect(ex.hasPlan, "plan de \(ex.slug)")
        #expect(ex.entrance?.count == 4, "entrée de \(ex.slug)")
        #expect(ex.works.allSatisfy { [3, 4].contains($0.spot?.count ?? 0) }, "places de \(ex.slug)")
        #expect(ex.rooms.filter { !$0.corridor }.allSatisfy { $0.number != nil })
    }
    let index = MuseumIndex(c)
    #expect(index.buildings.count >= 45)
    #expect(index.building(named: "Musée d'Orsay")?.exhibitions.count == 2)
    #expect(index.countries.first?.name == "France")
    #expect(index.wings.count == 6)
    #expect(index.wings.first?.exhibitions.contains("tresors-de-la-terre") == true)
    #expect(index.wings.last?.exhibitions.contains("abstraction") == true)
}

// MARK: - Les collections du monde

private func worldFixture() throws -> WorldCollections {
    let url = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures/collections.json")
    return try WorldCollections.decode(Data(contentsOf: url))
}

@Test func lesCollectionsDuMondeSeLisent() throws {
    let c = try worldFixture()
    #expect(c.museums.count == 4)
    #expect(c.works.count == 12)
    let index = CollectionIndex(c)
    for museum in c.museums {
        #expect(index.works(.museum(museum.key)).count == 3)
        #expect(index.count(.museum(museum.key)) == 3)
    }
    let first = try #require(c.works.first)
    #expect(index.work(first.id)?.title == first.title)
    #expect(index.works(.artist(first.artist)).contains { $0.id == first.id })
    #expect(index.works(.search(first.title)).contains { $0.id == first.id })
    #expect(index.works(.search("   ")).isEmpty)
    #expect(index.categories.reduce(0) { $0 + $1.count } == 12)
    #expect(index.centuries.map(\.rank) == index.centuries.map(\.rank).sorted())
    #expect(index.picks(5, day: 3).map(\.id) == index.picks(5, day: 3).map(\.id))
    #expect(first.key.exhibition == WorldCollections.favoritePrefix)
    #expect(c.works.allSatisfy { $0.imageURL?.hasPrefix("https://") == true })
}

/// Les adresses abrégées en mémoire se relisent telles quelles, dans tous les ordres.
@Test func lesAdressesDesImagesSontRendues() {
    let commons = "https://commons.wikimedia.org/wiki/Special:FilePath/Iris%20%2B.jpg"
    let cases: [(String?, String?)] = [
        (commons + "?width=250", commons + "?width=1280"), (commons + "?width=250", "https://exemple.org/a.jpg"), (commons, commons),
        ("https://exemple.org/a?width=250", "https://exemple.org/a?width=1280"), (nil, commons + "?width=1280"), (commons + "?width=250", nil), (nil, nil),
    ]
    for (thumb, image) in cases {
        var w = CollectionWork(id: "a", title: "T", artist: "A", imageURL: image, museum: "m", thumbURL: thumb)
        #expect(w.thumbURL == thumb && w.imageURL == image)
        w.thumbURL = "https://exemple.org/v.jpg"
        #expect(w.imageURL == image)
        w.life = "1853–1890"
        #expect(w.life == "1853–1890" && w.page == nil)
        w.life = nil
        w.thumbURL = thumb
        #expect(w == CollectionWork(id: "a", title: "T", artist: "A", imageURL: image, museum: "m", thumbURL: thumb))
    }
}

private extension WorldCollections {
    init(version: Int, date: String, museums: [CollectionMuseum], works: [CollectionWork]) {
        self.init(version: version, date: date, museums: museums, works: WorkList(works))
    }
}

/// Des centaines de milliers d'œuvres sont rangées bout à bout : chacune se relit telle quelle, sur le
/// disque comme en mémoire quand il manque.
@Test func lesOeuvresRangeesSeRelisent() throws {
    let long = String(repeating: "Très long titre, 長い題名 ", count: 20)
    var works = Array(try worldFixture().works)
    works += (0..<300).map { i in
        CollectionWork(id: "n-\(i)", title: i % 3 == 0 ? long + "\(i)" : "", artist: i % 2 == 0 ? "Hokusai" : "", date: i % 5 == 0 ? nil : "vers \(i)",
                       year: i % 7 == 0 ? nil : i * 10 - 100_000, medium: i % 4 == 0 ? "" : nil, category: i % 3 == 0 ? nil : i % 3 == 1 ? "Verre" : "Autres objets",
                       origin: "Japon", imageURL: "https://exemple.org/\(i).jpg", museum: "m\(i % 2)", remoteID: i % 9 == 0 ? "r\(i)" : nil)
    }
    #expect(works[0].page != nil || works[0].life != nil || works[0].thumb != nil)
    for folder in [FileManager.default.temporaryDirectory, URL(fileURLWithPath: "/dossier-absent")] {
        var packer = Packer(folder: folder)
        for work in works { packer.append(work) }
        let list = packer.finish()
        #expect(Array(list) == works)
        #expect(list.packed.position("n-299") == works.count - 1 && list.packed.position("n-300") == nil && list.packed.position("") == nil)
        #expect(Array(list.of(museum: "m1")) == works.filter { $0.museum == "m1" } && list.of(museum: "ailleurs").isEmpty)
        #expect(Array(list.of(museum: "m1", limit: 3)) == Array(works.filter { $0.museum == "m1" }.prefix(3)))
        #expect(Array(list.of(museum: "m1").of(categories: ["Autres objets"])) == works.filter { $0.museum == "m1" && ($0.category ?? "Autres objets") == "Autres objets" })
        #expect(Array(list.of(year: { $0 == nil })) == works.filter { $0.year == nil })
        #expect(Array(list.of(museum: "m1").at([2, 0])) == [2, 0].map { works.filter { $0.museum == "m1" }[$0] })
        #expect(list.categories.first { $0.name == "Autres objets" }?.count == works.count { ($0.category ?? "Autres objets") == "Autres objets" })
    }
    // Un gros texte dépasse ce qui est écrit d'un coup.
    var writer = ByteWriter()
    for i in 0..<300_000 { writer.append("ligne \(i)\n".utf8) }
    let bytes = writer.finish()
    #expect(bytes.all.count == writer.count && bytes.all.elementsEqual((0..<300_000).lazy.flatMap { "ligne \($0)\n".utf8 }))
    #expect(WorkList([]).isEmpty && WorkList.empty.packed.position("a") == nil)
}

/// Les pages que la galerie 3D demande au site : des écrans de l'application, ou l'aile qu'elle compose.
@Test func lesPagesDeLaGalerieSontReconnues() throws {
    func page(_ text: String) -> GalleryPath? { URL(string: "arteon://musee\(text)").flatMap(GalleryPath.init) }
    #expect(page("/van-gogh/oeuvres/iris") == .work(exhibition: "van-gogh", work: "iris"))
    #expect(page("/en/van-gogh/oeuvres/iris") == .work(exhibition: "van-gogh", work: "iris"))
    #expect(page("/monde/#/oeuvre/met-436535") == .collectionWork("met-436535"))
    #expect(page("/pt/monde/#/oeuvre/met-436535") == .collectionWork("met-436535"))
    #expect(page("/monde/donnees/expo-van-gogh.json") == .wing("van-gogh"))
    #expect(page("/monde/v/chicago-28560.webp") == .thumbnail("chicago-28560"))
    #expect(page("/van-gogh/galerie/") == nil && page("/donnees/van-gogh.bin") == nil && page("/") == nil)
}

/// L'aile d'une exposition : les œuvres de ses artistes, sans doublon, réparties dans le temps.
@Test func lAileDUneExpositionSeCompose() throws {
    var exhibition = try #require(try fixture().exhibitions.first)
    let shown = try #require(exhibition.works.first)
    exhibition.works = [shown]
    exhibition.artist = shown.artist
    let model = try #require(try worldFixture().works.first)
    func work(_ i: Int, _ artist: String, _ title: String, _ category: String = "Peinture") -> CollectionWork {
        var w = model
        w.id = "essai-\(i)"; w.artist = artist; w.title = title; w.category = category
        w.year = 1900 - i; w.date = nil; w.thumbURL = "https://exemple.org/\(i).jpg"
        return w
    }
    var works = (0..<30).map { work($0, shown.artist, "Œuvre \($0)") }
    works += [work(50, shown.artist, shown.title), work(51, "Personne d'autre", "Ailleurs"), work(52, shown.artist, "Buste", "Sculpture en bronze")]
    let index = CollectionIndex(WorldCollections(version: 1, date: "", museums: [], works: works))
    #expect(index.wing(of: exhibition).map(\.id) == (0..<30).reversed().map { "essai-\($0)" })
    #expect(index.wing(of: exhibition, limit: 5).map(\.id) == ["essai-29", "essai-23", "essai-17", "essai-11", "essai-5"])
    let rows = try #require(try JSONSerialization.jsonObject(with: index.wingData(of: exhibition)) as? [[String]])
    // Une règle : des objets sans auteur, par catégorie, origine et époque.
    func object(_ i: Int, _ category: String, _ origin: String?, _ year: Int?) -> CollectionWork {
        var w = work(i, "Artiste inconnu", "Objet \(i)", category)
        w.origin = origin; w.year = year
        return w
    }
    let objects = CollectionIndex(WorldCollections(version: 1, date: "", museums: [], works: works + [
        object(60, "Vases grecs", "Greek, Attic", -480), object(61, "Vases grecs", nil, -480), object(62, "Vases grecs", "Greece", nil),
        object(63, "Porcelaine", "China", -100), object(64, "Vases grecs", "Greece", 1880), object(65, "Verre", "Roman Empire", 100),
    ]))
    let rule = WingRule(["categories": ["Céramique", "Verre"], "origine": "gree|roman", "a": 600, "seulement_conditions": true])
    #expect(objects.wing(of: exhibition, rule: rule).map(\.id) == ["essai-60", "essai-65"])
    #expect(objects.wing(of: exhibition, rule: WingRule(["artistes": ["Personne d'autre"], "de": 1849, "a": 1872])).map(\.id) == ["essai-51", "essai-29", "essai-28"])
    #expect(rows.count == 30 && rows[0] == ["essai-29", "Œuvre 29", shown.artist, "1871"])
}

/// Les expositions éphémères : douze œuvres, les mêmes toute la semaine, d'autres la suivante.
@Test func lesExpositionsEphemeresDurentUneSemaine() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Europe/Paris"))
    func day(_ d: Int, _ hour: Int) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: d, hour: hour)))
    }
    // Du lundi 21 à minuit au dimanche 27 à 23 h.
    let week = WeeklyShow.week(of: try day(21, 0), calendar: calendar)
    #expect(WeeklyShow.week(of: try day(27, 23), calendar: calendar).number == week.number)
    #expect(WeeklyShow.week(of: try day(28, 0), calendar: calendar).number == week.number + 1)
    #expect(calendar.component(.day, from: week.end) == 27)

    let fixture = try worldFixture()
    let model = try #require(fixture.works.first)
    func works(_ museum: String, _ count: Int) -> [CollectionWork] {
        (0..<count).map { i in
            var w = model
            w.id = "\(museum)-\(i)"; w.museum = museum; w.title = i % 9 == 0 ? "Sans titre" : "Œuvre \(i)"; w.artist = "Artiste \(museum) \(i % 7)"
            w.year = 1500 + i; w.category = i % 2 == 0 ? "Peinture" : "Estampe"; w.thumbURL = "https://exemple.org/\(i).jpg"
            return w
        }
    }
    func index(_ sizes: [Int]) -> CollectionIndex {
        CollectionIndex(WorldCollections(version: 1, date: "", museums: sizes.indices.map { i in
            var m = fixture.museums[0]
            m.key = "m\(i)"; m.count = sizes[i]
            return m
        }, works: sizes.indices.flatMap { works("m\($0)", sizes[$0]) }))
    }
    let world = index([150, 150, 150, 12])
    let shows = world.weeklyShows(week: week.number)
    #expect(shows.map(\.kind) == [.museum, .museum, .artist, .category])
    #expect(shows == world.weeklyShows(week: week.number))
    #expect((1...4).contains { world.weeklyShows(week: week.number + $0) != shows })
    for show in shows {
        #expect(show.works.count == 12 && Set(show.works.map(\.title)).count == 12)
        #expect(show.works.map { $0.year ?? 0 } == show.works.compactMap(\.year).sorted())
        #expect(!show.works.contains { $0.title == "Sans titre" } && show.filter != .museum("m3"))
        if show.kind != .artist { #expect(Dictionary(grouping: show.works, by: \.artist).values.allSatisfy { $0.count <= 2 }) }
    }
    #expect(index([12]).weeklyShows(week: 1).isEmpty)
}

/// Le moteur générique des œuvres en direct : la règle du domaine public et les noms.
@Test func lesOeuvresEnDirectSuiventLaRegle() {
    #expect(LiveWorks.years("1606-07-15T00:00:00Z") == [1606])
    #expect(LiveWorks.years("1485/90–1576") == [1485, 1576])
    #expect(LiveWorks.isFree(date: "1888", end: 1888, death: 1890, birth: 1853))
    #expect(!LiveWorks.isFree(date: "1937", end: nil, death: 1940, birth: nil))
    #expect(!LiveWorks.isFree(date: "1907", end: 1907, death: 1973, birth: 1881))
    #expect(!LiveWorks.isFree(date: "1920", end: nil, death: nil, birth: 1902))
    #expect(LiveWorks.life("Dutch, 1606–1669").birth == 1606)
    #expect(LiveWorks.life("Dutch, 1606–1669").death == 1669)
    #expect(LiveWorks.sameArtist("Vilhelm Hammershøi", "Hammershøi, Vilhelm"))
    #expect(LiveWorks.sameArtist("Monet", "Claude Monet"))
    #expect(LiveWorks.sameArtist("Titien", "Titian"))
    #expect(!LiveWorks.sameArtist("Rembrandt", "Rembrandt Peale"))
    #expect(!LiveWorks.sameArtist("Claude Monet", "Follower of Claude Monet"))
    let record: [String: Any] = ["production": [["creator": "Rembrandt van Rijn"]], "public_domain": true]
    #expect(LiveWorks.text(LiveWorks.path(record, "production.0.creator")) == "Rembrandt van Rijn")
    #expect(LiveWorks.year(1669) == 1669 && LiveWorks.year(0) == nil && LiveWorks.year("9999") == nil)
}

/// La clé des artistes : la même table de variantes que le site, et les mêmes réunions.
@Test func lesNomsDUnMemeArtisteSontReunis() throws {
    let url = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("outils/monde/alias.json")
    let table = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
    #expect(ArtistKey.known.allSatisfy { table[$0.key] == $0.value })
    // Jamais de chaîne : une forme mène au nom de l'artiste, pas à une autre forme.
    #expect(table.allSatisfy { $0.key != $0.value && table[$0.value] == nil })
    #expect(table["j m w turner"] == "william turner" && table["ilya repin"] == "ilia repine")
    #expect(ArtistKey.of("Rembrandt (Rembrandt van Rijn)") == ArtistKey.of("Rembrandt"))
    #expect(ArtistKey.of("Rembrandt van Rijn") == "rembrandt")
    #expect(ArtistKey.of("Titian") == ArtistKey.of("Titien"))
    #expect(ArtistKey.of("Edouard Manet") == ArtistKey.of("Édouard Manet"))
    #expect(ArtistKey.of("Jacques Louis David") == ArtistKey.of("Jacques-Louis David"))
    #expect(ArtistKey.of("Henri Rousseau (le Douanier)") == "henri rousseau")
    #expect(ArtistKey.of("Goya (Francisco de Goya y Lucientes)") == "francisco de goya")
}

@Test func lAnnuaireDesArtistesSeLit() {
    let data = Data(#"[["Rembrandt",1606,1669,1043],["Maître de Flémalle",null,1444,12],["Anna Ancher",1859,null,3],["",1,2,3]]"#.utf8)
    let artists = DirectoryArtist.parse(data, language: .fr)
    #expect(artists.count == 3)
    #expect(artists[0].life == "1606–1669" && artists[0].works == 1043)
    #expect(artists[1].life == "mort en 1444" && artists[1].sort == "maitre de flemalle")
    #expect(artists[2].life == "né en 1859")
    #expect(DirectoryArtist.parse(data, language: .en)[2].life == "born 1859")
    #expect(DirectoryArtist.parse(data, language: .es)[1].life == "murió en 1444")
    #expect(artists[0].key == ArtistKey.of("Rembrandt van Rijn") || artists[0].key == "rembrandt")
}

@Test func lesNomsDArtistesTraduitsSAffichentEtSeCherchent() throws {
    // Un catalogue anglais : l'artiste garde son nom français (il relie ses œuvres et l'API),
    // et donne celui à afficher (`name_label`, `artist_label`). Un artiste inventé pour le
    // test : la table des noms est commune à toute l'application.
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/catalogue.json")
    var json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    var exhibitions = try #require(json["exhibitions"] as? [[String: Any]])
    var first = exhibitions[0]
    var artists = try #require(first["artists"] as? [[String: Any]])
    var works = try #require(first["works"] as? [[String: Any]])
    artists.append(["name": "Maître de l'essai", "name_label": "Zeta Test Master", "life": "", "biography": "", "style": "Essai"])
    var work = works[0]
    work["slug"] = "oeuvre-de-l-essai"
    work["artist"] = "Maître de l'essai"
    work["artist_label"] = "Zeta Test Master"
    works.append(work)
    first["artists"] = artists
    first["works"] = works
    exhibitions[0] = first
    json["exhibitions"] = exhibitions
    let catalogue = try Catalogue.decode(JSONSerialization.data(withJSONObject: json))

    let index = MuseumIndex(catalogue)
    #expect(displayArtist("Maître de l'essai") == "Zeta Test Master")
    let entry = try #require(index.artist(named: "Maître de l'essai"))
    #expect(entry.initial == "Z")
    // Rangé sous son nom affiché (à la fin, à la lettre Z), trouvé sous ses deux noms.
    #expect(index.artists.last?.name == "Maître de l'essai")
    #expect(index.searchArtists("zeta test").map(\.name) == ["Maître de l'essai"])
    #expect(index.searchArtists("maitre de l'essai").map(\.name) == ["Maître de l'essai"])
    #expect(catalogue.exhibitions[0].works.last?.byline.hasPrefix("Zeta Test Master") == true)
}
