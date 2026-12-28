import Foundation

/// One dictionary entry.
public struct Word: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    /// How to spell it.
    public var write: String
    /// What gets written now and should always become `write`. Empty means
    /// the word only needs recognizing.
    public var heard: String
    public var added: Date
    public init(id: UUID = UUID(), write: String, heard: String = "", added: Date = Date()) {
        self.id = id; self.write = write; self.heard = heard; self.added = added
    }
}

/// The dictionary in one JSON file, newest first.
public final class WordList {
    public private(set) var words: [Word] = []
    /// What was deleted or replaced, and when.
    public private(set) var deleted: [UUID: Date]
    private let file: URL
    public init(file: URL) {
        self.file = file; deleted = Tombstones.read(file)
        guard let data = try? Data(contentsOf: file) else { return }
        if let saved = try? JSONDecoder().decode([Word].self, from: data) { words = saved }
        else { try? FileManager.default.moveItem(at: file, to: file.appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970))")) }
    }
    /// Adding the same "heard" (or the same plain word) again replaces the old entry.
    @discardableResult public func add(write: String, heard: String = "", now: Date = Date()) -> Word? {
        let w = Self.tidy(write); var h = Self.tidy(heard)
        guard !w.isEmpty, w.count <= 60, h.count <= 60 else { return nil }
        if h == w { h = "" }
        let word = Word(write: w, heard: h, added: now)
        for old in words where Self.key(old) == Self.key(word) { deleted[old.id] = now }
        words.removeAll { Self.key($0) == Self.key(word) }
        words.insert(word, at: 0); save(); return word
    }
    public func delete(_ id: UUID, now: Date = Date()) { words.removeAll { $0.id == id }; deleted[id] = now; save() }
    /// Takes over a merged state. True if the words changed.
    @discardableResult public func take(_ s: SyncState) -> Bool {
        let new = s.words != words
        guard new || s.deletedWords != deleted else { return false }
        words = s.words; deleted = s.deletedWords; save(); return new
    }

    /// Trims spaces and the punctuation a double-click or drag picks up.
    public static func tidy(_ s: String) -> String {
        let parts = s.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
        return parts.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ".,?!;:\"“”()[]{}"))
    }
    /// Two entries with the same key can't both be in the list.
    static func key(_ w: Word) -> String { w.heard.isEmpty ? "write " + w.write.lowercased() : "heard " + w.heard.lowercased() }
    private func save() {
        Files.save(words, to: file); Tombstones.save(deleted, file)
    }
}

public enum Rules {
    /// Swaps every "heard" for its "write", whole words only, in one pass so
    /// one rule never feeds another.
    public static func apply(_ words: [Word], to text: String) -> String {
        let rules = words.filter { !$0.heard.isEmpty }.sorted { $0.heard.count > $1.heard.count }
        guard !rules.isEmpty else { return text }
        let body = rules.map { r in
            "(" + r.heard.split(whereSeparator: { $0 == " " || $0 == "-" }).map { NSRegularExpression.escapedPattern(for: String($0)).replacingOccurrences(of: "'", with: "['’]").replacingOccurrences(of: "’", with: "['’]") }.joined(separator: "[\\s-]+") + ")"
        }.joined(separator: "|")
        guard let re = try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}]|[\\p{L}]['’])(?:\(body))(?![\\p{L}\\p{N}]|['’]\\p{L})", options: .caseInsensitive) else { return text }
        let ns = text as NSString; var out = "", at = 0
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            guard let i = rules.indices.first(where: { m.range(at: $0 + 1).location != NSNotFound }) else { continue }
            out += ns.substring(with: NSRange(location: at, length: m.range.location - at))
            let old = ns.substring(with: m.range)
            out += startsSentence(out) && old.first?.isUppercase == true ? capitalized(rules[i].write) : rules[i].write
            at = m.range.location + m.range.length
        }
        return out + ns.substring(from: at)
    }
    private static func startsSentence(_ before: String) -> Bool {
        guard let last = before.last(where: { !$0.isWhitespace && !"\"“'‘(".contains($0) }) else { return true }
        return ".?!".contains(last) || before.last?.isNewline == true
    }
    private static func capitalized(_ s: String) -> String {
        // "iPhone" keeps its own capitals.
        guard s == s.lowercased(), let f = s.first else { return s }
        return f.uppercased() + s.dropFirst()
    }
}

/// Everyday slang the speech model tends to mishear. Chosen by testing: words
/// it already hears ("sus", "no cap", "finna") are left out, because listening
/// for those turned "bus" into "sus".
public enum Slang {
    public struct Term: Sendable { public let text: String, soundsLike: [String], never: [String] }
    /// Listened for a second time, and used only when the sound fits.
    /// `never` lists ordinary words a term must not replace.
    public static let terms: [Term] = [
        .init(text: "lowkey", soundsLike: ["loki", "looky"], never: ["low", "locker"]),
        .init(text: "highkey", soundsLike: ["hi key"], never: ["high", "higher"]),
        .init(text: "bussin", soundsLike: [], never: ["bus", "buses"]),
        .init(text: "rizz", soundsLike: ["riz"], never: ["risk", "rise", "race", "is", "his"]),
        .init(text: "deadass", soundsLike: [], never: []),
        .init(text: "goated", soundsLike: [], never: ["goaded", "coated"]),
        .init(text: "delulu", soundsLike: [], never: []),
        .init(text: "glazing", soundsLike: [], never: []),
        .init(text: "skibidi", soundsLike: [], never: []),
    ]
    /// Always spelled the way people text them.
    public static let spellings: [Word] = [
        ("low key", "lowkey"), ("looky", "lowkey"), ("high key", "highkey"), ("hikey", "highkey"), ("dead ass", "deadass"), ("dead as serious", "deadass serious"), ("dead or serious", "deadass serious"), ("dead of serious", "deadass serious"), ("dead a serious", "deadass serious"),
        ("dead as not", "deadass not"), ("dead as going", "deadass going"), ("dead as gonna", "deadass gonna"), ("dead as so", "deadass so"), ("dead or so", "deadass so"), ("dead as tired", "deadass tired"), ("dead as hungry", "deadass hungry"), ("dead as broke", "deadass broke"), ("dead as thought", "deadass thought"), ("dead as forgot", "deadass forgot"), ("riz", "rizz"), ("brah", "bruh"), ("lowkey gasped", "lowkey gas"), ("looky gasped", "lowkey gas"), ("is goaded", "is goated"), ("so goaded", "so goated"),
    ].map { Word(write: $0.1, heard: $0.0) }

    /// Decides each swap the word spotter suggests. Sound alone turned "blazing
    /// hot" into "glazing hot", so a real word is only replaced when it is a
    /// known mishearing of the term.
    public static func allows(_ original: String, _ term: String, before: String, after: String, isRealWord: (String) -> Bool) -> Bool {
        let o = WordList.tidy(original).lowercased()
        if let t = terms.first(where: { $0.text == term.lowercased() }), t.soundsLike.contains(o) {
            // Loki the character: "Loki is…", "Loki and Thor", "watched Loki".
            guard o == "loki" else { return true }
            let next = after.lowercased().split(whereSeparator: { !$0.isLetter && $0 != "'" && $0 != "’" }).first.map(String.init) ?? ""
            let previous = before.lowercased().split(whereSeparator: { !$0.isLetter }).last.map(String.init) ?? ""
            return !next.isEmpty && !["is", "was", "and", "has", "season", "movie", "show", "from", "in", "with", "or", "did", "does", "will", "would", "said"].contains(next)
                && !["watch", "watched", "watching", "and", "called", "named", "like", "or", "with"].contains(previous)
        }
        return !o.split(whereSeparator: { $0 == " " || $0 == "-" }).allSatisfy { isRealWord(String($0)) }
    }

    /// A word put in place of "Loki" keeps its capital; only a sentence start should.
    public static func settle(_ text: String) -> String { Rules.apply(spellings + terms.map { Word(write: $0.text, heard: $0.text) }, to: text) }
}
