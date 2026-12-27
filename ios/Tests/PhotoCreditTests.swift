import Foundation
import Testing
@testable import ARTEON

/// Le photographe d'une œuvre et sa licence (PhotoCredit.swift).
@Suite struct PhotoCreditTests {
    @Test func theFileNameComesFromTheImageAddress() {
        let direct = "https://commons.wikimedia.org/wiki/Special:FilePath/De%20metser%2C%20George%20Minne.jpg?width=1280"
        #expect(PhotoCredit.file(of: direct) == "De metser, George Minne.jpg")
        let thumb = "https://upload.wikimedia.org/wikipedia/commons/thumb/a/ab/Buste%20%281%29.jpg/250px-Buste%20%281%29.jpg"
        #expect(PhotoCredit.file(of: thumb) == "Buste (1).jpg")
        #expect(PhotoCredit.file(of: "https://upload.wikimedia.org/wikipedia/commons/a/ab/Buste.jpg") == "Buste.jpg")
        #expect(PhotoCredit.file(of: "https://images.metmuseum.org/CRDImages/is/web-large/DP1.jpg") == nil)
        #expect(PhotoCredit.file(of: nil) == nil)
    }

    @Test func theRequestAndThePageKeepTheWholeName() throws {
        let name = "A + B & C ? é.jpg"
        let request = try #require(PhotoCredit.request(for: name))
        #expect(!request.absoluteString.contains("+"))
        let sent = URLComponents(url: request, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "titles" }
        #expect(sent?.value == "File:" + name)
        let page = try #require(PhotoCredit.page(of: name))
        #expect(page.query() == nil && page.path(percentEncoded: false) == "/wiki/File:A_+_B_&_C_?_é.jpg")
    }

    @Test func theAuthorIsReadWithoutItsHTML() throws {
        let answer = #"""
        {"query":{"pages":[{"imageinfo":[{"extmetadata":{
          "Artist":{"value":"<a href=\"//commons.wikimedia.org/wiki/User:X\" title=\"User:X\">Anne &amp; Paul</a>\n<b>Martin</b>"},
          "LicenseShortName":{"value":"CC BY-SA 4.0"},
          "LicenseUrl":{"value":"https://creativecommons.org/licenses/by-sa/4.0"}}}]}]}}
        """#
        let credit = try #require(PhotoCredit.parse(Data(answer.utf8)))
        #expect(credit.line == "Anne & Paul Martin · CC BY-SA 4.0")
        #expect(credit.licencePage?.host() == "creativecommons.org")
        #expect(PhotoCredit.parse(Data(#"{"query":{"pages":[{"missing":true}]}}"#.utf8)) == nil)
        #expect(PhotoCredit.parse(Data("<html>".utf8)) == nil)
    }
}
