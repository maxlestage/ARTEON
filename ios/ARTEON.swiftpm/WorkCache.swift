// Le cache des œuvres : tout ce que l'application reçoit des musées en les visitant (les images,
// les fiches, le catalogue de chaque artiste) reste sur l'appareil, et ressert à la visite
// suivante, même sans connexion. Une image ne change pas : elle n'est jamais redemandée. Une
// fiche ou un catalogue l'est au bout d'un mois ; si le musée ne répond pas, l'ancien sert.
//
// Un fichier par adresse, dans le dossier des caches (iOS peut le vider si la place manque, et
// il n'est pas dans la sauvegarde). Au-delà d'un gigaoctet, ce qui n'a pas servi depuis le plus
// longtemps part. La liste des œuvres du monde est gardée à part, sans limite : Harvest.swift.
// Rien que Foundation : ce fichier se teste aussi sous Linux.

import Foundation

struct WorkCache: Sendable {
    let folder: URL
    var limit: Int64 = 1_000_000_000
    /// L'âge auquel une fiche est redemandée, et celui d'une réponse presque vide : le musée
    /// n'avait peut-être pas tout à fait répondu.
    static let lifetime: TimeInterval = 30 * 24 * 3600, shortLifetime: TimeInterval = 24 * 3600

    static let shared = WorkCache(
        folder: (FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("oeuvres", isDirectory: true)
    )

    init(folder: URL, limit: Int64 = 1_000_000_000) {
        (self.folder, self.limit) = (folder, limit)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    /// Le fichier d'une adresse : deux empreintes de 64 bits (FNV-1a), dans un de 256 dossiers.
    private func file(_ key: String) -> URL {
        func hash(_ seed: UInt64) -> UInt64 {
            key.utf8.reduce(seed) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
        }
        func hex(_ value: UInt64) -> String {
            let text = String(value, radix: 16)
            return String(repeating: "0", count: 16 - text.count) + text
        }
        let name = hex(hash(0xCBF2_9CE4_8422_2325)) + hex(hash(0x9E37_79B9_7F4A_7C15))
        return folder.appendingPathComponent(String(name.prefix(2)), isDirectory: true).appendingPathComponent(name)
    }

    static func isImage(_ data: Data) -> Bool {
        let start = [UInt8](data.prefix(4))
        return [[0xFF, 0xD8], [0x89, 0x50, 0x4E, 0x47], [0x52, 0x49, 0x46, 0x46], [0x47, 0x49, 0x46], [0x49, 0x49, 0x2A], [0x4D, 0x4D, 0x00]]
            .contains { start.starts(with: $0) }
    }

    /// Ce qui est gardé pour une adresse, et s'il est encore assez récent pour s'en contenter.
    func get(_ key: String, now: Date = Date()) -> (data: Data, fresh: Bool)? {
        let file = file(key)
        // Neuf octets d'abord : compressé ou non, et la date de la réponse.
        guard let kept = try? Data(contentsOf: file), kept.count > 9 else { return nil }
        let received = Date(timeIntervalSince1970: TimeInterval(kept.dropFirst().prefix(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }))
        var data = Data(kept.dropFirst(9))
        if kept.first == 1 {
            #if canImport(Darwin)
            guard let whole = try? (data as NSData).decompressed(using: .lzfse) as Data else { return nil }
            data = whole
            #else
            return nil
            #endif
        }
        // Le fichier vient de servir : il partira après les autres. Une fois par jour suffit.
        if let used = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date,
           now.timeIntervalSince(used) > 24 * 3600 {
            try? FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: file.path)
        }
        let age = now.timeIntervalSince(received)
        return (data, Self.isImage(data) || age < (data.count < 1024 ? Self.shortLifetime : Self.lifetime))
    }

    /// Garde la réponse d'une adresse : une image ou du JSON entier. Une page d'erreur ou une
    /// réponse coupée ne sont pas gardées.
    func put(_ key: String, _ data: Data, now: Date = Date()) {
        let image = Self.isImage(data)
        guard image || (try? JSONSerialization.jsonObject(with: data)) != nil else { return }
        var kept = Data([0])
        let seconds = UInt64(max(0, now.timeIntervalSince1970))
        for shift in stride(from: 56, through: 0, by: -8) { kept.append(UInt8(truncatingIfNeeded: seconds >> UInt64(shift))) }
        #if canImport(Darwin)
        if !image, data.count > 512, let smaller = try? (data as NSData).compressed(using: .lzfse) as Data, smaller.count < data.count * 9 / 10 {
            kept[0] = 1
            kept.append(smaller)
        } else {
            kept.append(data)
        }
        #else
        kept.append(data)
        #endif
        let file = file(key)
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? kept.write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: file.path)
    }

    private func files() -> [(url: URL, size: Int64, used: Date)] {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        guard let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys) else { return [] }
        return all.compactMap { item in
            guard let url = item as? URL, let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { return nil }
            return (url, Int64(values.fileSize ?? 0), values.contentModificationDate ?? .distantPast)
        }
    }

    /// La place prise, en octets.
    func size() -> Int64 { files().reduce(0) { $0 + $1.size } }

    /// Revient sous la limite (avec un peu de marge), en ôtant ce qui n'a pas servi depuis le plus
    /// longtemps.
    func trim() {
        let files = files()
        var total = files.reduce(0) { $0 + $1.size }
        guard total > limit else { return }
        for file in files.sorted(by: { $0.used < $1.used }) where total > limit * 9 / 10 {
            try? FileManager.default.removeItem(at: file.url)
            total -= file.size
        }
    }

    func erase() {
        for item in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
            try? FileManager.default.removeItem(at: item)
        }
    }
}
