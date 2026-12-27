// ARTEON sur iPad et iPhone : le musée virtuel en SwiftUI. L'application est son propre
// serveur : le musée est embarqué, les œuvres du monde viennent directement des musées. Les expositions, les œuvres et leurs
// notices, les artistes, la chronologie, les thèmes, le jeu, l'audioguide, le
// diaporama, la recherche, les favoris, les images en grand et les galeries 3D.

import SwiftUI

@main
struct ARTEONApp: App {
    @State private var store = CatalogueStore()
    @State private var narrator = Narrator()
    @Environment(\.scenePhase) private var scenePhase
    /// L'apparence choisie dans les réglages : « auto » suit l'appareil, « light » et « dark »
    /// la forcent (comme le menu Apparence du site).
    @AppStorage("apparence") private var appearance = "auto"
    /// La langue choisie dans les réglages : « auto » suit l'appareil, sinon « fr », « en », « es ».
    @AppStorage(AppLanguage.preferenceKey) private var language = "auto"

    init() {
        // Rien d'une visite précédente : la mémoire de la visite repart de zéro.
        SessionStore.purgeNow()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                // Une autre langue : un nouveau musée (voir plus bas), et tout l'affichage se
                // refait avec lui, une fois la langue changée.
                .id(ObjectIdentifier(store))
                .environment(store)
                .environment(narrator)
                .tint(.arteonBlue)
                .preferredColorScheme(appearance == "light" ? .light : appearance == "dark" ? .dark : nil)
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.willTerminateNotification)) { _ in
                    SessionStore.purgeNow()
                }
        }
        .onChange(of: language) { _, choice in
            // Le catalogue, ses index et les collections se rechargent dans la nouvelle langue ;
            // les favoris et l'historique restent (ils sont gardés dans les préférences).
            narrator.stop()
            AppLanguage.choose(preference: choice)
            let previous = store
            Task {
                // Une seule moisson à la fois écrit sur l'appareil.
                await previous.stopCollections()
                store = CatalogueStore()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            // On quitte ARTEON : la mémoire de la visite (SQLite) est effacée.
            if phase == .background {
                Task { await SessionStore.shared.purge() }
            }
            // On y revient : la moisson interrompue par iOS reprend où elle en était.
            if phase == .active, store.catalogue != nil {
                Task { await store.loadCollections() }
            }
        }
    }
}

/// L'écran d'ouverture, puis le musée.
struct RootView: View {
    @Environment(CatalogueStore.self) private var store

    var body: some View {
        Group {
            switch store.phase {
            case .loading:
                SplashView(message: L("Ouverture du musée…", "Opening the museum…", "Abriendo el museo…"), retry: nil)
            case .failed(let message):
                SplashView(
                    message: L("Le musée n'a pas pu ouvrir.", "The museum could not open.", "El museo no ha podido abrirse.") + "\n\(message)",
                    retry: { Task { await store.load() } }
                )
            case .ready(let catalogue):
                MainView(catalogue: catalogue)
            }
        }
        .task { await store.load() }
    }
}

struct SplashView: View {
    let message: String
    let retry: (() -> Void)?

    var body: some View {
        ZStack {
            Color.arteonNight.ignoresSafeArea()
            VStack(spacing: 22) {
                ArteonLogo(size: 88)
                Text("ARTEON")
                    .font(.system(size: 40, weight: .heavy))
                    .tracking(10)
                    .foregroundStyle(.white)
                Text(message)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(maxWidth: 460)
                if let retry {
                    Button(L("Réessayer", "Try again", "Reintentar"), systemImage: "arrow.clockwise", action: retry)
                        .buttonStyle(.glassProminent)
                } else {
                    ProgressView().tint(.arteonSun)
                }
            }
            .padding(32)
        }
    }
}

/// Le logo du site : un soleil et une étoile sur un ciel bleu nuit.
struct ArteonLogo: View {
    var size: CGFloat = 44

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.25)
            .fill(
                RadialGradient(
                    colors: [Color(red: 0.24, green: 0.39, blue: 0.79), .arteonBlue, .arteonNight],
                    center: UnitPoint(x: 0.7, y: 0.3),
                    startRadius: 0,
                    endRadius: size
                )
            )
            .overlay(alignment: .topLeading) {
                Circle().fill(Color.arteonSun)
                    .frame(width: size * 0.46, height: size * 0.46)
                    .shadow(color: .arteonSun.opacity(0.6), radius: size * 0.12)
                    .offset(x: size * 0.18, y: size * 0.18)
            }
            .overlay(alignment: .bottomTrailing) {
                Circle().fill(Color(red: 1, green: 0.96, blue: 0.79))
                    .frame(width: size * 0.18, height: size * 0.18)
                    .offset(x: -size * 0.14, y: -size * 0.16)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
