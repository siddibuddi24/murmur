import Foundation

public struct Dictation: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var date: Date
    public var app: String
    public var text: String
    /// False when there was no text box and it was copied instead.
    public var typed: Bool
    /// Time from letting go of the key to the text appearing.
    public var milliseconds: Int
    public var seconds: Double
    /// The exact words, when clean-up changed them.
    public var spoken: String?
    /// What was asked for, when this is an edit of selected text. `spoken` is the text before it.
    public var edit: String?
    /// The style it was written in.
    public var style: StyleKind?
    /// Set when the user marked it as wrong: what it should have said, or empty.
    public var wrong: String?

    public init(id: UUID = UUID(), date: Date = Date(), app: String, text: String, typed: Bool, milliseconds: Int, seconds: Double, spoken: String? = nil, edit: String? = nil, style: StyleKind? = nil) {
        self.id = id; self.date = date; self.app = app; self.text = text
        self.typed = typed; self.milliseconds = milliseconds; self.seconds = seconds; self.spoken = spoken; self.edit = edit; self.style = style
    }
}

public enum Retention: String, CaseIterable, Sendable {
    case week, forever, none
    public var title: String { switch self { case .week: "7 days"; case .forever: "Forever"; case .none: "Don’t keep" } }
}

extension [Dictation] {
    public func matching(_ query: String) -> [Dictation] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? self : filter { $0.text.localizedStandardContains(q) || $0.spoken?.localizedStandardContains(q) == true || $0.edit?.localizedStandardContains(q) == true || $0.app.localizedStandardContains(q) }
    }
}

/// Past dictations in one JSON file, newest first.
public final class History {
    public private(set) var items: [Dictation] = []
    /// Kept in memory even with "Don't keep", so paste-last still works.
    public private(set) var last: Dictation?
    public var retention: Retention { didSet { prune(); save() } }
    private let file: URL

    public init(file: URL, retention: Retention, now: Date = Date()) {
        self.file = file; self.retention = retention
        if let data = try? Data(contentsOf: file) {
            if let saved = try? JSONDecoder().decode([Dictation].self, from: data) { items = saved }
            else { try? FileManager.default.moveItem(at: file, to: file.appendingPathExtension("unreadable-\(Int(now.timeIntervalSince1970))")) }
        }
        last = items.first { $0.edit == nil }
        let before = items.count
        prune(now: now)
        if items.count != before { save() }
    }

    public func add(_ d: Dictation) {
        // "Paste last dictation" means words that were dictated.
        if d.edit == nil { last = d }
        guard retention != .none else { return }
        items.insert(d, at: 0); prune(now: d.date); save()
    }
    public func delete(_ id: UUID) { items.removeAll { $0.id == id }; if last?.id == id { last = items.first { $0.edit == nil } }; save() }
    /// `should` is what it should have said. Nil takes the mark away.
    public func mark(_ id: UUID, wrong should: String?) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].wrong = should?.trimmingCharacters(in: .whitespacesAndNewlines); prune(); save()
    }
    public func deleteAll() { items = []; last = nil; save() }

    private func prune(now: Date = Date()) {
        switch retention {
        case .forever: break
        case .none: items = []
        // Marked ones stay until they are looked at.
        case .week: items.removeAll { $0.wrong == nil && now.timeIntervalSince($0.date) > 7 * 86_400 }
        }
    }
    private func save() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
