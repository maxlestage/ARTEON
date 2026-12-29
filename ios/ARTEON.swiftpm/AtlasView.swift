import MapKit
import SwiftUI

/// L'atlas : les musées dont viennent les œuvres, sur une carte du monde, ville par ville. Toucher une
/// ville montre ses musées ; de là, leurs œuvres.
struct AtlasView: View {
    @Environment(CatalogueStore.self) private var store
    @State private var camera = MapCameraPosition.region(Self.europe)
    /// La ville choisie ; `-ville "Paris, France"` au lancement l'ouvre (pour les captures d'écran de la CI).
    @State private var selected = UserDefaults.standard.string(forKey: "ville")

    /// L'Europe d'abord : la plupart des musées y sont, trop près les uns des autres sur une carte du monde.
    private static let europe = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 49, longitude: 8),
        span: MKCoordinateSpan(latitudeDelta: 30, longitudeDelta: 30)
    )

    private static func point(_ city: AtlasCity) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: city.latitude, longitude: city.longitude)
    }

    var body: some View {
        let cities = AtlasCity.cities(store.collections?.collections.museums ?? [], known: AtlasCity.embedded)
        Map(position: $camera) {
            ForEach(cities) { city in
                Annotation(localizedCollectionText(city.id), coordinate: Self.point(city), anchor: .center) {
                    dot(city)
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
        .mapControls { MapCompass() }
        .safeAreaInset(edge: .bottom) { panel(cities) }
        .overlay {
            if cities.isEmpty {
                ProgressView(L("Les premières œuvres arrivent des musées…", "The first works are arriving from the museums…", "Las primeras obras llegan de los museos…"))
                    .padding()
                    .background(.regularMaterial, in: .rect(cornerRadius: 14))
            }
        }
        .task { if store.collections == nil { await store.loadCollections() } }
        .navigationTitle(L("L'atlas", "The atlas", "El atlas"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Toutes les villes, par leur nom : la carte ne se lit pas à l'oreille.
            Menu(L("Les villes", "Cities", "Las ciudades"), systemImage: "list.bullet") {
                ForEach(cities.sorted { localizedCollectionText($0.id) < localizedCollectionText($1.id) }) { city in
                    Button("\(localizedCollectionText(city.id)) (\(city.count.formatted()))") { choose(city) }
                }
            }
        }
    }

    private func choose(_ city: AtlasCity) {
        withAnimation(.snappy) {
            selected = city.id
            camera = .region(MKCoordinateRegion(center: Self.point(city), span: MKCoordinateSpan(latitudeDelta: 12, longitudeDelta: 12)))
        }
    }

    /// Un disque d'autant plus grand que la ville a d'œuvres.
    private func dot(_ city: AtlasCity) -> some View {
        let size = 10 + 5 * log10(Double(max(city.count, 1)))
        return Button {
            withAnimation(.snappy) { selected = selected == city.id ? nil : city.id }
        } label: {
            Circle()
                .fill((selected == city.id ? Color.orange : Color.arteonBlue).gradient)
                .overlay { Circle().stroke(.white, lineWidth: 2) }
                .overlay {
                    if city.museums.count > 1 {
                        Text("\(city.museums.count)").font(.caption.bold()).foregroundStyle(.white)
                    }
                }
                .frame(width: size, height: size)
                .padding(4)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(localizedCollectionText(city.id)), \(worksCount(city.count))")
    }

    @ViewBuilder
    private func panel(_ cities: [AtlasCity]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let city = cities.first(where: { $0.id == selected }) {
                HStack {
                    VStack(alignment: .leading) {
                        Text(localizedCollectionText(city.id)).font(.headline)
                        Text(worksCount(city.count)).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(L("Fermer", "Close", "Cerrar"), systemImage: "xmark.circle.fill") { withAnimation(.snappy) { selected = nil } }
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.secondary)
                }
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(city.museums) { museum in
                            NavigationLink(value: Route.collection(.museum(museum.key))) {
                                HStack {
                                    Circle().fill(Color(hex: museum.color) ?? .arteonBlue).frame(width: 10, height: 10)
                                    Text(museum.name).multilineTextAlignment(.leading)
                                    Spacer()
                                    Text(museum.count.formatted()).foregroundStyle(.secondary).monospacedDigit()
                                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                                }
                                .padding(.vertical, 10)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            Divider()
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: 220)
                .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(L("Touchez une ville : ses musées, et leurs œuvres.", "Tap a city: its museums, and their works.", "Toque una ciudad: sus museos y sus obras."))
                    .font(.subheadline)
                LiveBar()
            }
        }
        .padding(16)
        .frame(maxWidth: 620)
        .background(.regularMaterial, in: .rect(cornerRadius: 20))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }
}
