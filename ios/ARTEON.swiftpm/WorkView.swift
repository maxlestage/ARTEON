import SwiftUI

/// Une œuvre : son image à agrandir, son cartel, sa notice complète, son artiste. Sur iPad
/// à l'horizontale, l'image à gauche et le texte à droite ; précédente et suivante dans la
/// barre.
struct WorkView: View {
    let exhibition: Exhibition

    @Environment(CatalogueStore.self) private var store
    @Environment(Narrator.self) private var narrator
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var index: Int
    @State private var zooming = false

    init(exhibition: Exhibition, work: Work) {
        self.exhibition = exhibition
        _index = State(initialValue: exhibition.works.firstIndex(of: work) ?? 0)
    }

    private var work: Work { exhibition.works[index] }
    private var key: WorkKey { exhibition.key(work) }

    var body: some View {
        GeometryReader { geo in
            if sizeClass == .regular && geo.size.width > geo.size.height * 1.1 {
                HStack(spacing: 0) {
                    picture
                        .padding(40)
                        .frame(width: geo.size.width * 0.55)
                        .frame(maxHeight: .infinity)
                        .background(Color.galleryWall)
                    ScrollView {
                        WorkText(exhibition: exhibition, work: work)
                            .padding(32)
                    }
                }
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        picture
                            .padding(24)
                            .frame(height: max(geo.size.height * 0.55, 280))
                            .frame(maxWidth: .infinity)
                            .background(Color.galleryWall)
                        WorkText(exhibition: exhibition, work: work)
                            .padding()
                            .padding(.bottom, 32)
                    }
                }
            }
        }
        .id(index)
        .onAppear { store.visited(key) }
        .onChange(of: index) {
            narrator.stop()
            store.visited(key)
        }
        .onDisappear { narrator.stop() }
        .navigationTitle(exhibition.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                let favorite = store.isFavorite(key)
                Button {
                    store.toggleFavorite(key)
                } label: {
                    Label(
                        favorite ? L("Retirer des favoris", "Remove from favourites", "Quitar de favoritos") : L("Ajouter aux favoris", "Add to favourites", "Añadir a favoritos"),
                        systemImage: favorite ? "heart.fill" : "heart"
                    )
                }
                .tint(favorite ? Color.red : nil)
                .sensoryFeedback(.selection, trigger: favorite)

                ListenButton(id: key.text, text: { work.spokenText(in: exhibition) })

                NavigationLink(value: Route.gallery(exhibition.slug, work: work.slug)) {
                    Label(L("Voir dans la galerie 3D", "See in the 3D gallery", "Ver en la galería 3D"), systemImage: "view.3d")
                }
            }
            ToolbarItemGroup(placement: .secondaryAction) {
                Button(L("Œuvre précédente", "Previous work", "Obra anterior"), systemImage: "chevron.left") { step(-1) }
                    .disabled(index == 0)
                Button(L("Œuvre suivante", "Next work", "Obra siguiente"), systemImage: "chevron.right") { step(1) }
                    .disabled(index >= exhibition.works.count - 1)
                ShareWorkButton(exhibition: exhibition, work: work)
            }
        }
        .fullScreenCover(isPresented: $zooming) {
            ZoomView(path: work.image, title: work.title)
        }
    }

    private var picture: some View {
        RemoteImage(path: work.image, contentMode: .fit, tint: .clear, maxPixels: 2000)
            .aspectRatio(work.aspect, contentMode: .fit)
            .padding(8)
            .background(Color(red: 0.17, green: 0.14, blue: 0.13))
            .shadow(color: .black.opacity(0.35), radius: 20, y: 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
            .onTapGesture { zooming = true }
            .accessibilityLabel(work.title + L(", toucher pour agrandir", ", tap to enlarge", ", toque para ampliar"))
            .accessibilityAddTraits(.isButton)
    }

    private func step(_ delta: Int) {
        let next = index + delta
        guard exhibition.works.indices.contains(next) else { return }
        withAnimation(.easeInOut(duration: 0.2)) { index = next }
    }
}

/// Le cartel et la notice d'une œuvre.
struct WorkText: View {
    let exhibition: Exhibition
    let work: Work

    @Environment(CatalogueStore.self) private var store

    private var accent: Color { exhibition.accentColor }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(work.title)
                .font(.title.bold())
            Text(work.byline)
                .font(.title3)
                .foregroundStyle(.secondary)
                .padding(.top, 4)

            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 6) {
                fact(L("Technique", "Medium", "Técnica"), work.technique)
                fact(L("Collection", "Collection", "Colección"), work.collection)
                if exhibition.rooms.indices.contains(work.room) {
                    fact(L("Salle", "Room", "Sala"), exhibition.rooms[work.room].name)
                }
            }
            .padding(.top, 16)

            if !work.note.isEmpty {
                Text(work.note)
                    .italic()
                    .lineSpacing(3)
                    .padding(.top, 18)
            }

            ForEach(work.notice.sections, id: \.title) { section in
                heading(section.title)
                Text(section.text).lineSpacing(4)
            }

            if !work.notice.details.isEmpty {
                heading(L("À regarder de près", "Look closely", "Para mirar de cerca"))
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(work.notice.details, id: \.self) { detail in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Circle().fill(accent).frame(width: 7, height: 7)
                            Text(detail).lineSpacing(3)
                        }
                    }
                }
            }

            if !work.notice.themes.isEmpty {
                heading(L("Thèmes", "Themes", "Temas"))
                FlowLayout {
                    ForEach(work.notice.themes, id: \.self) { theme in
                        NavigationLink(value: Route.group(.themes, store.index?.theme(named: theme)?.id ?? theme)) {
                            Text(theme)
                                .font(.subheadline)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(accent.opacity(0.12), in: .capsule)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if !work.notice.anecdote.isEmpty {
                heading(L("Le saviez-vous ?", "Did you know?", "¿Sabía que…?"))
                Text(work.notice.anecdote)
                    .lineSpacing(4)
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(accent.opacity(0.1), in: .rect(cornerRadius: 14))
            }

            if let artist = exhibition.artist(named: work.artist) {
                heading(L("L'artiste", "The artist", "El artista"))
                ArtistRow(artist: artist)
                NavigationLink(value: Route.artist(artist.name)) {
                    Label(L("Toutes ses œuvres au musée", "All their works in the museum", "Todas sus obras en el museo"), systemImage: "person.crop.rectangle.stack")
                }
            } else if !work.artist.isEmpty {
                heading(L("L'artiste", "The artist", "El artista"))
                NavigationLink(value: Route.artist(work.artist)) {
                    Label(work.artistName, systemImage: "person.crop.rectangle.stack")
                }
            }

            OtherWorks(exhibition: exhibition, work: work)

            if let credit = work.credit, !credit.author.isEmpty {
                heading(L("Reproduction", "Reproduction", "Reproducción"))
                Text("\(credit.author) · \(credit.licence)")
                    .font(.subheadline)
                if credit.source.hasPrefix("https://"), let url = URL(string: credit.source) {
                    Link(destination: url) {
                        Label(L("Source", "Source", "Fuente"), systemImage: "arrow.up.right.square")
                    }
                    .padding(.top, 4)
                }
            }
        }
        .frame(maxWidth: 720, alignment: .leading)
        .textSelection(.enabled)
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(.headline)
            .foregroundStyle(accent)
            .padding(.top, 26)
            .padding(.bottom, 8)
    }

    @ViewBuilder
    private func fact(_ label: String, _ value: String) -> some View {
        if !value.isEmpty {
            GridRow {
                Text(label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.subheadline)
            }
        }
    }
}

/// L'image en grand, sur fond noir : pincer pour agrandir, glisser pour se déplacer,
/// toucher deux fois pour revenir.
struct ZoomView: View {
    let path: String
    let title: String

    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        NavigationStack {
            RemoteImage(path: path, contentMode: .fit, tint: .clear, maxPixels: nil)
                .scaleEffect(scale)
                .offset(offset)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(magnify.simultaneously(with: drag))
                .onTapGesture(count: 2) { reset() }
                .background(Color.black.ignoresSafeArea())
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("Fermer", "Close", "Cerrar"), systemImage: "xmark") { dismiss() }
                    }
                }
        }
        .preferredColorScheme(.dark)
    }

    private var magnify: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                scale = min(max(lastScale * value.magnification, 1), 8)
            }
            .onEnded { _ in
                lastScale = scale
                if scale <= 1.01 { reset() }
            }
    }

    private var drag: some Gesture {
        DragGesture()
            .onChanged { value in
                guard scale > 1 else { return }
                offset = CGSize(
                    width: lastOffset.width + value.translation.width,
                    height: lastOffset.height + value.translation.height
                )
            }
            .onEnded { _ in lastOffset = offset }
    }

    private func reset() {
        withAnimation(.spring) {
            scale = 1
            lastScale = 1
            offset = .zero
            lastOffset = .zero
        }
    }
}

/// Les autres œuvres du même artiste, dans tout le musée.
struct OtherWorks: View {
    let exhibition: Exhibition
    let work: Work

    @Environment(CatalogueStore.self) private var store

    var body: some View {
        if let catalogue = store.catalogue {
            let others = catalogue.works(by: work.artist, except: exhibition.key(work))
                .prefix(20)
                .map { (key: $0.0.key($0.1), exhibition: $0.0, work: $0.1) }
            if !others.isEmpty {
                Text(L("Du même artiste", "By the same artist", "Del mismo artista"))
                    .font(.headline)
                    .foregroundStyle(exhibition.accentColor)
                    .padding(.top, 26)
                    .padding(.bottom, 8)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(others, id: \.key) { other in
                            NavigationLink(value: Route.work(other.key)) {
                                WorkCard(work: other.work, subtitle: other.exhibition.name)
                                    .frame(width: 170)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .scrollClipDisabled()
            }
        }
    }
}

/// Partager une œuvre : son cartel, et la page de sa reproduction (Wikimedia Commons, un musée).
struct ShareWorkButton: View {
    let exhibition: Exhibition
    let work: Work

    private var caption: String {
        var lines = [work.title, work.byline]
        if !work.collection.isEmpty { lines.append(work.collection) }
        lines.append(L("Vu dans ARTEON", "Seen in ARTEON", "Visto en ARTEON") + " · \(exhibition.name)")
        return lines.joined(separator: "\n")
    }

    var body: some View {
        let label = Label(L("Partager", "Share", "Compartir"), systemImage: "square.and.arrow.up")
        if let source = work.credit.flatMap({ URL(string: $0.source) }) {
            ShareLink(item: source, subject: Text(work.title), message: Text(caption)) { label }
        } else {
            ShareLink(item: caption, subject: Text(work.title)) { label }
        }
    }
}
