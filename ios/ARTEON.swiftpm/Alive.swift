import SwiftUI

// L'accueil vivant, le même que celui du site (public/direct/accueil.js) : à chaque ouverture d'autres tableaux
// dans les cadres et sur les cartes, des œuvres des musées qui défilent, des chiffres qui montent. Rien ne bouge
// si l'appareil demande moins d'animations, ni quand l'accueil n'est pas à l'écran.

// MARK: - Les cadres

/// Une œuvre dans un cadre, son image déjà reçue.
private struct Framed {
    var title: String
    var artist: String
    var route: Route
    var image: UIImage
}

/// Quatre tableaux au hasard, qui se retournent l'un après l'autre sur une autre œuvre.
struct LivingFrames: View {
    let catalogue: Catalogue

    @Environment(CatalogueStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var calm
    @Environment(\.scenePhase) private var phase
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var frames: [Framed?] = [nil, nil, nil, nil]
    @State private var angles: [Double] = [0, 0, 0, 0]
    @State private var visible = false
    @State private var turn = 0

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 14), count: sizeClass == .regular ? 4 : 2)
        LazyVGrid(columns: columns, spacing: 14) {
            ForEach(0..<4, id: \.self) { i in
                frame(i)
                    .rotation3DEffect(.degrees(angles[i]), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            }
        }
        .onScrollVisibilityChange(threshold: 0.1) { visible = $0 }
        .task { await fill() }
        .task(id: visible && phase == .active && !calm) {
            guard visible, phase == .active, !calm else { return }
            await turnThem()
        }
    }

    @ViewBuilder
    private func frame(_ i: Int) -> some View {
        if let framed = frames[i] {
            NavigationLink(value: framed.route) {
                VStack(spacing: 8) {
                    Image(uiImage: framed.image)
                        .resizable()
                        .scaledToFit()
                        .padding(5)
                        .background(Color.frameMat)
                        .padding(6)
                        .background(LinearGradient(colors: [.frameLight, .frameDark, .frameLight], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .shadow(color: .black.opacity(0.28), radius: 9, y: 7)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    VStack(spacing: 1) {
                        Text(framed.title).font(.caption.weight(.semibold))
                        Text(framed.artist).font(.caption2).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                }
                .frame(height: 220)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(framed.title), \(framed.artist)")
            .accessibilityAddTraits(.isLink)
            .transition(.opacity)
        } else {
            RoundedRectangle(cornerRadius: 4).fill(.quaternary.opacity(0.5)).frame(height: 220)
        }
    }

    /// Les quatre premiers, du musée embarqué : ils sont là tout de suite.
    private func fill() async {
        guard frames.allSatisfy({ $0 == nil }) else { return }
        for i in 0..<4 {
            guard let new = await embedded() else { return }
            withAnimation(.easeOut(duration: 0.4)) { frames[i] = new }
        }
    }

    private func turnThem() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(3.2))
            // Une fois sur deux, une œuvre des musées du monde.
            var new = turn % 2 == 1 ? await fromTheWorld() : nil
            if new == nil { new = await embedded() }
            guard let new, !Task.isCancelled else { continue }
            let i = turn % 4
            turn += 1
            withAnimation(.easeIn(duration: 0.32)) { angles[i] = 90 }
            try? await Task.sleep(for: .seconds(0.34))
            // Même interrompu, le cadre finit de se retourner.
            frames[i] = new
            angles[i] = -90
            withAnimation(.easeOut(duration: 0.42)) { angles[i] = 0 }
        }
    }

    private func embedded() async -> Framed? {
        for _ in 0..<6 {
            guard let exhibition = catalogue.exhibitions.randomElement(), let work = exhibition.works.randomElement(),
                  !frames.contains(where: { $0?.title == work.title }),
                  let image = await ImagePipeline.shared.image(work.image, maxPixels: 700) else { continue }
            return Framed(title: work.title, artist: work.artistName, route: .work(exhibition.key(work)), image: image)
        }
        return nil
    }

    private func fromTheWorld() async -> Framed? {
        guard let works = store.collections?.collections.works, let work = works.randomElement(), work.thumbURL != nil,
              let image = await ImagePipeline.shared.collectionThumbnail(work) else { return nil }
        return Framed(title: work.title, artist: work.artist, route: .collectionWork(work.id), image: image)
    }
}

private extension Color {
    static let frameMat = Color(red: 0.97, green: 0.96, blue: 0.93)
    static let frameLight = Color(red: 0.80, green: 0.64, blue: 0.34)
    static let frameDark = Color(red: 0.50, green: 0.36, blue: 0.15)
}

// MARK: - Le fil

/// Les œuvres du fil : celles qui viennent d'arriver, puis d'autres au hasard. N'y entrent que celles dont
/// l'image est déjà là.
@MainActor
private final class Tape {
    private var ready: [CollectionWork] = []
    private var placed: [Int: CollectionWork] = [:]
    /// Celles déjà passées, qui reviennent quand rien de neuf n'attend.
    private var past: [CollectionWork] = []
    private var seen = Set<String>()
    private var again = 0

    var waiting: Int { ready.count }
    var isEmpty: Bool { ready.isEmpty && past.isEmpty }

    func isNew(_ work: CollectionWork) -> Bool { !seen.contains(work.id) }

    func add(_ work: CollectionWork) {
        if seen.insert(work.id).inserted { ready.append(work) }
    }

    func skip(_ work: CollectionWork) { seen.insert(work.id) }

    /// L'œuvre à cette place du fil : une fois posée, elle n'en change plus.
    func work(_ place: Int) -> CollectionWork? {
        if let work = placed[place] { return work }
        let work: CollectionWork
        if !ready.isEmpty {
            work = ready.removeFirst()
            past.append(work)
            if past.count > 60 { past.removeFirst() }
        } else {
            guard !past.isEmpty else { return nil }
            again += 1
            work = past[again % past.count]
        }
        placed[place] = work
        if placed.count > 80 { placed = placed.filter { $0.key > place - 40 } }
        return work
    }
}

/// Une vignette du fil. Elle n'est redessinée que si son œuvre change, pas à chaque image du défilement.
private struct TapeCard: View, Equatable {
    let work: CollectionWork
    static let width: CGFloat = 150

    nonisolated static func == (a: TapeCard, b: TapeCard) -> Bool { a.work.id == b.work.id }

    var body: some View {
        NavigationLink(value: Route.collectionWork(work.id)) {
            VStack(alignment: .leading, spacing: 5) {
                CollectionThumb(work: work)
                    .frame(width: Self.width, height: 176)
                    .clipShape(.rect(cornerRadius: 12))
                    .shadow(color: .black.opacity(0.18), radius: 7, y: 5)
                Text(work.title).font(.caption.weight(.semibold)).lineLimit(1)
                Text(work.artist).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(width: Self.width, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

/// Les œuvres des musées, qui défilent sans fin.
struct LivingRibbon: View {
    @Environment(CatalogueStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var calm
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.scenePhase) private var phase
    @State private var tape = Tape()
    @State private var started: Date?
    @State private var visible = false
    @State private var width: CGFloat = 400

    private static let step = TapeCard.width + 14, speed = 38.0

    var body: some View {
        if calm || voiceOver {
            ArrivalsRow()
        } else {
            VStack(alignment: .leading, spacing: 10) {
                if started != nil {
                    SectionTitle(L("Elles arrivent des musées", "Arriving from the museums", "Llegan de los museos"))
                        .padding(.horizontal)
                }
                // Toujours là, même vide : c'est elle qui dit si le fil est à l'écran.
                SwiftUI.TimelineView(.animation(paused: started == nil || !visible || phase != .active)) { time in
                    row(at: started.map { time.date.timeIntervalSince($0) * Self.speed } ?? 0)
                }
                .frame(maxWidth: .infinity, minHeight: started == nil ? 1 : 226, alignment: .topLeading)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .onScrollVisibilityChange(threshold: 0.05) { visible = $0 }
            }
            .task(id: visible && phase == .active) {
                guard visible, phase == .active else { return }
                await feed()
            }
        }
    }

    /// Les seules vignettes à l'écran, chacune à sa place.
    private func row(at offset: Double) -> some View {
        let first = Int((offset - 16) / Self.step) - (offset < 16 ? 1 : 0)
        let count = Int(width / Self.step) + 3
        return ZStack(alignment: .topLeading) {
            ForEach(first..<(first + count), id: \.self) { place in
                if place >= 0, started != nil, let work = tape.work(place) {
                    TapeCard(work: work)
                        .equatable()
                        .offset(x: 16 + CGFloat(place) * Self.step - offset)
                }
            }
        }
    }

    /// Prépare les suivantes, tant que le fil est à l'écran : quelques-unes d'avance, pas plus.
    private func feed() async {
        var prepared = 0
        while !Task.isCancelled {
            guard tape.waiting < 8, let work = next() else {
                try? await Task.sleep(for: .seconds(1))
                continue
            }
            if await ImagePipeline.shared.collectionThumbnail(work) != nil {
                tape.add(work)
                prepared += 1
                if started == nil, tape.waiting >= 3 { withAnimation(.easeOut(duration: 0.5)) { started = Date() } }
                // Après une cinquantaine, celles déjà reçues repassent : une nouvelle de temps en temps suffit.
                if prepared > 50 { try? await Task.sleep(for: .seconds(8)) }
            } else if !Task.isCancelled {
                tape.skip(work)
                try? await Task.sleep(for: .seconds(0.5))
            }
        }
    }

    private func next() -> CollectionWork? {
        if let new = store.arrivals.first(where: { $0.thumbURL != nil && tape.isNew($0) }) { return new }
        guard let works = store.collections?.collections.works, !works.isEmpty else { return nil }
        for _ in 0..<20 {
            if let work = works.randomElement(), work.thumbURL != nil, tape.isNew(work) { return work }
        }
        return nil
    }
}

// MARK: - Les chiffres et les couvertures

/// Un nombre qui monte jusqu'à sa valeur, dès qu'on le voit.
struct RisingNumber: View {
    let value: Int
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var shown = 0.0

    var body: some View {
        Rising(value: calm ? Double(value) : shown)
            .onAppear { rise() }
            .onChange(of: value) { rise() }
            .accessibilityLabel(value.formatted())
    }

    private func rise() {
        withAnimation(calm ? nil : .easeOut(duration: 1.5)) { shown = Double(value) }
    }

    private struct Rising: View, Animatable {
        var value: Double
        nonisolated var animatableData: Double {
            get { value }
            set { value = newValue }
        }
        var body: some View { Text(Int(value.rounded()), format: .number) }
    }
}

/// La couverture d'une exposition : une de ses œuvres au hasard, et une autre de temps en temps.
struct LivingCover: View {
    let exhibition: Exhibition

    @Environment(\.accessibilityReduceMotion) private var calm
    @Environment(\.scenePhase) private var phase
    @State private var image: UIImage?
    @State private var path: String?
    @State private var visible = false

    var body: some View {
        Rectangle()
            .fill(exhibition.accentColor.opacity(0.25))
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .id(path)
                        .transition(.opacity)
                }
            }
            .clipped()
            .onScrollVisibilityChange(threshold: 0.2) { visible = $0 }
            .task { if image == nil { await change() } }
            .task(id: visible && phase == .active && !calm) {
                guard visible, phase == .active, !calm else { return }
                while !Task.isCancelled {
                    // Chacune à son heure : elles ne changent pas toutes ensemble.
                    try? await Task.sleep(for: .seconds(Double.random(in: 5...14)))
                    if !Task.isCancelled { await change() }
                }
            }
    }

    private func change() async {
        let choices = exhibition.works.map(\.image).filter { $0 != path }
        guard let new = choices.randomElement() ?? exhibition.coverImage,
              let loaded = await ImagePipeline.shared.image(new, maxPixels: 700), !Task.isCancelled else { return }
        withAnimation(.easeInOut(duration: 0.9)) { (image, path) = (loaded, new) }
    }
}
