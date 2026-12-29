// Les sections tenues à jour avec les œuvres du monde : thèmes, techniques, siècles, musées, expositions.

import Foundation
import Testing

@testable import ARTEON

private let ios = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
private func fixture() throws -> Catalogue {
    try Catalogue.decode(Data(contentsOf: ios.appendingPathComponent("Tests/Fixtures/catalogue.json")))
}
private func monde(_ name: String) throws -> Data {
    try Data(contentsOf: ios.deletingLastPathComponent().appendingPathComponent("outils/monde/\(name)"))
}
private func museum(_ key: String, _ name: String, _ count: Int) -> CollectionMuseum {
    CollectionMuseum(key: key, name: name, city: "", site: "", color: "", licence: "", count: count)
}

@Suite struct SectionsTests {
    /// « Mon musée » : les favoris des expositions et ceux du monde, dans l'ordre où ils ont été choisis.
    @Test func favouritesHangInAMuseumOfTheirOwn() throws {
        let catalogue = try fixture()
        let shown = catalogue.allWorks.prefix(2).map { $0.0.key($0.1) }
        let world = CollectionIndex(WorldCollections(version: 1, date: "", museums: [museum("met", "Met", 2)], works: WorkList([
            CollectionWork(id: "met-1", title: "Iris", artist: "Vincent van Gogh", museum: "met", thumbURL: "https://met.org/1.jpg"),
            CollectionWork(id: "met-2", title: "Sans image", artist: "", museum: "met"),
        ])))
        let key = { WorkKey(exhibition: WorldCollections.favoritePrefix, work: $0) }
        let works = PersonalMuseum.works([shown[1], key("met-1"), key("met-2"), key("met-3"), shown[0]], catalogue, world)
        #expect(works.map(\.id) == [shown[1].text, "met-1", shown[0].text])
        // L'image d'une œuvre d'exposition est dans l'application ; son adresse mène à sa fiche.
        #expect(works[0].thumbURL == catalogue.work(shown[1])?.1.image && works[0].imageURL == works[0].thumbURL)
        #expect(WorkKey(works[0].id) == shown[1] && WorkKey(works[1].id) == nil)
        #expect(PersonalMuseum.works([shown[0]], catalogue, nil).count == 1)
        // La visite commentée dit le cartel et l'anecdote, mais pas d'anglais avec une voix allemande.
        let work = try #require(catalogue.allWorks.map(\.1).first { !$0.notice.anecdote.isEmpty })
        #expect(work.spokenLabel(in: .fr).hasSuffix(work.notice.anecdote) && work.spokenLabel(in: .fr).hasPrefix(work.title))
        #expect(!work.spokenLabel(in: .de).contains(work.notice.anecdote))
        // Le moteur lit ce hall (crates/arteon-render/tests/personnel.rs).
        #expect(try JSONSerialization.jsonObject(with: Data(PersonalMuseum.hall.utf8)) is [String: Any])
    }

    @Test func wordsAndPhrasesAreFound() {
        var table = WordTable()
        table.add("night", 0)
        table.add("still life", 1)
        table.add("clair de lune", 2)
        table.add("^or", 3)
        table.add("life", 4)
        func found(_ text: String) -> [Int] {
            var values: [Int] = []
            table.forEach(in: folded(text)) { values.append($0) }
            return values.sorted()
        }
        #expect(found("The Night, still") == [0])
        #expect(found("Still-Life by night") == [0, 1, 4])
        #expect(found("Clair de Lune") == [2] && found("clair de la lune") == [])
        #expect(found("Or ciselé") == [3] && found("wood or bone") == [])
        // Un mot entier seulement.
        #expect(found("Nightingale") == [] && found("") == [])
    }

    @Test func worldWorksJoinTheSections() async throws {
        let catalogue = try fixture()
        let index = MuseumIndex(catalogue)
        let lexicon = try #require(SectionLexicon.parse(monde("sections.json")))
        let links = Data(#"{"van-gogh": {"artistes": ["Paul Gauguin"], "a": 1900}}"#.utf8)
        let plan = SectionPlan(index, catalogue, lexicon: lexicon, links: links, language: .fr)

        // Sans les musées : ce que les expositions montrent.
        let alone = Sections(plan)
        #expect(alone.themes.map(\.works.count) == index.themes.map(\.works.count))
        #expect(alone.themes.allSatisfy { $0.world == 0 && $0.filter == nil })
        #expect(alone.techniques.allSatisfy { $0.total > 0 })
        #expect(alone.centuries.map(\.title) == index.centuries.map(\.title))
        let oil = try #require(alone.techniques.first { $0.title == "Peinture à l'huile" })
        #expect(oil.works.count > 0)

        func work(_ i: Int, _ title: String, _ artist: String, _ year: Int?, _ medium: String?, _ category: String?, _ museum: String) -> CollectionWork {
            CollectionWork(id: "\(museum)-\(i)", title: title, artist: artist, year: year, medium: medium, category: category,
                           museum: museum, thumbURL: "https://essai.org/\(i).jpg")
        }
        let works = [
            work(1, "Starry Night by night", "Vincent van Gogh", 1888, "oil paint", "Peinture", "orsay"),
            work(2, "Zelfportret", "Paul Gauguin", 1889, "Oil on canvas", "Peinture", "orsay"),
            work(3, "Tahiti", "Paul Gauguin", 1902, "Woodblock print; ink and color on paper", "Estampe", "orsay"),
            work(4, "Vase", "Artiste inconnu", 1720, nil, "Porcelaine", "autre"),
        ]
        let world = CollectionIndex(WorldCollections(version: 1, date: "", museums: [museum("orsay", "Musée d’Orsay", 3), museum("autre", "Autre musée", 1)],
                                                     works: WorkList(works)), plan: plan)
        let sections = Sections(plan, world)
        func ids(_ group: LiveGroup?) -> [String] { group?.filter.map { world.works($0).map(\.id) } ?? [] }
        let portraits = sections.themes.first { $0.title == "autoportrait" }
        #expect(ids(portraits) == ["orsay-2"] && portraits?.world == 1)
        // Deux fois le même mot : une seule œuvre.
        if let night = sections.themes.first(where: { $0.title == "nuit" }) { #expect(ids(night) == ["orsay-1"]) }
        let paint = sections.techniques.first { $0.title == "Peinture à l'huile" }
        #expect(ids(paint) == ["orsay-1", "orsay-2"] && paint?.total == oil.total + 2)
        // Une estampe à l'encre n'est pas un dessin à l'encre ; sans technique, la catégorie la dit.
        #expect(ids(sections.techniques.first { $0.title == "Gravure sur bois et estampe japonaise" }) == ["orsay-3"])
        #expect(sections.techniques.first { $0.title == "Encre et lavis" }?.world ?? 0 == 0)
        #expect(ids(sections.techniques.first { $0.title == "Porcelaine" }) == ["autre-4"])
        // Un siècle que les expositions n'ont pas arrive à sa place.
        #expect(ids(sections.centuries.first { $0.title == centuryLabel(1720) }) == ["autre-4"])
        #expect(sections.centuries.first { $0.title == centuryLabel(1888) }?.world == 2)
        #expect(sections.museums.contains { $0.title == "Autre musée" && $0.total == 1 })
        #expect(sections.exhibitions.isEmpty)

        // Les expositions : leurs artistes et ceux de leur règle, dans sa période.
        let related = await world.related(to: plan)
        #expect(related.works(.exhibition("van-gogh")).map(\.id) == ["orsay-1", "orsay-2"])
        #expect(Sections(plan, related).exhibitions["van-gogh"] == 2)
        // Une liste refaite, une œuvre de plus devant : elles suivent leurs œuvres.
        let more = [work(9, "Vase", "Artiste inconnu", 1730, nil, "Porcelaine", "autre")] + works.dropFirst()
        let next = CollectionIndex(WorldCollections(version: 1, date: "", museums: [], works: WorkList(more)), plan: plan, previous: related)
        #expect(next.works(.exhibition("van-gogh")).map(\.id) == ["orsay-2"])
        #expect(related.title(.exhibition("van-gogh")) == catalogue.exhibition("van-gogh")?.name)
        #expect(related.count(.museums(["orsay", "autre"])) == 4 && related.works(.museums(["orsay"])).count == 3)
    }

    /// Le jeu prend aussi ses œuvres dans les musées du monde, avec le nom d'artiste des expositions.
    @Test func theQuizGrowsWithTheWorld() throws {
        let catalogue = try fixture()
        let index = MuseumIndex(catalogue)
        let named = index.artists.map(\.name).filter(Quiz.isNamed)
        try #require(named.count >= 4)
        let works = named.enumerated().map { i, name in
            CollectionWork(id: "orsay-\(i)", title: "Essai", artist: name, year: 1880, museum: "orsay", thumbURL: "https://essai.org/\(i).jpg")
        }
        let world = CollectionIndex(WorldCollections(version: 1, date: "", museums: [], works: WorkList(works)))
        var rng = SplitMix64(seed: 3)
        var fromWorld = 0
        for _ in 0..<60 {
            let q = try #require(Quiz.question(from: catalogue, index: index, world: world, using: &rng))
            #expect(Set(q.choices).count == 4 && q.choices.contains(q.answer))
            if case .world(let work) = q.work {
                fromWorld += 1
                #expect(ArtistKey.of(work.artist) == ArtistKey.of(q.answer))
            }
        }
        #expect(fromWorld > 10 && fromWorld < 50)
    }

    /// Les mots d'une règle se cherchent comme son expression régulière.
    @Test func rulePatternsAreFound() {
        let pattern = TextPattern(#"egypt|\bedo\b|côte d|\brobe\b|(?<!head)dress\b|st\.? petersburg|jasper (seal|ring)"#)
        for text in ["Egyptian", "Edo period", "Côte d'Ivoire", "A Robe", "Evening dress", "St. Petersburg", "red Jasper ring"] {
            #expect(pattern.isFound(in: text), "\(text)")
        }
        for text in ["Toledo", "wardrobe", "Headdress", "Petersburg", "jasper", "Cote d'Azur", ""] { #expect(!pattern.isFound(in: text), "\(text)") }
    }

    /// Indexées par tranches sur plusieurs cœurs, les œuvres gardent les mêmes rangs.
    @Test func slicesGiveTheSameIndex() throws {
        let catalogue = try fixture()
        let plan = SectionPlan(MuseumIndex(catalogue), catalogue, lexicon: try #require(SectionLexicon.parse(monde("sections.json"))))
        let works = WorkList((0..<1000).map { i in
            CollectionWork(id: "m-\(i)", title: i % 3 == 0 ? "La Nuit \(i)" : "Portrait \(i)", artist: "Artiste \(i % 7)", year: 1500 + i % 400,
                           medium: i % 2 == 0 ? "Oil on canvas" : "Pastel", category: "Peinture", museum: "m")
        })
        let world = WorldCollections(version: 1, date: "", museums: [], works: works)
        let one = CollectionIndex(world, plan: plan, slice: 1000), many = CollectionIndex(world, plan: plan, slice: 64)
        #expect(one.centuries.map(\.title) == many.centuries.map(\.title) && one.centuries.map(\.count) == many.centuries.map(\.count))
        var filters = plan.themes.indices.map(CollectionFilter.theme) + plan.techniques.indices.map(CollectionFilter.technique)
        filters += many.centuries.map { .century($0.rank) } + [.artist("Artiste 3"), .search("nuit 9"), .search("portrait")]
        for filter in filters { #expect(one.works(filter).ranks == many.works(filter).ranks, "\(filter)") }
        #expect(many.works(.search("nuit 9")).ranks.first == 9 && many.count(.artist("Artiste 3")) == 143)
    }

    /// Les noms des musées des expositions mènent à ceux que l'application interroge.
    @Test func exhibitionMuseumsAreLinked() throws {
        let lexicon = try #require(SectionLexicon.parse(monde("sections.json")))
        let catalogue = try fixture()
        let plan = SectionPlan(MuseumIndex(catalogue), catalogue, lexicon: lexicon)
        #expect(plan.museums(of: "Musée d'Orsay, Paris") == ["orsay"])
        #expect(plan.museums(of: "National Gallery of Art, Washington (collection Rosenwald)") == ["washington", "washington-estampes"])
        #expect(plan.museums(of: "National Gallery, Londres") == ["londres"])
        #expect(plan.museums(of: "Collection particulière").isEmpty)
        let named = try #require(JSONSerialization.jsonObject(with: monde("moisson.json")) as? [String: Any])["musees"] as? [[String: Any]] ?? []
        let known = try String(decoding: monde("moisson.json") + monde("wikidata.json"), as: UTF8.self)
        #expect(!named.isEmpty)
        for key in lexicon.musees.flatMap(\.cles) { #expect(known.contains("\"\(key)\""), "musée inconnu : \(key)") }
    }
}
