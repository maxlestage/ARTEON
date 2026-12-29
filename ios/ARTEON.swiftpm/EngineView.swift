// La galerie 3D (Rust et Metal, crates/arteon-ios). La bibliothèque est bâtie par GitHub : sans elle, dans
// Swift Playgrounds par exemple, cet écran n'existe pas et la galerie du site (GalleryView.swift) s'ouvre.

import SwiftUI

#if canImport(ArteonMoteur)
import ArteonMoteur
import ImageIO

/// Ce qu'un musée du nouveau moteur (`moteur/<exposition>.json`) dit à l'application ; le reste est
/// pour le moteur.
private struct EngineMuseum: Decodable, Sendable {
    struct Painting: Decodable, Sendable {
        var slug: String
        var image: String
    }
    struct Sculpture: Decodable, Sendable {
        var slug: String
        var maillage: String
    }
    var oeuvres: [Painting]
    var sculptures: [Sculpture]
}

/// Une œuvre de l'aile, comme la lit le moteur (`arteon_agrandir`).
private struct EngineGuest: Encodable {
    var slug, titre, artiste, annee: String
    var image = ""
    /// Largeur / hauteur.
    var proportions: Double
}

/// Une image décodée : quatre octets par point (RGBA), ligne par ligne depuis le haut.
private struct Pixels: Sendable {
    var width: Int
    var height: Int
    var bytes: [UInt8]

    init?(_ image: CGImage) {
        width = image.width
        height = image.height
        bytes = [UInt8](repeating: 0, count: width * height * 4)
        let (w, h) = (width, height)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            guard let context = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                          bytesPerRow: w * 4, space: space, bitmapInfo: info) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
    }

    /// Une image du musée embarqué, réduite si son plus grand côté dépasse `side`.
    static func read(_ path: String, side: Int) -> Pixels? {
        LocalServer.shared.answer(path).flatMap { decode($0.data, side: side) }
    }

    static func decode(_ data: Data, side: Int) -> Pixels? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).flatMap(Pixels.init)
    }
}

/// Ce que l'écran et la scène se disent.
@MainActor
@Observable
final class EngineVisit {
    var free = false
    var paused = false
    /// La voix lit chaque œuvre, et la visite guidée attend qu'elle ait fini (`held`).
    var commented = false
    @ObservationIgnored var held = false
    /// L'œuvre regardée, par son adresse dans l'exposition, ou son identifiant si elle est de l'aile.
    var focus: String?
    /// Les œuvres des collections du monde accrochées dans l'aile, dans l'ordre.
    var wing: [CollectionWork] = []
    /// Où est le visiteur sur le plan : x, z et son cap.
    @ObservationIgnored var place: [Float]?
    /// L'œuvre devant laquelle aller à la prochaine image.
    @ObservationIgnored var target: String?
    /// L'adresse de la grande image d'une œuvre du monde, chez son musée.
    @ObservationIgnored var largeImage: (@MainActor (CollectionWork) async -> String?)?
    var failure: String?
    /// La part de l'écran que l'interface couvre en bas, de 0 à 1.
    @ObservationIgnored var covered: Float = 0
    /// Les gestes depuis la dernière image.
    @ObservationIgnored var jump: Int32 = 0
    @ObservationIgnored var turn: Float = 0
    @ObservationIgnored var tilt: Float = 0
    /// Le joystick, de -1 à 1 : vers la droite et vers l'avant.
    @ObservationIgnored var walk = CGSize.zero

    /// La visite commence devant `work`, ou à l'entrée.
    init(work: String?) { focus = work }
}

/// La scène : une couche Metal où le moteur dessine, à chaque image de l'écran. La visite s'ouvre quand
/// la vue apparaît et se ferme quand elle disparaît.
@MainActor
final class EngineSceneView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }

    private let exhibition: Exhibition
    private let visit: EngineVisit
    /// Dans « Mon musée », les œuvres à accrocher ; `nil` : l'aile d'une exposition.
    private let favorites: [CollectionWork]?
    /// La visite, dans le moteur.
    private var engine: OpaquePointer?
    private var museum: EngineMuseum?
    private var link: CADisplayLink?
    private var loading: Task<Void, Never>?
    private var hanging: Task<Void, Never>?
    /// Les œuvres du monde, pour l'aile ; `nil` tant qu'elles n'ont pas été lues.
    var collections: CollectionIndex? {
        didSet { hang() }
    }
    private var last: CFTimeInterval?
    private var pixels = CGSize.zero
    private var seen: Int32 = -1

    init(exhibition: Exhibition, visit: EngineVisit, favorites: [CollectionWork]?) {
        self.exhibition = exhibition
        self.visit = visit
        self.favorites = favorites
        super.init(frame: .zero)
        isOpaque = true
        backgroundColor = .black
        isAccessibilityElement = false
        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(look)))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    /// Un doigt qui glisse tourne la tête, comme si l'on tirait l'image.
    @objc private func look(_ gesture: UIPanGestureRecognizer) {
        let move = gesture.translation(in: self)
        gesture.setTranslation(.zero, in: self)
        visit.turn -= Float(move.x) * 0.004
        visit.tilt -= Float(move.y) * 0.004
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { close() } else { setNeedsLayout() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let window else { return }
        // Deux points par point d'écran suffisent : les bords sont déjà lissés.
        let scale = min(window.screen.scale, 2)
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        guard size.width >= 1, size.height >= 1 else { return }
        layer.contentsScale = scale
        if engine == nil {
            pixels = size
            open()
        } else if size != pixels {
            pixels = size
            arteon_taille(engine, UInt32(size.width), UInt32(size.height))
        }
    }

    private func open() {
        guard visit.failure == nil else { return }
        let hall = favorites == nil ? LocalServer.shared.answer("moteur/\(exhibition.slug).json")?.data : Data(PersonalMuseum.hall.utf8)
        guard let data = hall,
              let museum = try? JSONDecoder().decode(EngineMuseum.self, from: data) else {
            fail(L("Ce musée n'est pas dans l'application.", "This museum is not in the app.", "Este museo no está en la aplicación."))
            return
        }
        var reason = [CChar](repeating: 0, count: 512)
        let layer = Unmanaged.passUnretained(self.layer).toOpaque()
        engine = data.withUnsafeBytes { bytes in
            arteon_ouvrir(layer, UInt32(pixels.width), UInt32(pixels.height),
                          bytes.bindMemory(to: UInt8.self).baseAddress, data.count, &reason, reason.count)
        }
        guard engine != nil else { return fail(Self.text(reason)) }
        self.museum = museum
        // De retour d'une fiche : la visite reprend devant la même œuvre.
        visit.target = visit.focus
        let link = CADisplayLink(target: self, selector: #selector(draw(link:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
        load(museum)
        hang()
        if hanging == nil { forgetTarget() }
    }

    /// L'œuvre où retourner n'est pas dans cette visite : on reste où l'on est.
    private func forgetTarget() {
        if let target = visit.target, !slugs.contains(target) { visit.target = nil }
    }

    /// Un texte du moteur, terminé par un zéro.
    private static func text(_ bytes: [CChar]) -> String {
        String(decoding: bytes.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// Plus tard : changer l'état pendant la mise en page redemanderait une mise en page.
    private func fail(_ reason: String) {
        Task { visit.failure = reason }
    }

    private func close() {
        link?.invalidate()
        link = nil
        loading?.cancel()
        loading = nil
        hanging?.cancel()
        hanging = nil
        sharpening?.cancel()
        sharpening = nil
        blurry = [:]
        wing = []
        last = nil
        seen = -1
        if let engine { arteon_fermer(engine) }
        engine = nil
        museum = nil
    }

    /// Les œuvres accrochées dans l'aile de cette visite.
    private var wing: [String] = []
    /// Les proportions (largeur / hauteur) des œuvres de l'aile qui n'ont encore que leur vignette.
    private var blurry: [String: Double] = [:]
    private var sharpening: Task<Void, Never>?

    /// Devant une œuvre de l'aile, accrochée avec sa vignette : sa grande image la remplace, si l'on reste
    /// et si elle a les mêmes proportions (certaines vignettes sont recadrées).
    private func sharpen(_ id: String) {
        sharpening?.cancel()
        sharpening = nil
        guard let ratio = blurry[id], let k = wing.firstIndex(of: id), let museum, let largeImage = visit.largeImage,
              let work = visit.wing.first(where: { $0.id == id }) else { return }
        sharpening = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let address = await largeImage(work), !Task.isCancelled,
                  let data = await ImageStore.shared.data(for: address), !Task.isCancelled else { return }
            let image = await Task.detached(priority: .userInitiated) { Pixels.decode(data, side: 1024) }.value
            guard !Task.isCancelled, let self, let engine, let image else { return }
            blurry[id] = nil
            guard abs(Double(image.width) / Double(max(image.height, 1)) / ratio - 1) < 0.03 else { return }
            arteon_image(engine, UInt32(museum.oeuvres.count + k), UInt32(image.width), UInt32(image.height), image.bytes)
        }
    }

    /// Les œuvres dans l'ordre du moteur : les tableaux, ceux de l'aile, puis les sculptures.
    private var slugs: [String] {
        (museum?.oeuvres.map(\.slug) ?? []) + wing + (museum?.sculptures.map(\.slug) ?? [])
    }

    /// L'aile : des œuvres des collections du monde liées à l'exposition, accrochées pendant la visite une
    /// fois leurs images arrivées. Sans Internet, ou sans mur libre, le musée reste comme il est.
    private func hang() {
        guard hanging == nil, engine != nil, let museum, favorites != nil || collections != nil else { return }
        let (favorites, collections) = (favorites, collections)
        let exhibition = exhibition
        hanging = Task { [weak self] in
            let works: [CollectionWork]
            if let favorites {
                works = favorites
            } else {
                works = await Task.detached(priority: .utility) {
                    let rule = LocalServer.shared.answer("monde/liens_expositions.json").flatMap { WingRule.of(exhibition.slug, in: $0.data) }
                    return collections?.wing(of: exhibition, rule: rule, limit: 24) ?? []
                }.value
            }
            let images = await Self.images(of: works)
            let hung = works.filter { images[$0.id] != nil }
            let guests = hung.map { work in
                let image = images[work.id]!
                return EngineGuest(slug: work.id, titre: work.title, artiste: displayArtist(work.artist), annee: Self.year(work),
                                   proportions: Double(image.width) / Double(max(image.height, 1)))
            }
            guard !Task.isCancelled, let self, let engine, let data = try? JSONEncoder().encode(guests) else { return }
            defer { forgetTarget() }
            // Rien encore : d'autres œuvres arriveront peut-être des musées.
            guard !guests.isEmpty else { return hanging = nil }
            let done = data.withUnsafeBytes { arteon_agrandir(engine, $0.bindMemory(to: UInt8.self).baseAddress, data.count) }
            guard done else { return }
            wing = hung.map(\.id)
            // Pour les captures d'écran : tout droit dans l'aile.
            if UserDefaults.standard.bool(forKey: "aile") { visit.target = wing.first }
            // Rien à voir dans le hall de « Mon musée » : la visite commence devant la première œuvre.
            if favorites != nil, visit.target == nil { visit.target = wing.first }
            visit.wing = hung
            blurry = Dictionary(guests.map { ($0.slug, $0.proportions) }, uniquingKeysWith: { first, _ in first })
            seen = -1
            for (k, work) in hung.enumerated() {
                guard !Task.isCancelled, let engine = self.engine, let image = images[work.id] else { return }
                let i = UInt32(museum.oeuvres.count + k)
                arteon_image(engine, i, UInt32(image.width), UInt32(image.height), image.bytes)
                if let label = Self.label(work.title, [displayArtist(work.artist), Self.year(work)]) {
                    arteon_cartel(engine, i, UInt32(label.width), UInt32(label.height), label.bytes)
                }
                // Une œuvre par image de l'écran : la visite ne s'arrête pas pendant l'accrochage.
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    private static func year(_ work: CollectionWork) -> String { work.date ?? work.year.map(String.init) ?? "" }

    /// Les vignettes de ces œuvres, celles qui arrivent en vingt secondes : un musée lent ne retient pas
    /// les autres.
    private static func images(of works: [CollectionWork]) async -> [String: Pixels] {
        let (stream, arrived) = AsyncStream.makeStream(of: (String, Pixels?).self)
        let tasks = works.map { work in
            Task.detached(priority: .utility) {
                var data: Data?
                if let address = work.thumbURL { data = await ImageStore.shared.data(for: address) }
                arrived.yield((work.id, data.flatMap { Pixels.decode($0, side: 512) }))
            }
        }
        let limit = Task {
            try? await Task.sleep(for: .seconds(20))
            arrived.finish()
        }
        defer {
            limit.cancel()
            tasks.forEach { $0.cancel() }
        }
        var images: [String: Pixels] = [:]
        var waiting = works.count
        guard waiting > 0 else { return [:] }
        for await (id, image) in stream {
            images[id] = image
            waiting -= 1
            if waiting == 0 { break }
        }
        return images
    }

    /// Les cartels, les images et les sculptures, l'un après l'autre ; le décodage se fait hors du fil
    /// d'affichage.
    private func load(_ museum: EngineMuseum) {
        // Toutes les images d'un musée tiennent dans 250 Mo, réductions comprises.
        let share = 250_000_000.0 / Double(max(museum.oeuvres.count, 1)) / 5.4
        let side = min(2048, max(512, Int(share.squareRoot())))
        let works = Dictionary(exhibition.works.map { ($0.slug, $0) }, uniquingKeysWith: { first, _ in first })
        loading = Task { [weak self] in
            for (i, painting) in museum.oeuvres.enumerated() {
                guard let work = works[painting.slug], let label = Self.label(work.title, [work.artistName, work.year]) else { continue }
                guard !Task.isCancelled, let engine = self?.engine else { return }
                arteon_cartel(engine, UInt32(i), UInt32(label.width), UInt32(label.height), label.bytes)
            }
            for (i, sculpture) in museum.sculptures.enumerated() {
                let data = await Task.detached { LocalServer.shared.answer(sculpture.maillage)?.data }.value
                guard !Task.isCancelled, let engine = self?.engine else { return }
                guard let data else { continue }
                data.withUnsafeBytes { bytes in
                    _ = arteon_sculpture(engine, UInt32(i), bytes.bindMemory(to: UInt8.self).baseAddress, data.count)
                }
            }
            for (i, painting) in museum.oeuvres.enumerated() {
                let image = await Task.detached(priority: .userInitiated) { Pixels.read(painting.image, side: side) }.value
                guard !Task.isCancelled, let engine = self?.engine else { return }
                guard let image else { continue }
                arteon_image(engine, UInt32(i), UInt32(image.width), UInt32(image.height), image.bytes)
            }
        }
    }

    /// Le cartel d'un tableau, dans la langue de l'application : son titre, puis son artiste et son année.
    private static func label(_ title: String, _ lines: [String]) -> Pixels? {
        let size = CGSize(width: 384, height: 240)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(red: 0.97, green: 0.957, blue: 0.925, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let ink = UIColor(red: 0.114, green: 0.102, blue: 0.086, alpha: 1)
            let style = NSMutableParagraphStyle()
            style.paragraphSpacing = 8
            let text = NSMutableAttributedString(
                string: title + "\n",
                attributes: [.font: UIFont.systemFont(ofSize: 30, weight: .semibold), .foregroundColor: ink, .paragraphStyle: style]
            )
            text.append(NSAttributedString(
                string: lines.filter { !$0.isEmpty }.joined(separator: "\n"),
                attributes: [.font: UIFont.systemFont(ofSize: 24), .foregroundColor: ink]
            ))
            text.draw(with: CGRect(x: 24, y: 24, width: 336, height: 192),
                      options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
        }
        return image.cgImage.flatMap(Pixels.init)
    }

    @objc private func draw(link: CADisplayLink) {
        guard let engine else { return }
        let dt = last.map { link.timestamp - $0 } ?? 0
        last = link.timestamp
        var asked = ArteonGestes()
        asked.libre = visit.free
        asked.pause = visit.paused
        asked.attend = visit.held
        asked.saut = visit.jump
        asked.avance = Float(visit.walk.height)
        asked.cote = Float(visit.walk.width)
        asked.tourne = visit.turn
        asked.penche = visit.tilt
        (visit.jump, visit.turn, visit.tilt) = (0, 0, 0)
        arteon_bandes(engine, 0, visit.covered)
        if let target = visit.target, let i = slugs.firstIndex(of: target) {
            visit.target = nil
            arteon_aller(engine, UInt32(i))
        }
        let now = arteon_avancer(engine, Float(dt), &asked)
        if now == -2 {
            var reason = [CChar](repeating: 0, count: 512)
            arteon_panne(engine, &reason, reason.count)
            close()
            return fail(Self.text(reason))
        }
        var place: [Float] = [0, 0, 0]
        if arteon_place(engine, &place) { visit.place = place }
        // Une seule fois par œuvre : l'écran se redessine quand elle change.
        if now != seen {
            seen = now
            // De retour devant une œuvre de l'aile, qui n'est pas encore accrochée : elle reste celle qu'on regarde.
            guard visit.target == nil else { return }
            let slugs = slugs
            if now >= 0, Int(now) < slugs.count {
                visit.focus = slugs[Int(now)]
                sharpen(slugs[Int(now)])
            }
        }
    }
}

private struct EngineScene: UIViewRepresentable {
    let exhibition: Exhibition
    let visit: EngineVisit
    let collections: CollectionIndex?
    let favorites: [CollectionWork]?

    func makeUIView(context: Context) -> EngineSceneView {
        EngineSceneView(exhibition: exhibition, visit: visit, favorites: favorites)
    }
    func updateUIView(_ view: EngineSceneView, context: Context) { view.collections = collections }
}

/// Un joystick tactile : on marche dans la direction où l'on pousse.
private struct Joystick: View {
    let visit: EngineVisit
    @State private var push = CGSize.zero
    private let reach = 40.0

    var body: some View {
        Circle()
            .fill(.ultraThinMaterial)
            .frame(width: 120, height: 120)
            .overlay { Circle().fill(.white.opacity(0.85)).frame(width: 48, height: 48).offset(push) }
            .contentShape(.circle)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let (x, y) = (drag.translation.width, drag.translation.height)
                        let length = max(hypot(x, y), 1)
                        let k = min(length, reach) / length
                        push = CGSize(width: x * k, height: y * k)
                        visit.walk = CGSize(width: push.width / reach, height: -push.height / reach)
                    }
                    .onEnded { _ in
                        push = .zero
                        visit.walk = .zero
                    }
            )
            .accessibilityLabel(L("Marcher", "Walk", "Caminar"))
    }
}

/// Un bouton posé sur la scène : blanc sur sombre, lisible devant un mur clair comme devant un parquet.
private struct OverScene: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(minWidth: 44, minHeight: 44)
            .background(.black.opacity(configuration.isPressed ? 0.8 : 0.62), in: .capsule)
            .contentShape(.capsule)
    }
}

/// Le plan de l'exposition pendant la visite : où l'on est, et toutes les œuvres, salle par salle. En
/// toucher une mène devant elle.
private struct EnginePlan: View {
    let exhibition: Exhibition
    let visit: EngineVisit

    @Environment(\.dismiss) private var dismiss
    @State private var selected: Int?

    /// Les salles où sont des œuvres ; une seule si on l'a touchée sur le plan.
    private var rooms: [(index: Int, room: Room, works: [Work])] {
        exhibition.rooms.enumerated().compactMap { i, room in
            guard selected == nil || selected == i else { return nil }
            let works = exhibition.works.filter { $0.room == i }
            return works.isEmpty ? nil : (index: i, room: room, works: works)
        }
    }

    private func go(_ slug: String) {
        visit.target = slug
        dismiss()
    }

    private func row(_ slug: String, _ title: String, _ byline: String, _ image: some View) -> some View {
        Button { go(slug) } label: {
            HStack(spacing: 12) {
                image.frame(width: 52, height: 52).clipShape(.rect(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.bold()).lineLimit(2)
                    Text(byline).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if visit.focus == slug {
                    Image(systemName: "eye.fill")
                        .foregroundStyle(exhibition.accentColor)
                        .accessibilityLabel(L("L'œuvre regardée", "The work in view", "La obra que se mira"))
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    var body: some View {
        NavigationStack {
            List {
                if exhibition.hasPlan {
                    Section {
                        SwiftUI.TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                            FloorPlanView(exhibition: exhibition, selected: $selected, visitor: visit.place)
                        }
                        .frame(maxWidth: .infinity, maxHeight: 360)
                        .environment(\.colorScheme, .light)
                        .listRowBackground(Color(red: 0.97, green: 0.96, blue: 0.93))
                    }
                }
                ForEach(rooms, id: \.index) { item in
                    Section(item.room.name) {
                        ForEach(item.works) { work in
                            row(work.slug, work.title, work.byline, RemoteImage(path: work.image, maxPixels: 160))
                        }
                    }
                }
                if selected == nil, !visit.wing.isEmpty {
                    Section(rooms.isEmpty ? exhibition.name : L("L'aile des collections du monde", "The world collections wing", "El ala de las colecciones del mundo")) {
                        ForEach(visit.wing) { work in
                            row(work.id, work.title, work.byline, CollectionThumb(work: work, contentMode: .fill))
                        }
                    }
                }
            }
            .navigationTitle(L("Plan et œuvres", "Plan and works", "Plano y obras"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Fermer", "Close", "Cerrar"), systemImage: "xmark") { dismiss() }
                }
            }
        }
    }
}

/// Une exposition en 3D : visite guidée ou libre, plan, et la fiche de l'œuvre regardée ; ouverte devant
/// une œuvre si `work`. Avec `favorites`, c'est « Mon musée » (PersonalMuseum).
struct EngineView: View {
    let exhibition: Exhibition
    private let favorites: [CollectionWork]?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(CatalogueStore.self) private var store
    @Environment(Narrator.self) private var narrator
    @State private var visit: EngineVisit
    @State private var siteGallery = false
    @State private var plan = UserDefaults.standard.bool(forKey: "plan")

    init(exhibition: Exhibition, work: String?, favorites: [CollectionWork]? = nil) {
        self.exhibition = exhibition
        self.favorites = favorites
        _visit = State(initialValue: EngineVisit(work: work))
    }

    /// Lit le cartel et la note de l'œuvre regardée ; la visite guidée reprend quand la voix a fini.
    private func comment() {
        guard visit.commented, let focus = visit.focus else { return }
        let text = work?.spokenLabel()
            ?? guest.map { g in
                WorkKey(g.id).flatMap { store.catalogue?.work($0)?.1.spokenLabel() }
                    ?? [g.title, displayArtist(g.artist), g.date ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
            }
        guard let text else { return }
        narrator.stop()
        narrator.toggle("visite/\(focus)", text: text)
        visit.held = true
    }

    private func hush() {
        visit.held = false
        if narrator.current?.hasPrefix("visite/") == true { narrator.stop() }
    }

    private var siteGalleryButton: some View {
        Button(L("Ancienne galerie, avec l'éditeur", "Former gallery, with the editor", "Galería anterior, con el editor"),
               systemImage: "square.and.pencil") { siteGallery = true }
    }

    /// L'œuvre de l'aile que l'on regarde.
    private var guest: CollectionWork? { visit.focus.flatMap { id in visit.wing.first { $0.id == id } } }

    private var work: Work? { visit.focus.flatMap { slug in exhibition.works.first { $0.slug == slug } } }

    var body: some View {
        GeometryReader { screen in
            ZStack(alignment: .bottom) {
                Color.black
                if let failure = visit.failure {
                    ContentUnavailableView {
                        Label(L("La galerie n'a pas pu s'ouvrir", "The gallery could not open", "La galería no ha podido abrirse"), systemImage: "view.3d")
                    } description: {
                        Text(failure)
                    } actions: {
                        if favorites == nil { siteGalleryButton.buttonStyle(.glassProminent) }
                    }
                    .foregroundStyle(.white)
                } else {
                    EngineScene(exhibition: exhibition, visit: visit, collections: store.collections, favorites: favorites)
                    if favorites != nil, visit.wing.isEmpty {
                        ProgressView(L("Vos œuvres arrivent…", "Your works are arriving…", "Sus obras están llegando…"))
                            .padding()
                            .background(.regularMaterial, in: .rect(cornerRadius: 14))
                            .frame(maxHeight: .infinity)
                    }
                    controls
                        .padding(.bottom, screen.safeAreaInsets.bottom + 8)
                        .onGeometryChange(for: Double.self) { $0.size.height } action: { height in
                            visit.covered = Float(height / max(screen.size.height + screen.safeAreaInsets.bottom, 1))
                        }
                }
            }
            .ignoresSafeArea(edges: .bottom)
        }
        .onAppear {
            if reduceMotion { visit.paused = true }
            visit.largeImage = { [store = store] work in
                if let address = work.imageURL { return address }
                return await store.details(work).imageURL
            }
        }
        .onChange(of: visit.focus) { comment() }
        .onChange(of: visit.commented) { visit.commented ? comment() : hush() }
        .onChange(of: narrator.current) { if narrator.current == nil { visit.held = false } }
        .onDisappear { hush() }
        .navigationTitle(exhibition.name)
        .navigationBarTitleDisplayMode(.inline)
        // La galerie du site, devant la même œuvre si elle est de l'exposition.
        .navigationDestination(isPresented: $siteGallery) { GalleryView(exhibition: exhibition, work: work?.slug) }
        .sheet(isPresented: $plan) { EnginePlan(exhibition: exhibition, visit: visit) }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(L("Plan et œuvres", "Plan and works", "Plano y obras"), systemImage: "map") { plan = true }
                    .disabled(visit.failure != nil)
            }
            if favorites == nil { ToolbarItem(placement: .secondaryAction) { siteGalleryButton } }
            if let first = visit.wing.first, guest == nil, favorites == nil {
                ToolbarItem(placement: .primaryAction) {
                    Button(L("L'aile des collections du monde", "The world collections wing", "El ala de las colecciones del mundo"),
                           systemImage: "globe") { visit.target = first.id }
                }
            }
        }
        .toolbarVisibility(.hidden, for: .tabBar)
        .persistentSystemOverlays(.hidden)
    }

    private func plate(_ route: Route, _ title: String, _ byline: String) -> some View {
        NavigationLink(value: route) {
            VStack(spacing: 2) {
                Text(title).font(.headline).lineLimit(1)
                Text(byline).font(.subheadline).opacity(0.8).lineLimit(1)
            }
            .padding(.horizontal, 6)
        }
        .buttonStyle(OverScene())
    }

    private var controls: some View {
        VStack(spacing: 10) {
            if visit.free {
                HStack {
                    Joystick(visit: visit)
                    Spacer()
                }
            }
            if let work {
                plate(.work(WorkKey(exhibition: exhibition.slug, work: work.slug)), work.title, work.byline)
            } else if let guest {
                // Une œuvre d'exposition garde son adresse (« van-gogh/tournesols ») dans « Mon musée ».
                let shown = favorites == nil ? nil : WorkKey(guest.id).flatMap { store.catalogue?.work($0) == nil ? nil : $0 }
                plate(shown.map(Route.work) ?? .collectionWork(guest.id), guest.title, guest.byline)
            }
            ViewThatFits(in: .horizontal) {
                buttons(named: true)
                buttons(named: false)
            }
        }
        .padding(.horizontal)
    }

    /// Les commandes ; `named` : avec le nom de la visite, si l'écran est assez large.
    private func buttons(named: Bool) -> some View {
        HStack(spacing: 10) {
            if !visit.free {
                Button(L("Œuvre précédente", "Previous work", "Obra anterior"), systemImage: "chevron.left") { visit.jump = -1 }
                Button(
                    visit.paused ? L("Reprendre", "Resume", "Reanudar") : L("Pause", "Pause", "Pausa"),
                    systemImage: visit.paused ? "play.fill" : "pause.fill"
                ) { visit.paused.toggle() }
                Button(L("Œuvre suivante", "Next work", "Obra siguiente"), systemImage: "chevron.right") { visit.jump = 1 }
            }
            Button(L("Visite commentée", "Narrated tour", "Visita comentada"),
                   systemImage: visit.commented ? "speaker.wave.2.fill" : "speaker.slash.fill") { visit.commented.toggle() }
                .accessibilityAddTraits(visit.commented ? .isSelected : [])
            let mode = Button(
                visit.free ? L("Visite guidée", "Guided tour", "Visita guiada") : L("Visite libre", "Free visit", "Visita libre"),
                systemImage: visit.free ? "figure.stand" : "figure.walk"
            ) { visit.free.toggle() }
            if named { mode.labelStyle(.titleAndIcon) } else { mode }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(OverScene())
    }
}
#endif
