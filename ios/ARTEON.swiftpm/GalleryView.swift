import SwiftUI
import WebKit

/// La galerie 3D du site (WebGL 2, écrite en Rust), en plein écran. EngineView l'a remplacée ; elle reste
/// dans son menu pour l'éditeur du musée, si le moteur ne démarre pas, et dans Swift Playgrounds : visite
/// guidée ou libre, plan, notices ; ouverte devant une œuvre si `work`. La page, son
/// WebAssembly et ses données sont embarqués et servis par l'application elle-même, à
/// l'adresse `arteon://musee/…` (LocalServer.swift) : elle s'ouvre sans Internet.
struct GalleryView: View {
    let exhibition: Exhibition
    let work: String?

    @Environment(CatalogueStore.self) private var store
    @State private var opened: Opened?
    @State private var reload = 0
    @State private var failed: String?

    /// L'écran dont la galerie demande la page, montré par-dessus elle.
    private struct Opened: Identifiable {
        let id = UUID()
        let route: Route
    }

    private func open(_ page: GalleryPath) {
        switch page {
        case .work(let exhibition, let work): opened = Opened(route: .work(WorkKey(exhibition: exhibition, work: work)))
        case .collectionWork(let id): opened = Opened(route: .collectionWork(id))
        case .wing, .thumbnail: break
        }
    }

    private var url: URL {
        let page = Site.page(exhibition.gallery + "/")
        var components = URLComponents(url: page, resolvingAgainstBaseURL: true)
        components?.fragment = work
        return components?.url ?? page
    }

    var body: some View {
        ZStack {
            Color(red: 0.04, green: 0.04, blue: 0.06).ignoresSafeArea()
            GalleryWebView(url: url, reload: reload, exhibition: exhibition, collections: store.collections, onOpen: open) { failed = $0 }
                .ignoresSafeArea(edges: .bottom)
            if let failed {
                ContentUnavailableView {
                    Label(L("La galerie n'a pas pu s'ouvrir", "The gallery could not open", "La galería no ha podido abrirse"), systemImage: "view.3d")
                } description: {
                    Text(failed)
                } actions: {
                    Button(L("Réessayer", "Try again", "Reintentar"), systemImage: "arrow.clockwise") {
                        self.failed = nil
                        reload += 1
                    }
                    .buttonStyle(.glassProminent)
                }
                .foregroundStyle(.white)
            }
        }
        .navigationTitle(L("Galerie 3D", "3D gallery", "Galería 3D") + " · \(exhibition.name)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(L("Recharger", "Reload", "Recargar"), systemImage: "arrow.clockwise") {
                    failed = nil
                    reload += 1
                }
            }
        }
        .sheet(item: $opened) { opened in
            if let catalogue = store.catalogue {
                NavigationStack {
                    RouteView(route: opened.route, catalogue: catalogue)
                        .navigationDestination(for: Route.self) { RouteView(route: $0, catalogue: catalogue) }
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button(L("Fermer", "Close", "Cerrar"), systemImage: "xmark") { self.opened = nil }
                            }
                        }
                }
            }
        }
        .toolbarVisibility(.hidden, for: .tabBar)
        .persistentSystemOverlays(.hidden)
    }
}

/// La page de la galerie dans un WKWebView, réduite à la scène 3D.
struct GalleryWebView: UIViewRepresentable {
    let url: URL
    let reload: Int
    let exhibition: Exhibition
    /// Les œuvres du monde, pour l'aile de l'exposition ; `nil` tant qu'elles n'ont pas été lues.
    let collections: CollectionIndex?
    let onOpen: (GalleryPath) -> Void
    let onError: (String) -> Void

    /// Ne garde de la page que la galerie, sur toute la vue.
    static let fullScreen = """
    (() => {
      if (document.getElementById('arteon-app')) return;
      const style = document.createElement('style');
      style.id = 'arteon-app';
      style.textContent = `
        html, body { overflow: hidden !important; background: #0b0b10 !important; }
        .viewer { position: fixed !important; inset: 0 !important; z-index: 2147483000;
          border: 0 !important; border-radius: 0 !important; }
        .viewer .scene-gallery { height: 100vh !important; height: 100dvh !important; }
        .viewer-full { display: none !important; }
      `;
      document.head.appendChild(style);
      window.dispatchEvent(new Event('resize'));
    })();
    """

    /// Pas de service worker dans l'application : rien n'est gardé hors ligne.
    static let noServiceWorker = """
    (() => {
      try {
        const sw = navigator.serviceWorker;
        if (sw) { sw.register = () => new Promise(() => {}); }
        else {
          Object.defineProperty(navigator, 'serviceWorker', {
            value: { register: () => new Promise(() => {}), ready: new Promise(() => {}),
                     addEventListener() {}, controller: null },
            configurable: true });
        }
      } catch (e) {}
    })();
    """

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var loaded = 0
        var onError: (String) -> Void = { _ in }
        var onOpen: (GalleryPath) -> Void = { _ in }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor action: WKNavigationAction
        ) async -> WKNavigationActionPolicy {
            // Les liens vers d'autres sites (sources, crédits) s'ouvrent dans Safari.
            if let url = action.request.url, let scheme = url.scheme,
               scheme == "http" || scheme == "https",
               action.navigationType == .linkActivated {
                Task { await UIApplication.shared.open(url) }
                return .cancel
            }
            // Une page du site qui n'est pas embarquée (les fiches des œuvres) : l'application a les siennes.
            if let url = action.request.url, url.scheme == LocalServer.scheme, LocalServer.shared.file(url.path) == nil {
                if let page = GalleryPath(url) { onOpen(page) }
                return .cancel
            }
            return .allow
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
            report(error)
        }

        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: any Error
        ) {
            report(error)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            // La scène 3D a demandé trop de mémoire : on la recharge.
            webView.reload()
        }

        private func report(_ error: any Error) {
            let code = (error as NSError).code
            guard code != NSURLErrorCancelled else { return }
            onError(error.localizedDescription)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.setURLSchemeHandler(MuseumSchemeHandler(exhibition: exhibition, collections: collections), forURLScheme: LocalServer.scheme)
        // La galerie ouvre la page d'une œuvre par `window.open`, depuis sa boucle d'affichage.
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        // Rien n'est gardé : ni cache, ni stockage du site sur l'appareil.
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.addUserScript(
            WKUserScript(source: Self.noServiceWorker, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        )
        configuration.userContentController.addUserScript(
            WKUserScript(source: Self.fullScreen, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        )
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        context.coordinator.onError = onError
        context.coordinator.onOpen = onOpen
        view.isOpaque = false
        view.backgroundColor = .black
        view.scrollView.backgroundColor = .black
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.scrollView.isScrollEnabled = false
        view.isInspectable = true
        view.load(URLRequest(url: url))
        context.coordinator.loaded = reload
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.onError = onError
        context.coordinator.onOpen = onOpen
        guard context.coordinator.loaded != reload else { return }
        context.coordinator.loaded = reload
        view.load(URLRequest(url: url))
    }
}

/// Répond aux demandes `arteon://musee/…` de la galerie avec les fichiers du musée embarqué, et
/// compose son aile avec les œuvres des artistes de l'exposition reçues des musées du monde.
@MainActor
final class MuseumSchemeHandler: NSObject, WKURLSchemeHandler {
    /// Les demandes en cours : WebKit interdit de répondre à une demande arrêtée.
    private var running: [ObjectIdentifier: Task<Void, Never>] = [:]
    private let exhibition: Exhibition
    private let collections: CollectionIndex?

    init(exhibition: Exhibition, collections: CollectionIndex?) {
        self.exhibition = exhibition
        self.collections = collections
    }

    /// Hors du fil d'affichage : les données d'une exposition font plusieurs mégaoctets.
    private nonisolated static func answer(_ url: URL, _ exhibition: Exhibition, _ collections: CollectionIndex?) async -> LocalServer.Answer? {
        switch GalleryPath(url) {
        case .wing(let slug) where slug == exhibition.slug:
            let rule = LocalServer.shared.answer("monde/liens_expositions.json").flatMap { WingRule.of(slug, in: $0.data) }
            guard let data = collections?.wingData(of: exhibition, rule: rule) else { return nil }
            return LocalServer.Answer(data: data, type: "application/json; charset=utf-8")
        case .thumbnail(let id):
            guard let address = collections?.work(id)?.thumbURL, let data = await ImageStore.shared.data(for: address) else { return nil }
            return LocalServer.Answer(data: data, type: "image/jpeg")
        default:
            return LocalServer.shared.answer(url.path)
        }
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        let id = ObjectIdentifier(urlSchemeTask)
        guard let url = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(URLError(.badURL))
            return
        }
        running[id] = Task {
            let (exhibition, collections) = (exhibition, collections)
            let answer = await Task.detached(priority: .userInitiated) { await Self.answer(url, exhibition, collections) }.value
            guard !Task.isCancelled, running.removeValue(forKey: id) != nil else { return }
            let data = answer?.data ?? Data()
            let headers = ["Content-Type": answer?.type ?? "text/plain", "Content-Length": String(data.count),
                           "Access-Control-Allow-Origin": "*"]
            guard let response = HTTPURLResponse(url: url, statusCode: answer == nil ? 404 : 200, httpVersion: "HTTP/1.1", headerFields: headers)
            else { return }
            urlSchemeTask.didReceive(response)
            urlSchemeTask.didReceive(data)
            urlSchemeTask.didFinish()
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {
        running.removeValue(forKey: ObjectIdentifier(urlSchemeTask))?.cancel()
    }
}
