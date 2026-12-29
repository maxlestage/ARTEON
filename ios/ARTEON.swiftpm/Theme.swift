import SwiftUI
import ImageIO

extension Color {
    /// Le bleu d'ARTEON, la nuit et le soleil du logo.
    static let arteonBlue = Color(red: 0x1d / 255, green: 0x3f / 255, blue: 0x8f / 255)
    static let arteonNight = Color(red: 0x0f / 255, green: 0x1a / 255, blue: 0x3a / 255)
    static let arteonSun = Color(red: 0xf2 / 255, green: 0xb7 / 255, blue: 0x05 / 255)
    /// Le mur clair derrière une œuvre.
    static let galleryWall = Color(red: 0.93, green: 0.92, blue: 0.89)
    /// Le fond des cartes.
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
}

extension Exhibition {
    var accentColor: Color {
        let c = accentRGB
        return Color(red: c.red, green: c.green, blue: c.blue)
    }
}

/// Où mène un toucher.
enum Route: Hashable {
    case exhibition(String)
    case work(WorkKey)
    /// L'exposition en 3D, devant une œuvre si `work`.
    case gallery(String, work: String?)
    case artist(String)
    case timeline
    /// Les favoris du visiteur, accrochés dans un musée à lui.
    case personalMuseum
    /// La carte des musées du monde.
    case atlas
    case sections(SectionKind)
    /// Un thème, une technique, un siècle ou un musée : sa page suit les œuvres qui arrivent.
    case group(SectionKind, String)
    case styles
    case subject(key: String, name: String, family: String)
    case quiz
    case settings
    case building(String)
    case grandMuseum
    /// Une exposition éphémère, avec ses œuvres : elle reste entière si la semaine change.
    case weekly(WeeklyShow)
    case artists
    case worldCollections
    case collection(CollectionFilter)
    case collectionWork(String)
}

extension View {
    /// `-bas YES` au lancement : la page s'ouvre sur sa fin, `-part 0.2` : au cinquième (pour les captures d'écran de la CI).
    func openedAtBottomForScreenshots() -> some View {
        let part = UserDefaults.standard.double(forKey: "part")
        return defaultScrollAnchor(UserDefaults.standard.bool(forKey: "bas") ? .bottom : part > 0 ? UnitPoint(x: 0.5, y: part) : nil)
    }
}

/// Les images, demandées au site (ou au musée) et décodées à la taille où elles
/// s'affichent : les vignettes restent légères, l'image en grand garde tous ses pixels.
/// Décodées, elles restent en mémoire le temps de la visite ; leurs fichiers restent sur
/// l'appareil d'une visite à l'autre (WorkCache).
///
/// Ce n'est plus un acteur : un acteur décodait les images une par une, et dans une galerie
/// de centaines de vignettes chacune attendait toutes les précédentes. Les décodages se font
/// maintenant en parallèle, sur tous les cœurs (le cache, un NSCache, supporte les accès
/// simultanés), et une image dont la vue a quitté l'écran n'est plus décodée.
final class ImagePipeline: Sendable {
    static let shared = ImagePipeline()

    /// Le cache des images décodées (NSCache est sûr entre fils d'exécution).
    private final class Decoded: @unchecked Sendable {
        let images = NSCache<NSString, UIImage>()
    }

    private let decoded: Decoded = {
        let decoded = Decoded()
        // Selon la mémoire de l'appareil : 150 Mo sur un iPhone de 3 Go, 256 Mo au plus.
        let share = Int(ProcessInfo.processInfo.physicalMemory / 20)
        decoded.images.totalCostLimit = min(max(share, 64 * 1024 * 1024), 256 * 1024 * 1024)
        return decoded
    }()

    /// `maxPixels` : le plus grand côté voulu, en pixels (`nil` : l'image entière).
    func image(_ path: String, maxPixels: Int?) async -> UIImage? {
        let key = "\(maxPixels ?? 0)|\(path)" as NSString
        if let image = decoded.images.object(forKey: key) { return image }
        guard let data = await ImageStore.shared.data(for: path), !Task.isCancelled,
              let source = CGImageSourceCreateWithData(data as CFData, nil)
        else { return nil }
        var options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        if let maxPixels { options[kCGImageSourceThumbnailMaxPixelSize] = maxPixels }
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        let image = UIImage(cgImage: cg)
        decoded.images.setObject(image, forKey: key, cost: cg.bytesPerRow * cg.height)
        return image
    }

    /// La vignette d'une œuvre des collections du monde , chez le musée.
    func collectionThumbnail(_ work: CollectionWork) async -> UIImage? {
        guard let url = work.thumbURL else { return nil }
        return await image(url, maxPixels: 640)
    }
}

/// L'image d'une œuvre, du musée embarqué, ou d'un musée du monde.
struct RemoteImage: View {
    let path: String?
    var contentMode: ContentMode = .fill
    var tint: Color = Color.secondary.opacity(0.15)
    /// Le plus grand côté, en pixels ; `nil` pour l'image entière (zoom).
    var maxPixels: Int? = 700

    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Rectangle()
            .fill(tint)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                        .transition(.opacity)
                } else if failed {
                    Image(systemName: "photo")
                        .font(.title)
                        .foregroundStyle(.secondary)
                }
            }
            .clipped()
            .task(id: path) { await load() }
    }

    private func load() async {
        guard let path, !path.isEmpty else { return }
        if let loaded = await ImagePipeline.shared.image(path, maxPixels: maxPixels) {
            withAnimation(.easeOut(duration: 0.25)) { image = loaded }
        } else if !Task.isCancelled {
            // (une vue qui quitte l'écran avant son image n'a pas « échoué »)
            failed = true
        }
    }
}

/// Une carte : fond, coins arrondis, liseré.
struct CardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Color.card)
            .clipShape(.rect(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.quaternary))
            .contentShape(.rect(cornerRadius: 20))
            .hoverEffect(.lift)
    }
}

extension View {
    func card() -> some View { modifier(CardStyle()) }
}

/// Des étiquettes qui passent à la ligne quand la place manque (les thèmes d'une œuvre).
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        return CGSize(
            width: rows.map(\.width).max() ?? 0,
            height: rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var items: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows = [Row()]
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            if !rows[rows.count - 1].items.isEmpty, rows[rows.count - 1].width + spacing + size.width > width {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width += (row.items.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.items.append(index)
            rows[rows.count - 1] = row
        }
        return rows
    }
}
