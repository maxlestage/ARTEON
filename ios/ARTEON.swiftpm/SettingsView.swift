import SwiftUI

/// Les réglages et l'à-propos : d'où viennent les œuvres, l'audioguide, les choix du
/// visiteur, les crédits.
struct SettingsView: View {
    let catalogue: Catalogue

    @Environment(CatalogueStore.self) private var store
    @Environment(Narrator.self) private var narrator
    @State private var confirmFavorites = false
    @AppStorage("apparence") private var appearance = "auto"
    @AppStorage(AppLanguage.preferenceKey) private var language = "auto"
    @State private var cacheSize: Int64 = 0
    @State private var collectionsSize: Int64 = 0

    var body: some View {
        @Bindable var narrator = narrator
        Form {
            Section {
                LabeledContent(L("Expositions", "Exhibitions", "Exposiciones"), value: "\(catalogue.exhibitions.count)")
                LabeledContent(L("Œuvres des expositions", "Works in the exhibitions", "Obras de las exposiciones"), value: "\(catalogue.workCount)")
                if let collections = store.collections {
                    LabeledContent(L("Œuvres des collections du monde", "Works in the world collections", "Obras de las colecciones del mundo"), value: collections.count.formatted())
                }
                LabeledContent(L("Artistes", "Artists", "Artistas"), value: "\(store.index?.artists.count ?? 0)")
                LabeledContent(L("Salles en 3D", "3D rooms", "Salas en 3D"), value: "\(catalogue.roomCount)")
            } header: {
                Text(L("Le musée", "The museum", "El museo"))
            }

            Section {
                Picker(L("Apparence", "Appearance", "Apariencia"), selection: $appearance) {
                    Text(L("Automatique", "Automatic", "Automático")).tag("auto")
                    Text(L("Clair", "Light", "Claro")).tag("light")
                    Text(L("Sombre", "Dark", "Oscuro")).tag("dark")
                }
                .pickerStyle(.segmented)
            } header: {
                Text(L("Apparence", "Appearance", "Apariencia"))
            } footer: {
                Text(L("« Automatique » suit le réglage de l'appareil.", "“Automatic” follows the device setting.", "«Automático» sigue el ajuste del dispositivo."))
            }

            Section {
                Picker(L("Langue", "Language", "Idioma"), selection: $language) {
                    Text(L("Celle de l'appareil", "Device language", "La del dispositivo")).tag("auto")
                    // Chaque langue sous son propre nom.
                    ForEach(AppLanguage.allCases, id: \.self) { language in
                        Text(language.name).tag(language.rawValue)
                    }
                }
            } header: {
                Text(L("Langue", "Language", "Idioma"))
            } footer: {
                Text(L("Le musée se recharge aussitôt dans la langue choisie ; vos favoris et votre historique restent.",
                       "The museum reloads straight away in the chosen language; your favourites and history are kept.",
                       "El museo se recarga enseguida en el idioma elegido; tus favoritos y tu historial se conservan."))
            }

            Section {
                LiveBar()
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                LabeledContent(L("Œuvres récupérées", "Works collected", "Obras recuperadas"), value: store.harvested.formatted())
                if !store.harvest.stopped.isEmpty, !store.loadingCollections {
                    Text(L("Certains musées n'ont pas répondu : la suite reprendra au même endroit.",
                           "Some museums did not respond: the rest will resume from the same place.",
                           "Algunos museos no han respondido: el resto continuará en el mismo punto."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button(L("Continuer", "Continue", "Continuar"), systemImage: "arrow.clockwise") {
                        Task { await store.loadCollections() }
                    }
                }
                LabeledContent(L("Place des collections", "Space used by the collections", "Espacio de las colecciones"), value: collectionsSize.formatted(.byteCount(style: .file)))
                Button(L("Tout récupérer de nouveau", "Collect everything again", "Recuperar todo de nuevo"), role: .destructive) {
                    Task { await store.restartCollections() }
                }
                LabeledContent(L("Images et fiches gardées", "Saved images and details", "Imágenes y fichas guardadas"), value: cacheSize.formatted(.byteCount(style: .file)))
                Button(L("Effacer les images et les fiches", "Clear images and details", "Borrar las imágenes y las fichas"), role: .destructive) {
                    Task {
                        cacheSize = await Task.detached { WorkCache.shared.erase(); return WorkCache.shared.size() }.value
                    }
                }
            } header: {
                Text(L("Les œuvres du monde", "The works of the world", "Las obras del mundo"))
            } footer: {
                Text(L("ARTEON n'a besoin d'aucun serveur : l'application est le sien. Les expositions et leurs galeries 3D sont dans l'application ; les œuvres du monde et leurs images arrivent par Internet, directement des musées. Tout ce qui est reçu reste sur l'appareil et sert sans connexion ; seul ce qui a changé est redemandé. Application ouverte, les musées sont revus toutes les cinq minutes. La récupération s'arrête en mode Données réduites.",
                       "ARTEON needs no server: the app is its own. The exhibitions and their 3D galleries are in the app; the works of the world and their images arrive over the Internet, directly from the museums. Everything received stays on the device and works offline; only what has changed is requested again. While the app is open, the museums are checked every five minutes. Collecting pauses in Low Data Mode.",
                       "ARTEON no necesita ningún servidor: la aplicación es el suyo. Las exposiciones y sus galerías 3D están en la aplicación; las obras del mundo y sus imágenes llegan por Internet, directamente de los museos. Todo lo recibido queda en el dispositivo y sirve sin conexión; solo se vuelve a pedir lo que ha cambiado. Con la aplicación abierta, los museos se comprueban cada cinco minutos. La recuperación se detiene en el modo de datos reducidos."))
            }

            Section {
                VStack(alignment: .leading) {
                    Text(L("Vitesse de la voix", "Voice speed", "Velocidad de la voz"))
                    Slider(value: $narrator.rate, in: 0.3...0.62) {
                        Text(L("Vitesse de la voix", "Voice speed", "Velocidad de la voz"))
                    } minimumValueLabel: {
                        Image(systemName: "tortoise")
                    } maximumValueLabel: {
                        Image(systemName: "hare")
                    }
                }
                ListenButton(id: "essai", text: {
                    L("Bienvenue au musée ARTEON. Voici la voix de l'audioguide.",
                      "Welcome to the ARTEON museum. This is the voice of the audio guide.",
                      "Bienvenido al museo ARTEON. Esta es la voz de la audioguía.")
                }, label: L("Essayer la voix", "Try the voice", "Probar la voz"))
            } header: {
                Text(L("Audioguide", "Audio guide", "Audioguía"))
            } footer: {
                Text(L("Pour une voix plus naturelle : Réglages de l'iPad → Accessibilité → Contenu énoncé → Voix → Français, et télécharger une voix « améliorée ».",
                       "For a more natural voice: iPad Settings → Accessibility → Spoken Content → Voices → English, and download an “Enhanced” voice.",
                       "Para una voz más natural: Ajustes del iPad → Accesibilidad → Contenido leído → Voces → Español, y descargue una voz «mejorada»."))
            }

            Section(L("Mes données", "My data", "Mis datos")) {
                LabeledContent(L("Favoris", "Favourites", "Favoritos"), value: "\(store.favorites.count)")
                LabeledContent(L("Œuvres vues", "Works viewed", "Obras vistas"), value: "\(store.history.count)")
                LabeledContent(L("Record au jeu", "Game record", "Récord del juego"), value: "\(store.quizBest)")
                Button(L("Effacer l'historique", "Clear history", "Borrar el historial"), role: .destructive) { store.clearHistory() }
                    .disabled(store.history.isEmpty)
                Button(L("Effacer les favoris", "Clear favourites", "Borrar los favoritos"), role: .destructive) { confirmFavorites = true }
                    .disabled(store.favorites.isEmpty)
            }

            Section {
                Text(L("Les œuvres exposées sont dans le domaine public : leurs artistes sont morts en 1955 ou avant, et elles datent d'avant 1931. Les œuvres encore protégées ne sont jamais reproduites, seulement racontées. Reproductions : les collections ouvertes des musées (CC0) et Wikimedia Commons, avec l'auteur et la licence de chaque photographie sous licence libre ; une mosaïque faite d'une photographie CC BY-SA est partagée aux mêmes conditions. Sculptures en 3D : Smithsonian Open Access (CC0).",
                       "The works on display are in the public domain: their artists died in 1955 or earlier, and they date from before 1931. Works still under copyright are never reproduced, only described. Reproductions: the museums' open collections (CC0) and Wikimedia Commons, with the author and licence of each freely licensed photograph; a mosaic made from a CC BY-SA photograph is shared under the same terms. 3D sculptures: Smithsonian Open Access (CC0).",
                       "Las obras expuestas son de dominio público: sus artistas murieron en 1955 o antes, y son anteriores a 1931. Las obras aún protegidas nunca se reproducen, solo se cuentan. Reproducciones: las colecciones abiertas de los museos (CC0) y Wikimedia Commons, con el autor y la licencia de cada fotografía con licencia libre; un mosaico hecho a partir de una fotografía CC BY-SA se comparte en las mismas condiciones. Esculturas en 3D: Smithsonian Open Access (CC0)."))
                    .font(.callout)
                Text(L("ARTEON est un projet indépendant : les musées réels qui inspirent ses bâtiments n'y sont pas associés et ne l'ont pas approuvé. L'application n'a ni publicité, ni traceur, ni compte, et vos choix restent sur l'appareil.",
                       "ARTEON is an independent project: the real museums that inspire its buildings are not associated with it and have not endorsed it. The app has no ads, no trackers and no account, and your choices stay on the device.",
                       "ARTEON es un proyecto independiente: los museos reales que inspiran sus edificios no están asociados a él ni lo han aprobado. La aplicación no tiene publicidad, ni rastreadores, ni cuenta, y sus elecciones quedan en el dispositivo."))
                    .font(.callout)
                Text(L("© 2026 ARTEON · tous droits réservés", "© 2026 ARTEON · all rights reserved", "© 2026 ARTEON · todos los derechos reservados"))
                    .font(.callout)
                Link(destination: URL(string: "https://www.instagram.com/arteon.virtuel/")!) {
                    Label(L("ARTEON sur Instagram · @arteon.virtuel", "ARTEON on Instagram · @arteon.virtuel", "ARTEON en Instagram · @arteon.virtuel"), systemImage: "camera")
                }
                Link(destination: URL(string: "https://commons.wikimedia.org/")!) {
                    Label("Wikimedia Commons", systemImage: "photo.on.rectangle")
                }
                Link(destination: URL(string: "https://3d.si.edu/")!) {
                    Label("Smithsonian 3D", systemImage: "cube")
                }
                Link(destination: URL(string: "https://www.geonames.org/")!) {
                    // Les coordonnées des villes de l'atlas (CC BY 4.0).
                    Label("GeoNames", systemImage: "globe.europe.africa")
                }
                LabeledContent(L("Version", "Version", "Versión"), value: Self.version)
            } header: {
                Text(L("À propos", "About", "Acerca de"))
            }
        }
        .navigationTitle(L("Réglages", "Settings", "Ajustes"))
        .task(id: store.loadingCollections) {
            cacheSize = await Task.detached { WorkCache.shared.size() }.value
            collectionsSize = await Task.detached { HarvestFiles.standard.size() }.value
        }
        .confirmationDialog(L("Effacer tous les favoris ?", "Clear all favourites?", "¿Borrar todos los favoritos?"), isPresented: $confirmFavorites, titleVisibility: .visible) {
            Button(L("Effacer les \(store.favorites.count) favoris", "Clear \(store.favorites.count) favourites", "Borrar \(store.favorites.count) favoritos"), role: .destructive) { store.clearFavorites() }
        }
    }

    private static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }
}
