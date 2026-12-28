// Les œuvres du monde en mémoire. Elles sont des centaines de milliers : leurs textes sont écrits bout
// à bout dans un fichier temporaire que le système lit par morceaux, à la demande, et qu'il peut
// oublier quand la mémoire manque. Il reste en mémoire quelques nombres par œuvre. Une œuvre
// (`CollectionWork`) n'est composée que lorsqu'on la demande.
//
// Rien que Foundation : ce fichier se teste aussi sous Linux.

import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Des octets qui ne changent plus : un fichier projeté en mémoire, sinon un bloc de mémoire.
final class FrozenBytes: @unchecked Sendable {
    let all: UnsafeRawBufferPointer
    private let mapped: Bool

    fileprivate init(mapped all: UnsafeRawBufferPointer) { (self.all, mapped) = (all, true) }

    fileprivate init(copying bytes: [UInt8]) {
        let copy = UnsafeMutableRawBufferPointer.allocate(byteCount: bytes.count, alignment: 8)
        copy.copyBytes(from: bytes)
        (all, mapped) = (UnsafeRawBufferPointer(copy), false)
    }

    deinit {
        if mapped { munmap(UnsafeMutableRawPointer(mutating: all.baseAddress), all.count) } else { all.deallocate() }
    }
}

/// Écrit des octets l'un après l'autre dans un fichier temporaire, sans les garder en mémoire. Si le
/// disque est plein, ils restent en mémoire.
struct ByteWriter {
    private(set) var count = 0
    private var waiting: [UInt8] = []
    private var file: Int32
    private var written = 0
    private static let chunk = 1 << 20

    /// `folder` : où écrire (un dossier absent : tout reste en mémoire).
    init(folder: URL = FileManager.default.temporaryDirectory) {
        let path = folder.appendingPathComponent("oeuvres-\(UUID().uuidString)").path
        file = open(path, O_RDWR | O_CREAT | O_EXCL, 0o600)
        // Sans nom, le fichier disparaît de lui-même avec sa projection, même si l'application s'arrête.
        if file >= 0 { unlink(path) }
    }

    mutating func append(_ bytes: some Sequence<UInt8>) {
        let before = waiting.count
        waiting.append(contentsOf: bytes)
        count += waiting.count - before
        if file >= 0, waiting.count >= Self.chunk { flush() }
    }

    private mutating func flush() {
        var done = 0
        while done < waiting.count {
            let n = waiting.withUnsafeBytes { write(file, $0.baseAddress! + done, $0.count - done) }
            if n > 0 {
                done += n
            } else if errno != EINTR {
                // Ce qui est déjà écrit revient en mémoire, et la suite y reste.
                waiting = readBack() + waiting
                close(file)
                (file, written) = (-1, 0)
                return
            }
        }
        written += done
        waiting.removeAll(keepingCapacity: true)
    }

    /// Les octets écrits ; l'écriture est finie.
    mutating func finish() -> FrozenBytes {
        if file >= 0, !waiting.isEmpty { flush() }
        defer {
            if file >= 0 { close(file) }
            (file, waiting) = (-1, [])
        }
        if file >= 0, written > 0, let start = mmap(nil, written, PROT_READ, MAP_PRIVATE, file, 0), start != MAP_FAILED {
            return FrozenBytes(mapped: UnsafeRawBufferPointer(start: start, count: written))
        }
        return FrozenBytes(copying: readBack() + waiting)
    }

    /// Ce qui est déjà dans le fichier.
    private func readBack() -> [UInt8] {
        var back = [UInt8](repeating: 0, count: written)
        var done = 0
        while done < back.count {
            let n = back.withUnsafeMutableBytes { pread(file, $0.baseAddress! + done, $0.count - done, off_t(done)) }
            if n > 0 { done += n } else if n == 0 || errno != EINTR { break }
        }
        return back
    }
}

/// Les œuvres, rangées. Elles ne changent plus : une nouvelle liste se fait avec `Packer`.
final class PackedWorks: Sendable {
    /// Ce qui reste en mémoire pour une œuvre : son année, et l'endroit de ses textes. Un nom que d'autres
    /// œuvres portent aussi (l'artiste, la technique…) n'est écrit qu'une fois ; zéro : aucun.
    fileprivate struct Row {
        var start: UInt32 = 0
        /// `Int32.min` : sans date.
        var year: Int32 = .min
        var artist: UInt32 = 0, date: UInt32 = 0, medium: UInt32 = 0, category: UInt32 = 0, origin: UInt32 = 0, museum: UInt32 = 0
    }

    fileprivate let rows: [Row]
    fileprivate let texts: FrozenBytes
    /// L'endroit des noms de musées et de catégories, pour trier sans composer les œuvres.
    fileprivate let groups: [String: UInt32]
    /// Les rares œuvres dont la fiche est déjà là.
    private let extras: [UInt32: CollectionWork.Box]
    /// Le rang des œuvres d'après leur identifiant (adressage ouvert ; `UInt32.max` : place libre).
    private let slots: [UInt32]

    fileprivate init(rows: [Row], texts: FrozenBytes, groups: [String: UInt32], extras: [UInt32: CollectionWork.Box]) {
        (self.rows, self.texts, self.groups, self.extras) = (rows, texts, groups, extras)
        var size = 8
        while size < rows.count * 3 / 2 { size *= 2 }
        var slots = [UInt32](repeating: .max, count: size)
        for i in rows.indices {
            let id = Self.field(rows[i].start, texts)
            var slot = Self.hash(id) & (size - 1)
            // Un identifiant déjà là : la dernière œuvre l'emporte.
            while slots[slot] != .max, !Self.same(Self.field(rows[Int(slots[slot])].start, texts), id) { slot = (slot + 1) & (size - 1) }
            slots[slot] = UInt32(i)
        }
        self.slots = slots
    }

    private static func hash(_ id: UnsafeRawBufferPointer) -> Int {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in id { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01B3 }
        return Int(truncatingIfNeeded: hash ^ (hash >> 32))
    }

    private static func same(_ a: UnsafeRawBufferPointer, _ b: UnsafeRawBufferPointer) -> Bool {
        a.count == b.count && (a.isEmpty || memcmp(a.baseAddress!, b.baseAddress!, a.count) == 0)
    }

    /// Le texte écrit à cet endroit : sa longueur plus un (zéro : aucun texte), sept bits par octet,
    /// puis lui. `at` passe au suivant.
    private static func next(_ at: inout Int, _ texts: FrozenBytes) -> UnsafeRawBufferPointer? {
        var (length, shift) = (0, 0)
        while true {
            let byte = Int(texts.all[at])
            at += 1
            length |= (byte & 0x7F) << shift
            shift += 7
            if byte < 0x80 { break }
        }
        guard length > 0 else { return nil }
        defer { at += length - 1 }
        return UnsafeRawBufferPointer(rebasing: texts.all[at..<at + length - 1])
    }

    private static func field(_ place: UInt32, _ texts: FrozenBytes) -> UnsafeRawBufferPointer {
        var at = Int(place)
        return next(&at, texts) ?? UnsafeRawBufferPointer(start: nil, count: 0)
    }

    fileprivate func name(_ place: UInt32) -> String? {
        place == 0 ? nil : String(decoding: Self.field(place, texts), as: UTF8.self)
    }

    func position(_ id: String) -> Int? {
        var id = id
        return id.withUTF8 { bytes in
            let id = UnsafeRawBufferPointer(bytes)
            var slot = Self.hash(id) & (slots.count - 1)
            while slots[slot] != .max {
                if Self.same(Self.field(rows[Int(slots[slot])].start, texts), id) { return Int(slots[slot]) }
                slot = (slot + 1) & (slots.count - 1)
            }
            return nil
        }
    }

    /// Le rang ici de chaque œuvre d'une autre liste (`UInt32.max` : elle n'y est plus).
    func ranks(of other: PackedWorks) -> [UInt32] {
        other.rows.map { row in
            let id = Self.field(row.start, other.texts)
            var slot = Self.hash(id) & (slots.count - 1)
            while slots[slot] != .max {
                if Self.same(Self.field(rows[Int(slots[slot])].start, texts), id) { return slots[slot] }
                slot = (slot + 1) & (slots.count - 1)
            }
            return .max
        }
    }

    fileprivate func work(_ i: Int) -> CollectionWork {
        let row = rows[i]
        var at = Int(row.start)
        func text() -> String? { Self.next(&at, texts).map { String(decoding: $0, as: UTF8.self) } }
        return CollectionWork(
            id: text() ?? "", title: text() ?? "", artist: name(row.artist) ?? "", date: name(row.date),
            year: row.year == .min ? nil : Int(row.year), medium: name(row.medium), category: name(row.category),
            origin: name(row.origin), museum: name(row.museum) ?? "", remoteID: text(), shortThumb: text(), shortImage: text(),
            box: extras.isEmpty ? nil : extras[UInt32(i)]
        )
    }
}

/// Range des œuvres une à une.
struct Packer {
    private var rows: [PackedWorks.Row] = []
    private var texts: ByteWriter
    /// L'endroit de chaque nom déjà écrit.
    private var places: [String: UInt32] = [:]
    private var groups: [String: UInt32] = [:]
    private var extras: [UInt32: CollectionWork.Box] = [:]

    init(folder: URL = FileManager.default.temporaryDirectory) {
        texts = ByteWriter(folder: folder)
        // Rien n'est écrit à l'endroit zéro : il veut dire « aucun nom ».
        texts.append(CollectionOfOne(0))
    }

    var count: Int { rows.count }

    mutating func append(_ work: CollectionWork) {
        var row = PackedWorks.Row()
        (row.artist, row.date, row.medium, row.origin) = (place(work.artist), place(work.date), place(work.medium), place(work.origin))
        (row.category, row.museum) = (place(work.category), place(work.museum))
        if let category = work.category { groups[category] = row.category }
        groups[work.museum] = row.museum
        if let year = work.year { row.year = Int32(clamping: year) }
        row.start = UInt32(texts.count)
        for text in [work.id, work.title, work.remoteID, work.shortThumb, work.shortImage] { write(text) }
        if let box = work.box { extras[UInt32(rows.count)] = box }
        rows.append(row)
    }

    mutating func finish() -> WorkList {
        places = [:]
        return WorkList(PackedWorks(rows: rows, texts: texts.finish(), groups: groups, extras: extras))
    }

    private mutating func place(_ name: String?) -> UInt32 {
        guard let name else { return 0 }
        if let known = places[name] { return known }
        let place = UInt32(texts.count)
        write(name)
        places[name] = place
        return place
    }

    private mutating func write(_ text: String?) {
        var length = text.map { $0.utf8.count + 1 } ?? 0
        while length >= 0x80 {
            texts.append(CollectionOfOne(UInt8(length & 0x7F | 0x80)))
            length >>= 7
        }
        texts.append(CollectionOfOne(UInt8(length)))
        if let text { texts.append(text.utf8) }
    }
}

/// Une liste d'œuvres rangées : toutes, ou celles d'un filtre. Elle se copie pour rien, et ne compose que
/// les œuvres qu'on lit.
struct WorkList: RandomAccessCollection, Sendable {
    let packed: PackedWorks
    /// Le rang des œuvres de la liste ; `nil` : toutes.
    private var chosen: [UInt32]?

    init(_ packed: PackedWorks) { self.packed = packed }

    init(_ works: some Sequence<CollectionWork>) {
        var packer = Packer()
        for work in works { packer.append(work) }
        self = packer.finish()
    }

    var startIndex: Int { 0 }
    var endIndex: Int { chosen?.count ?? packed.rows.count }
    private func rank(_ i: Int) -> Int { chosen.map { Int($0[i]) } ?? i }
    subscript(i: Int) -> CollectionWork { packed.work(rank(i)) }

    /// Celles qui ont ces rangs, dans cet ordre.
    func at(_ ranks: some Sequence<UInt32>) -> WorkList {
        var list = self
        list.chosen = ranks.map { UInt32(rank(Int($0))) }
        return list
    }

    /// Le rang de chaque œuvre de la liste parmi toutes.
    var ranks: [UInt32] { chosen ?? packed.rows.indices.map(UInt32.init) }

    private func matching(limit: Int, _ matches: (PackedWorks.Row) -> Bool) -> WorkList {
        var found: [UInt32] = []
        for i in indices where found.count < limit {
            let rank = rank(i)
            if matches(packed.rows[rank]) { found.append(UInt32(rank)) }
        }
        var list = self
        list.chosen = found
        return list
    }

    func of(museum: String, limit: Int = .max) -> WorkList {
        guard let place = packed.groups[museum] else { return at([]) }
        return matching(limit: limit) { $0.museum == place }
    }

    func of(museums: Set<String>) -> WorkList {
        let places = Set(museums.compactMap { packed.groups[$0] })
        return places.isEmpty ? at([]) : matching(limit: .max) { places.contains($0.museum) }
    }

    /// Une œuvre sans catégorie est dans les « Autres objets ».
    func of(categories: Set<String>, limit: Int = .max) -> WorkList {
        var places = Set(categories.compactMap { packed.groups[$0] })
        if categories.contains(CollectionWork.otherCategory) { places.insert(0) }
        return places.isEmpty ? at([]) : matching(limit: limit) { places.contains($0.category) }
    }

    func of(year matches: (Int?) -> Bool, limit: Int = .max) -> WorkList {
        matching(limit: limit) { matches($0.year == .min ? nil : Int($0.year)) }
    }

    /// Le nombre d'œuvres de chaque catégorie, les plus nombreuses d'abord.
    var categories: [(name: String, count: Int)] {
        var counts: [UInt32: Int] = [:]
        for i in indices { counts[packed.rows[rank(i)].category, default: 0] += 1 }
        return Dictionary(counts.map { (packed.name($0.key) ?? CollectionWork.otherCategory, $0.value) }, uniquingKeysWith: +)
            .map { (name: $0.key, count: $0.value) }
            .sorted { ($1.count, $0.name) < ($0.count, $1.name) }
    }
}

extension WorkList: ExpressibleByArrayLiteral {
    static let empty = WorkList([])
    init(arrayLiteral works: CollectionWork...) { self = works.isEmpty ? .empty : WorkList(works) }
}

extension WorkList: Decodable {
    init(from decoder: any Decoder) throws { self.init(try [CollectionWork](from: decoder)) }
}
