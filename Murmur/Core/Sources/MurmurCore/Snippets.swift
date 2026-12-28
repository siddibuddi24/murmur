import Foundation

/// A phrase to say, and the text it turns into.
public struct Snippet: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID, say: String, text: String, added: Date
    /// When it was last edited, if it ever was.
    public var edited: Date?
    var modified: Date { edited ?? added }
    public init(id: UUID = UUID(), say: String, text: String, added: Date = Date(), edited: Date? = nil) { self.id = id; self.say = say; self.text = text; self.added = added; self.edited = edited }
}

/// Snippets in one JSON file, newest first.
public final class SnippetList {
    public private(set) var items: [Snippet] = []
    public private(set) var deleted: [UUID: Date]
    private let file: URL
    public init(file: URL) {
        self.file = file; deleted = Tombstones.read(file)
        guard let data = try? Data(contentsOf: file) else { return }
        if let saved = try? JSONDecoder().decode([Snippet].self, from: data) { items = saved }
        else { try? FileManager.default.moveItem(at: file, to: file.appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970))")) }
    }
    /// Saves a new one, or changes the one with `id`. Two can't share a phrase; the newer wins.
    @discardableResult public func save(say: String, text: String, id: UUID? = nil, now: Date = Date()) -> Snippet? {
        let say = WordList.tidy(say)
        guard !Snippets.words(say).isEmpty, say.count <= 60, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let at = items.firstIndex { $0.id == id }
        // The other device may have deleted it while it was being edited here.
        let id = id.flatMap { deleted[$0] == nil ? $0 : nil }
        let s = Snippet(id: id ?? UUID(), say: say, text: text, added: at.map { items[$0].added } ?? now, edited: at == nil ? nil : now)
        if let at { items[at] = s } else { items.insert(s, at: 0) }
        for old in items where old.id != s.id && Snippets.words(old.say) == Snippets.words(say) { deleted[old.id] = now }
        items.removeAll { deleted[$0.id] != nil }
        write(); return s
    }
    public func delete(_ id: UUID, now: Date = Date()) { items.removeAll { $0.id == id }; deleted[id] = now; write() }
    /// Takes over a merged state. True if the snippets changed.
    @discardableResult public func take(_ s: SyncState) -> Bool {
        let new = s.snippets != items
        guard new || s.deletedSnippets != deleted else { return false }
        items = s.snippets; deleted = s.deletedSnippets; write(); return new
    }
    private func write() {
        Files.save(items, to: file); Tombstones.save(deleted, file)
    }
}

public enum Snippets {
    static func words(_ s: String) -> [String] {
        s.lowercased().replacingOccurrences(of: "e-mail", with: "email").replacingOccurrences(of: "’", with: "'").split { !($0.isLetter || $0.isNumber || $0 == "'") }.map(String.init)
    }
    /// Puts each snippet's text where its phrase was said. `write` restyles the
    /// words around it; the snippet itself stays exactly as saved.
    public static func apply(_ list: [Snippet], to text: String, write: (String) -> String = { $0 }) -> String {
        let said = words(text)
        // The phrase on its own: only the saved text, with no period after it.
        if let s = list.first(where: { words($0.say) == said }) { return s.text }
        let live = list.filter { !words($0.say).isEmpty }.sorted { $0.say.count > $1.say.count }.prefix(500)
        guard !live.isEmpty else { return write(text) }
        // Each one is held by a character that no rule touches.
        var marked = text; var used: [Character: String] = [:]
        for (i, s) in live.enumerated() {
            let body = words(s.say).map { NSRegularExpression.escapedPattern(for: $0).replacingOccurrences(of: "'", with: "['’]") }.map { $0.hasPrefix("email") ? "e-?" + $0.dropFirst() : $0 }.joined(separator: "[\\s,.\\-]+")
            guard let re = try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}'’])" + body + "(?![\\p{L}\\p{N}]|['’]\\p{L})", options: .caseInsensitive), let u = UnicodeScalar(0xE000 + i) else { continue }
            let c = Character(u), next = re.stringByReplacingMatches(in: marked, range: NSRange(location: 0, length: (marked as NSString).length), withTemplate: String(c))
            if next != marked { used[c] = s.text; marked = next }
        }
        guard !used.isEmpty else { return write(text) }
        var out = "", skip = false
        let styled = Array(write(marked))
        for (i, c) in styled.enumerated() {
            if skip { skip = false; if c == "." { continue } }
            guard let t = used[c] else { out.append(c); continue }
            out += t
            // "Best,\nSam" and "See you!" don't need another period.
            skip = t.contains("\n") || t.last.map { ".!?".contains($0) } == true
            if skip, i + 1 < styled.count, styled[i + 1] != "." { skip = false }
        }
        return out
    }
}
