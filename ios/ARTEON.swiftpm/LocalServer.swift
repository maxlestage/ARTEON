// Le serveur d'ARTEON, dans l'application : il répond aux adresses `arteon://musee/…` avec
// les fichiers du musée embarqué (Musee/, rempli par ios/preparer-musee.sh) : le catalogue
// dans chaque langue, les images, les galeries 3D (pages, WebAssembly, données), l'annuaire
// des artistes, les sujets et la description des musées à interroger. Aucun serveur à
// l'extérieur : sans Internet, tout cela marche.
//
// Ce qui n'est pas embarqué (les centaines de milliers d'œuvres des collections du monde, le
// catalogue complet de chaque artiste) vient des musées eux-mêmes, sans intermédiaire :
// Harvest.swift et Api.swift. Rien que Foundation : ce fichier se teste aussi sous Linux.

import Foundation

struct LocalServer: Sendable {
    /// Ce que le serveur répond : les octets et leur type.
    struct Answer: Sendable {
        var data: Data
        var type: String
    }

    static let scheme = "arteon"
    static let shared = LocalServer(root: findMuseum(), updates: Updates.folder)

    /// Le dossier du musée ; `nil` si l'application a été compilée sans lui.
    let root: URL?
    /// Les fichiers plus récents reçus par Internet (Updates) : ils passent avant.
    var updates: URL? = nil

    /// Le fichier d'un chemin (`tableaux/van-gogh/iris.jpg`, `en/van-gogh/galerie/`), s'il est
    /// dans le musée. Un dossier donne sa page `index.html`, comme sur le site.
    func file(_ path: String) -> URL? {
        updates.flatMap { file(path, in: $0) } ?? root.flatMap { file(path, in: $0) }
    }

    /// Le fichier tel qu'il a été embarqué, sans les mises à jour.
    var embedded: LocalServer { LocalServer(root: root) }

    private func file(_ path: String, in root: URL) -> URL? {
        let parts = path.split(separator: "/").map(String.init)
        // Jamais hors du musée.
        guard !parts.contains(".."), !parts.contains(".") else { return nil }
        var file = parts.reduce(root) { $0.appendingPathComponent($1) }
        var folder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: file.path, isDirectory: &folder) else { return nil }
        if folder.boolValue {
            file.appendPathComponent("index.html")
            guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        }
        return file
    }

    func answer(_ path: String) -> Answer? {
        guard let file = file(path), let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return nil }
        return Answer(data: data, type: Self.type(of: file.pathExtension))
    }

    /// Le type d'un fichier. Les modules JavaScript et le WebAssembly ne s'ouvrent dans WebKit
    /// qu'avec le bon.
    static func type(of pathExtension: String) -> String {
        switch pathExtension.lowercased() {
        case "html": "text/html; charset=utf-8"
        case "js", "mjs": "text/javascript; charset=utf-8"
        case "css": "text/css; charset=utf-8"
        case "json": "application/json; charset=utf-8"
        case "webmanifest": "application/manifest+json"
        case "wasm": "application/wasm"
        case "svg": "image/svg+xml"
        case "png": "image/png"
        case "jpg", "jpeg": "image/jpeg"
        case "webp": "image/webp"
        case "gif": "image/gif"
        case "ico": "image/x-icon"
        case "otf": "font/otf"
        case "ttf": "font/ttf"
        case "woff2": "font/woff2"
        default: "application/octet-stream"
        }
    }

    /// Le dossier Musee : celui donné au lancement (`-musee <dossier>`), celui de
    /// l'application (Xcode), ou celui du paquet de ressources (Swift Playgrounds).
    private static func findMuseum() -> URL? {
        func museum(in folder: URL?) -> URL? {
            guard let candidate = folder?.appendingPathComponent("Musee", isDirectory: true),
                  FileManager.default.fileExists(atPath: candidate.appendingPathComponent("catalogue.json").path)
            else { return nil }
            return candidate
        }
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-musee"), i + 1 < args.count {
            return URL(fileURLWithPath: args[i + 1], isDirectory: true)
        }
        let resources = Bundle.main.resourceURL
        if let found = museum(in: resources) { return found }
        guard let resources, let inside = try? FileManager.default.contentsOfDirectory(at: resources, includingPropertiesForKeys: nil)
        else { return nil }
        for bundle in inside where bundle.pathExtension == "bundle" {
            if let found = museum(in: Bundle(url: bundle)?.resourceURL ?? bundle) { return found }
        }
        return nil
    }
}

/// Les pages du site que la galerie 3D demande et qui sont des écrans de l'application, ou des
/// réponses qu'elle compose elle-même.
enum GalleryPath: Equatable {
    /// La page d'une œuvre de l'exposition (`/van-gogh/oeuvres/iris`).
    case work(exhibition: String, work: String)
    /// La page d'une œuvre du monde (`/monde/#/oeuvre/met-1`).
    case collectionWork(String)
    /// La liste des œuvres de l'aile (`/monde/donnees/expo-van-gogh.json`).
    case wing(String)
    /// La vignette d'une œuvre de l'aile (`/monde/v/met-1.webp`).
    case thumbnail(String)

    init?(_ url: URL) {
        var parts = url.path.split(separator: "/").map(String.init)
        // La langue de la page d'abord (`/en/van-gogh/…`).
        if let first = parts.first, AppLanguage(rawValue: first) != nil { parts.removeFirst() }
        let page = "/oeuvre/"
        if parts == ["monde"], let fragment = url.fragment?.removingPercentEncoding, fragment.hasPrefix(page) {
            self = .collectionWork(String(fragment.dropFirst(page.count)))
        } else if parts.count == 3, parts[0] == "monde", parts[1] == "donnees", parts[2].hasPrefix("expo-"), parts[2].hasSuffix(".json") {
            self = .wing(String(parts[2].dropFirst(5).dropLast(5)))
        } else if parts.count == 3, parts[0] == "monde", parts[1] == "v", parts[2].hasSuffix(".webp") {
            self = .thumbnail(String(parts[2].dropLast(5)))
        } else if parts.count == 3, parts[1] == "oeuvres" {
            self = .work(exhibition: parts[0], work: parts[2])
        } else {
            return nil
        }
    }
}

/// Les listes qui s'enrichissent entre deux versions de l'application (les musées à
/// moissonner, ceux interrogés pour un artiste, les sujets, l'annuaire des artistes) : relues
/// une fois par jour dans le dépôt public d'ARTEON sur GitHub, de simples fichiers. Un musée
/// ajouté au dépôt arrive ainsi dans l'application sans la réinstaller. Sans réponse, ou avec
/// une réponse douteuse, les listes embarquées servent.
enum Updates {
    static let source = URL(string: "https://raw.githubusercontent.com/maxlestage/ARTEON/master/outils/monde/")!
    static let files = ["moisson.json", "sources.json", "sujets.json", "annuaire.json", "alias.json", "sections.json", "liens_expositions.json"]

    /// Un dossier par version de l'application : une nouvelle version repart de ses listes.
    static let folder: URL? = {
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("mises-a-jour-\(build)", isDirectory: true)
    }()

    /// `true` si les listes viennent d'être relues.
    @discardableResult
    static func run(to folder: URL? = folder, embedded: LocalServer = .shared.embedded, now: Date = Date(),
                    fetch: @escaping Harvester.Fetch = { try await Api.network($0, headers: $1, timeout: $2) }) async -> Bool {
        guard let folder else { return false }
        let target = folder.appendingPathComponent("monde", isDirectory: true)
        let stamp = folder.appendingPathComponent("date")
        if let last = try? FileManager.default.attributesOfItem(atPath: stamp.path)[.modificationDate] as? Date,
           now.timeIntervalSince(last) < 3 * 3600 { return false }
        try? FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let received = await withTaskGroup(of: Bool.self) { group in
            for name in files {
                group.addTask {
                    guard let data = try? await fetch(source.appendingPathComponent(name), [:], 15),
                          isSound(data, name, embedded.answer("monde/\(name)")?.data) else { return false }
                    return (try? data.write(to: target.appendingPathComponent(name), options: .atomic)) != nil
                }
            }
            return await group.reduce(true) { $0 && $1 }
        }
        if received { try? Data().write(to: stamp) }
        return received
    }

    /// Du JSON entier, lisible par cette version, et pas nettement plus court que la liste embarquée.
    static func isSound(_ data: Data, _ name: String, _ embedded: Data?) -> Bool {
        guard (try? JSONSerialization.jsonObject(with: data)) != nil, data.count * 2 > (embedded?.count ?? 0) else { return false }
        return name != "moisson.json" || HarvestPlan.parse(data)?.museums.isEmpty == false
    }
}
