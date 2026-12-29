// Les images de Wikimedia Commons, par leur adresse directe. « Special:FilePath » y mène aussi, mais par deux
// redirections que Wikimedia compte et limite vite : elle reste le secours. Comme le site (public/direct/commons.js).
// Rien que Foundation : ce fichier se teste aussi sous Linux.

import Foundation

enum Commons {
    private static let start = "https://commons.wikimedia.org/wiki/Special:FilePath/"

    /// L'adresse directe d'une vignette ; `nil` si ce n'en est pas une, ou d'un format que Commons renomme.
    static func direct(_ url: URL) -> URL? {
        let address = url.absoluteString
        guard address.hasPrefix(start), let query = address.range(of: "?width=", options: .backwards), let width = Int(address[query.upperBound...]),
              var name = address[address.index(address.startIndex, offsetBy: start.count)..<query.lowerBound].removingPercentEncoding,
              ["jpg", "jpeg", "png", "gif", "webp"].contains(name.split(separator: ".").last?.lowercased() ?? "") else { return nil }
        name = name.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " ", with: "_")
        name = name.prefix(1).uppercased() + name.dropFirst()
        let hash = md5(Array(name.utf8)), written = LiveWorks.encode(name)
        return URL(string: "https://thumb.wikimedia.org/wikipedia/commons/thumb/\(hash.prefix(1))/\(hash.prefix(2))/\(written)/\(width)px-\(written)")
    }

    /// L'image : par l'adresse directe, sinon par l'adresse officielle, après l'attente demandée.
    static func data(_ url: URL, _ ask: (URL) async throws -> Data) async throws -> Data {
        guard url.host == "commons.wikimedia.org" else { return try await ask(url) }
        await Gate.wikimedia.enter()
        do {
            let data = try await fetch(url, ask)
            await Gate.wikimedia.leave()
            return data
        } catch {
            await Gate.wikimedia.leave()
            throw error
        }
    }

    private static func fetch(_ url: URL, _ ask: (URL) async throws -> Data) async throws -> Data {
        if let direct = direct(url) {
            // Trop de demandes d'un coup : la même, après l'attente que Wikimedia indique (une seconde, d'ordinaire).
            for _ in 0..<3 {
                do { return try await ask(direct) } catch let failure as HTTPFailure {
                    guard failure.status == 429 else { break }
                    try await Task.sleep(for: .seconds(min(failure.retryAfter ?? 1.5, 10)))
                }
            }
        }
        return try await ask(url)
    }

    private static let shifts: [[UInt32]] = [[7, 12, 17, 22], [5, 9, 14, 20], [4, 11, 16, 23], [6, 10, 15, 21]]
    private static let sines: [UInt32] = (1...64).map { UInt32(abs(sin(Double($0))) * 4_294_967_296) }

    /// Le dossier d'une image est le début de l'empreinte MD5 de son nom.
    static func md5(_ message: [UInt8]) -> String {
        var bytes = message + [0x80]
        while bytes.count % 64 != 56 { bytes.append(0) }
        for shift in stride(from: 0, to: 64, by: 8) { bytes.append(UInt8(truncatingIfNeeded: UInt64(message.count * 8) >> UInt64(shift))) }
        var state: [UInt32] = [0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476]
        for block in stride(from: 0, to: bytes.count, by: 64) {
            var words = [UInt32](repeating: 0, count: 16)
            for i in 0..<64 {
                let byte = UInt32(bytes[block + i])
                words[i / 4] |= byte << UInt32(8 * (i % 4))
            }
            var (a, b, c, d) = (state[0], state[1], state[2], state[3])
            for i in 0..<64 {
                let mix: UInt32, word: Int
                switch i / 16 {
                case 0: (mix, word) = ((b & c) | (~b & d), i)
                case 1: (mix, word) = ((d & b) | (~d & c), (5 * i + 1) % 16)
                case 2: (mix, word) = (b ^ c ^ d, (3 * i + 5) % 16)
                default: (mix, word) = (c ^ (b | ~d), (7 * i) % 16)
                }
                let sum: UInt32 = a &+ mix &+ sines[i] &+ words[word]
                let shift: UInt32 = shifts[i / 16][i % 4]
                let turned: UInt32 = (sum << shift) | (sum >> (32 - shift))
                (a, d, c, b) = (d, c, b, b &+ turned)
            }
            state = [state[0] &+ a, state[1] &+ b, state[2] &+ c, state[3] &+ d]
        }
        var hex = ""
        for value in state {
            for i in 0..<4 {
                let byte = UInt8(truncatingIfNeeded: value >> UInt32(8 * i))
                hex += (byte < 16 ? "0" : "") + String(byte, radix: 16)
            }
        }
        return hex
    }
}

/// Pas plus de quelques demandes à la fois : un serveur qu'on presse finit par refuser.
actor Gate {
    static let wikimedia = Gate(6)
    private var free: Int
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(_ width: Int) { free = width }

    func enter() async {
        if free > 0 { free -= 1 } else { await withCheckedContinuation { waiting.append($0) } }
    }

    func leave() {
        if waiting.isEmpty { free += 1 } else { waiting.removeFirst().resume() }
    }
}
