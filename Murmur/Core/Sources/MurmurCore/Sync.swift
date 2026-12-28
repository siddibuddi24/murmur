import Foundation

/// Everything the Mac and the iPhone share. Past dictations are not in here.
public struct SyncState: Codable, Equatable, Sendable {
    /// Both sides must speak the same version.
    public static let version = 1
    public var version = SyncState.version
    public var words: [Word] = [], deletedWords: [UUID: Date] = [:]
    public var snippets: [Snippet] = [], deletedSnippets: [UUID: Date] = [:]
    public var styles: [String: StyleEntry] = [:]
    /// When the iPhone app stops working. Only told to the Mac, never merged.
    public var phoneEnds: Date?
    public init() {}
    public init(_ w: WordList, _ s: SnippetList, _ b: StyleBook) {
        words = w.words; deletedWords = w.deleted; snippets = s.items; deletedSnippets = s.deleted; styles = b.entries
    }

    /// The same answer whichever side asks: the newest change wins, and
    /// something deleted on one side stays deleted on both.
    public static func merge(_ a: SyncState, _ b: SyncState) -> SyncState {
        var m = SyncState()
        m.deletedWords = Tombstones.merge(a.deletedWords, b.deletedWords)
        m.deletedSnippets = Tombstones.merge(a.deletedSnippets, b.deletedSnippets)
        m.words = settle(a.words + b.words, gone: m.deletedWords, when: \.added, same: WordList.key)
        m.snippets = settle(a.snippets + b.snippets, gone: m.deletedSnippets, when: \.modified, same: { Snippets.words($0.say).joined(separator: " ") })
        m.styles = a.styles.merging(b.styles) { StyleEntry.newer($0, $1) }
        return m
    }
    /// One of each, newest first.
    private static func settle<T: Identifiable & Encodable>(_ all: [T], gone: [UUID: Date], when: (T) -> Date, same: (T) -> String) -> [T] where T.ID == UUID {
        let order = all.filter { gone[$0.id] == nil }.map { ($0, when($0), $0.id.uuidString + fingerprint($0)) }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.2 > $1.2 }.map(\.0)
        var ids = Set<UUID>(), keys = Set<String>()
        return order.filter { let new = !ids.contains($0.id) && !keys.contains(same($0)); if new { ids.insert($0.id); keys.insert(same($0)) }; return new }
    }
    /// Breaks ties the same way on both devices.
    static func fingerprint(_ v: some Encodable) -> String {
        let e = JSONEncoder(); e.outputFormatting = .sortedKeys
        return (try? e.encode(v)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}

/// One style's training, and when it last changed. No training means it was removed.
public struct StyleEntry: Codable, Equatable, Sendable {
    public var training: Training?, changed: Date
    public init(training: Training?, changed: Date) { self.training = training; self.changed = changed }
    static func newer(_ a: StyleEntry, _ b: StyleEntry) -> StyleEntry {
        a.changed != b.changed ? (a.changed > b.changed ? a : b) : SyncState.fingerprint(a) >= SyncState.fingerprint(b) ? a : b
    }
}

/// What was deleted, so the other device doesn't bring it back. Kept for a
/// year, in a file of its own beside the list.
enum Tombstones {
    static func file(for list: URL) -> URL { list.deletingPathExtension().appendingPathExtension("deleted.json") }
    static func read(_ list: URL) -> [UUID: Date] { (try? Data(contentsOf: file(for: list))).flatMap { try? JSONDecoder().decode([UUID: Date].self, from: $0) } ?? [:] }
    static func merge(_ a: [UUID: Date], _ b: [UUID: Date]) -> [UUID: Date] { a.merging(b) { max($0, $1) } }
    static func save(_ t: [UUID: Date], _ list: URL) {
        let live = t.filter { $0.value > Date(timeIntervalSinceNow: -366 * 86_400) }
        if live.isEmpty, !FileManager.default.fileExists(atPath: file(for: list).path) { return }
        Files.save(live, to: file(for: list))
    }
}

enum Files {
    static func save(_ v: some Encodable, to file: URL) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(v) else { return }
        try? data.write(to: file, options: .atomic)
        #if os(macOS)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        #endif
    }
}

/// One message on the wire: four bytes of length, then the state as JSON.
public enum SyncFrame {
    public static let limit = 8_000_000
    public static func pack(_ s: SyncState) throws -> Data {
        let body = try JSONEncoder().encode(s)
        return withUnsafeBytes(of: UInt32(body.count).bigEndian) { Data($0) } + body
    }
    /// The length of the body, or nil when it can't be right.
    public static func length(_ head: Data) -> Int? {
        guard head.count == 4 else { return nil }
        let n = head.reduce(0) { $0 << 8 | Int($1) }
        return n > 0 && n <= limit ? n : nil
    }
    public static func unpack(_ body: Data) throws -> SyncState { try JSONDecoder().decode(SyncState.self, from: body) }
}
