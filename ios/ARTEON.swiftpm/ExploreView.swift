import SwiftUI

/// Explorer le musée autrement : par siècle, par thème, par collection, par technique, au
/// hasard, ou en jouant.
struct ExploreView: View {
    let catalogue: Catalogue

    @Environment(CatalogueStore.self) private var store
    @State private var random: Route?

    var body: some View {
        let sections = store.sections
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                LiveBar()
                WorldCollectionsCard()
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 300, maximum: 500), spacing: 16)],
                    spacing: 16
                ) {
                    ExploreCard(
                        title: L("La chronologie", "The timeline", "La cronología"),
                        subtitle: Lcount(sections.centuries.count, ("siècle", "siècles"), ("century", "centuries"), ("siglo", "siglos"))
                            + L(", des fossiles aux avant-gardes", ", from fossils to the avant-gardes", ", de los fósiles a las vanguardias"),
                        systemImage: "calendar",
                        color: .arteonBlue,
                        image: store.index?.centuries.first?.works.first,
                        route: .timeline
                    )
                    ExploreCard(
                        title: L("L'atlas", "The atlas", "El atlas"),
                        subtitle: L("Les musées du monde sur une carte, ville par ville",
                                    "The world's museums on a map, city by city",
                                    "Los museos del mundo en un mapa, ciudad por ciudad"),
                        systemImage: "globe.europe.africa",
                        color: .green,
                        image: store.index?.collections.dropFirst().first?.works.first,
                        route: .atlas
                    )
                    ExploreCard(
                        title: L("Qui l'a fait ?", "Who made it?", "¿Quién lo hizo?"),
                        subtitle: store.quizBest > 0
                            ? L("Le jeu · record : \(store.quizBest)", "The game · record: \(store.quizBest)", "El juego · récord: \(store.quizBest)")
                            : L("Le jeu : reconnaître l'artiste", "The game: identify the artist", "El juego: reconocer al artista"),
                        systemImage: "questionmark.bubble",
                        color: .orange,
                        image: catalogue.workOfTheDay().map { $0.0.key($0.1) },
                        route: .quiz
                    )
                    ExploreCard(
                        title: L("Les artistes", "Artists", "Los artistas"),
                        subtitle: L("\(store.artistTotal.formatted()) artistes, ateliers et cultures, de A à Z",
                                    "\(store.artistTotal.formatted()) artists, workshops and cultures, from A to Z",
                                    "\(store.artistTotal.formatted()) artistas, talleres y culturas, de la A a la Z"),
                        systemImage: "person.2",
                        color: .indigo,
                        image: store.index?.artist(named: "Vincent van Gogh")?.works.first ?? store.index?.artists.first?.works.first,
                        route: .artists
                    )
                    ExploreCard(
                        title: L("Styles et genres", "Styles and genres", "Estilos y géneros"),
                        subtitle: L("Mouvements, genres, techniques et sujets, dans les musées du monde",
                                    "Movements, genres, techniques and subjects, in the world's museums",
                                    "Movimientos, géneros, técnicas y temas, en los museos del mundo"),
                        systemImage: "paintpalette",
                        color: .brown,
                        image: store.index?.artist(named: "Claude Monet")?.works.first ?? store.index?.themes.dropFirst().first?.works.first,
                        route: .styles
                    )
                    ExploreCard(
                        title: L("Les thèmes", "Themes", "Los temas"),
                        subtitle: L("\(sections.themes.count.formatted()) thèmes · \(placed(sections.themes))",
                                    "\(sections.themes.count.formatted()) themes · \(placed(sections.themes))",
                                    "\(sections.themes.count.formatted()) temas · \(placed(sections.themes))"),
                        systemImage: "tag",
                        color: .pink,
                        image: store.index?.themes.first?.works.first,
                        route: .sections(.themes)
                    )
                    ExploreCard(
                        title: L("Les musées du monde", "Museums of the world", "Los museos del mundo"),
                        subtitle: L("\(sections.museums.count) collections où voir les œuvres en vrai",
                                    "\(sections.museums.count) collections where you can see the works for real",
                                    "\(sections.museums.count) colecciones donde ver las obras en persona"),
                        systemImage: "building.2",
                        color: .teal,
                        image: store.index?.collections.first?.works.first,
                        route: .sections(.museums)
                    )
                    ExploreCard(
                        title: L("Les techniques", "Techniques", "Las técnicas"),
                        subtitle: L("\(sections.techniques.count) techniques · \(placed(sections.techniques))",
                                    "\(sections.techniques.count) techniques · \(placed(sections.techniques))",
                                    "\(sections.techniques.count) técnicas · \(placed(sections.techniques))"),
                        systemImage: "paintbrush.pointed",
                        color: .purple,
                        image: store.index?.techniques.first?.works.dropFirst(3).first,
                        route: .sections(.techniques)
                    )
                }

                Button {
                    random = anyWork()
                } label: {
                    Label(L("Une œuvre au hasard", "A random work", "Una obra al azar"), systemImage: "dice")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)
                .sensoryFeedback(.impact, trigger: random)
            }
            .padding()
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(L("Explorer", "Explore", "Explorar"))
        .navigationDestination(item: $random) { route in
            RouteView(route: route, catalogue: catalogue)
        }
    }

    /// Une œuvre du musée ou des collections du monde, toutes avec la même chance.
    private func anyWork() -> Route? {
        let shown = catalogue.allWorks
        let world = store.collections?.collections.works
        let total = shown.count + (world?.count ?? 0)
        guard total > 0 else { return nil }
        let i = Int.random(in: 0..<total)
        if i < shown.count { return .work(shown[i].0.key(shown[i].1)) }
        return world.map { .collectionWork($0[i - shown.count].id) }
    }

    /// Le nombre d'œuvres rangées dans ces groupes (une œuvre peut être dans plusieurs).
    private func placed(_ groups: [LiveGroup]) -> String {
        let n = groups.reduce(0) { $0 + $1.total }
        return Lcount(n, ("œuvre rangée", "œuvres rangées"), ("work placed", "works placed"), ("obra clasificada", "obras clasificadas"))
    }
}

struct ExploreCard: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let color: Color
    let image: WorkKey?
    let route: Route

    @Environment(CatalogueStore.self) private var store

    var body: some View {
        NavigationLink(value: route) {
            ZStack(alignment: .bottomLeading) {
                RemoteImage(path: image.flatMap { store.catalogue?.work($0)?.1.image }, tint: color.opacity(0.3))
                    .frame(height: 190)
                LinearGradient(colors: [color.opacity(0.1), color.opacity(0.92)], startPoint: .top, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 4) {
                    Image(systemName: systemImage)
                        .font(.title2.bold())
                    Text(title)
                        .font(.title2.bold())
                    Text(subtitle)
                        .font(.subheadline)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(.snappy, value: subtitle)
                        .opacity(0.9)
                        .lineLimit(2)
                }
                .foregroundStyle(.white)
                .padding(18)
            }
            .clipShape(.rect(cornerRadius: 22))
            .contentShape(.rect(cornerRadius: 22))
            .hoverEffect(.lift)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

/// Toutes les œuvres, du plus ancien au plus récent, siècle par siècle.
struct TimelineView: View {
    let catalogue: Catalogue

    @Environment(CatalogueStore.self) private var store

    var body: some View {
        let centuries = store.sections.centuries
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 26, pinnedViews: [.sectionHeaders]) {
                    ForEach(centuries) { century in
                        Section {
                            VStack(alignment: .leading, spacing: 14) {
                                if !century.works.isEmpty { WorkRow(items: catalogue.works(century.works)) }
                                if !century.samples.isEmpty {
                                    CollectionRow(works: century.samples).padding(.horizontal)
                                    NavigationLink(value: Route.group(.centuries, century.id)) {
                                        Label(L("Tout le siècle", "The whole century", "Todo el siglo"), systemImage: "square.grid.2x2")
                                    }
                                    .buttonStyle(.glass)
                                    .padding(.horizontal)
                                }
                            }
                        } header: {
                            HStack(alignment: .firstTextBaseline) {
                                Text(century.title)
                                    .font(.title2.bold())
                                Spacer()
                                Text(worksCount(century.total))
                                    .monospacedDigit()
                                    .contentTransition(.numericText(value: Double(century.total)))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal)
                            .padding(.vertical, 8)
                            .background(.bar)
                            .id(century.id)
                        }
                    }
                    if let undated = store.index?.undated, !undated.isEmpty {
                        Section {
                            WorkRow(items: catalogue.works(undated))
                        } header: {
                            Text(L("Sans date précise", "No precise date", "Sin fecha precisa"))
                                .font(.title2.bold())
                                .padding(.horizontal)
                        }
                    }
                }
                .padding(.vertical)
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        ForEach(centuries) { century in
                            Button(century.title) {
                                withAnimation { proxy.scrollTo(century.id, anchor: .top) }
                            }
                        }
                    } label: {
                        Label(L("Aller au siècle", "Go to century", "Ir al siglo"), systemImage: "list.bullet")
                    }
                }
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(L("Chronologie", "Timeline", "Cronología"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Des groupes d'œuvres : les thèmes, les musées ou les techniques, avec les œuvres qui arrivent.
struct GroupsView: View {
    let catalogue: Catalogue
    let kind: SectionKind

    @Environment(CatalogueStore.self) private var store
    @State private var filter = ""

    private var title: String {
        switch kind {
        case .themes: L("Les thèmes", "Themes", "Los temas")
        case .museums: L("Les musées du monde", "Museums of the world", "Los museos del mundo")
        case .techniques: L("Les techniques", "Techniques", "Las técnicas")
        case .centuries: L("Chronologie", "Timeline", "Cronología")
        }
    }

    private var prompt: String {
        switch kind {
        case .themes: L("Un thème : nuit, mer, portrait…", "A theme: night, sea, portrait…", "Un tema: noche, mar, retrato…")
        case .museums: L("Un musée, une ville…", "A museum, a city…", "Un museo, una ciudad…")
        case .techniques: L("Huile, bronze, estampe…", "Oil, bronze, print…", "Óleo, bronce, estampa…")
        case .centuries: L("Un siècle…", "A century…", "Un siglo…")
        }
    }

    var body: some View {
        let all = store.sections.groups(kind)
        let q = folded(filter.trimmingCharacters(in: .whitespaces))
        let groups = q.isEmpty ? all : all.filter { folded(localizedCollectionText($0.title)).contains(q) }
        ScrollView {
            LiveBar()
                .padding([.horizontal, .top])
            if kind == .themes {
                FlowLayout(spacing: 10) {
                    ForEach(groups) { group in
                        NavigationLink(value: Route.group(kind, group.id)) {
                            HStack(spacing: 6) {
                                Text(group.title)
                                count(group)
                            }
                            .font(.callout)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Color.card, in: .capsule)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding()
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(groups) { group in
                        NavigationLink(value: Route.group(kind, group.id)) {
                            HStack(spacing: 14) {
                                thumbnail(group)
                                    .frame(width: 56, height: 56)
                                    .clipShape(.rect(cornerRadius: 10))
                                Text(localizedCollectionText(group.title))
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 8)
                                count(group)
                                Image(systemName: "chevron.right")
                                    .font(.caption.bold())
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal)
                            .padding(.vertical, 8)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        Divider().padding(.leading, 86)
                    }
                }
                .background(Color.card, in: .rect(cornerRadius: 18))
                .padding()
            }
        }
        .overlay {
            if groups.isEmpty, !filter.isEmpty {
                ContentUnavailableView.search(text: filter)
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(title)
        .searchable(text: $filter, prompt: prompt)
    }

    private func count(_ group: LiveGroup) -> some View {
        Text(group.total.formatted())
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .contentTransition(.numericText(value: Double(group.total)))
            .animation(.snappy, value: group.total)
    }

    @ViewBuilder
    private func thumbnail(_ group: LiveGroup) -> some View {
        if let key = group.works.first {
            RemoteImage(path: catalogue.work(key)?.1.image, maxPixels: 160)
        } else if let work = group.samples.first {
            CollectionThumb(work: work)
        } else {
            Color.secondary.opacity(0.15)
        }
    }
}

/// La page d'un groupe : ses œuvres dans les expositions, puis toutes celles des musées du monde.
struct LiveGroupView: View {
    let catalogue: Catalogue
    let kind: SectionKind
    let id: String

    @Environment(CatalogueStore.self) private var store
    @State private var slideshow = false

    var body: some View {
        if let group = store.sections.groups(kind).first(where: { $0.id == id }) {
            let items = catalogue.works(group.works)
            let title = localizedCollectionText(group.title)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if kind == .museums, case .museums(let keys) = group.filter, let museum = keys.first.flatMap({ store.collections?.collections.museum($0) }) {
                        MuseumHeader(museum: museum)
                    }
                    if !items.isEmpty {
                        if group.world > 0 {
                            Text(L("Dans les expositions", "In the exhibitions", "En las exposiciones"))
                                .font(.title2.bold())
                        }
                        Text(worksCount(items.count))
                            .foregroundStyle(.secondary)
                        WorkGrid(items: items, showExhibition: true)
                    }
                    if let filter = group.filter, let works = store.collections?.works(filter), !works.isEmpty {
                        if !items.isEmpty {
                            Text(L("Dans les musées du monde", "In the world's museums", "En los museos del mundo"))
                                .font(.title2.bold())
                                .padding(.top, 14)
                        }
                        CollectionBrowser(works: works)
                    } else if store.preparingWorld {
                        WorldComing()
                    }
                }
                .padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(title)
            .toolbar {
                if !items.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Button(L("Diaporama", "Slideshow", "Diapositivas"), systemImage: "play.rectangle") { slideshow = true }
                    }
                }
            }
            .fullScreenCover(isPresented: $slideshow) {
                SlideshowView(title: title, items: items.map { ($0.1, $0.2) })
            }
        } else {
            ContentUnavailableView(L("Introuvable", "Not found", "No encontrado"), systemImage: "questionmark.square.dashed")
        }
    }
}
