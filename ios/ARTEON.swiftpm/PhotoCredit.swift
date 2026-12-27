import Foundation

/// Qui a photographié une œuvre, et sous quelle licence : la page de son fichier sur Wikimedia
/// Commons le dit. La reproduction d'un tableau y est du domaine public comme lui ; la photographie
/// d'une sculpture ou d'un objet appartient à son auteur, qu'il faut citer (CC BY, CC BY-SA).
struct PhotoCredit: Equatable, Sendable {
    var author: String?
    var licence: String?
    /// Le texte de la licence.
    var licencePage: URL?

    /// « Dominique Provost · CC BY-SA 4.0 ».
    var line: String {
        let licence = self.licence == "Public domain" ? L("domaine public", "public domain", "dominio público") : self.licence
        return [author, licence].compactMap(\.self).joined(separator: " · ")
    }

    /// Le nom du fichier d'une image de Wikimedia Commons ; rien si l'image vient d'ailleurs.
    static func file(of image: String?) -> String? {
        guard let image, let url = URL(string: image), let host = url.host() else { return nil }
        let parts = url.path(percentEncoded: false).split(separator: "/").map(String.init)
        if host == "commons.wikimedia.org", let i = parts.firstIndex(of: "Special:FilePath") {
            return parts.dropFirst(i + 1).joined(separator: "/").nonEmpty
        }
        // …/wikipedia/commons/a/ab/Nom.jpg, ou …/commons/thumb/a/ab/Nom.jpg/250px-Nom.jpg
        if host == "upload.wikimedia.org", let i = parts.firstIndex(of: "commons") {
            let rest = parts.dropFirst(i + 1).drop { $0 == "thumb" }
            return rest.count > 2 ? rest[rest.startIndex + 2] : nil
        }
        return nil
    }

    /// La page du fichier : le crédit complet y est toujours, même si Commons ne répond pas à l'application.
    static func page(of file: String) -> URL? {
        URL(string: "https://commons.wikimedia.org")?.appending(path: "wiki/File:" + file.replacing(" ", with: "_"))
    }

    static func request(for file: String) -> URL? {
        var parts = URLComponents(string: "https://commons.wikimedia.org/w/api.php")
        parts?.queryItems = [
            URLQueryItem(name: "action", value: "query"), URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "formatversion", value: "2"), URLQueryItem(name: "prop", value: "imageinfo"),
            URLQueryItem(name: "iiprop", value: "extmetadata"),
            URLQueryItem(name: "iiextmetadatafilter", value: "Artist|Attribution|LicenseShortName|LicenseUrl"),
            URLQueryItem(name: "titles", value: "File:" + file),
        ]
        // « + » voudrait dire « espace » pour Commons.
        let query = parts?.percentEncodedQuery?.replacing("+", with: "%2B")
        parts?.percentEncodedQuery = query
        return parts?.url
    }

    static func parse(_ data: Data) -> PhotoCredit? {
        struct Answer: Decodable {
            struct Query: Decodable { var pages: [Page] }
            struct Page: Decodable { var imageinfo: [Info]? }
            struct Info: Decodable { var extmetadata: [String: Value]? }
            struct Value: Decodable { var value: String }
            var query: Query
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data),
              let found = answer.query.pages.first?.imageinfo?.first?.extmetadata else { return nil }
        func text(_ key: String) -> String? { found[key].flatMap { plain($0.value).nonEmpty } }
        let credit = PhotoCredit(author: text("Attribution") ?? text("Artist"), licence: text("LicenseShortName"),
                                 licencePage: text("LicenseUrl").flatMap(URL.init(string:)))
        return credit.author == nil && credit.licence == nil ? nil : credit
    }

    /// Le crédit d'un fichier, demandé une fois à Commons puis gardé sur l'appareil.
    static func load(_ file: String) async -> PhotoCredit? {
        guard let url = request(for: file), let data = try? await Api.data(url) else { return nil }
        return parse(data)
    }

    /// Commons écrit l'auteur en HTML (un lien vers sa page) : seulement le texte.
    private static func plain(_ html: String) -> String {
        var text = html.replacing(/<(style|script)[^>]*>.*?<\/\1>/.dotMatchesNewlines(), with: "").replacing(/<[^>]*>/, with: " ")
        let signs: KeyValuePairs = ["&nbsp;": " ", "&#160;": " ", "&quot;": "\"", "&#039;": "'", "&#39;": "'", "&lt;": "<", "&gt;": ">", "&amp;": "&"]
        for (code, sign) in signs {
            text = text.replacing(code, with: sign)
        }
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
