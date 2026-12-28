import Foundation

/// What the person typed for one style, plus the short words they switched on or off.
public struct Training: Codable, Equatable, Sendable {
    public var samples: [String]
    public var added: [String]
    public var removed: [String]
    public init(samples: [String] = [], added: [String] = [], removed: [String] = []) { self.samples = samples; self.added = added; self.removed = removed }
    /// Enough to learn from.
    public var isEnough: Bool { samples.joined(separator: " ").split(whereSeparator: \.isWhitespace).count >= 12 }

    public func style(_ kind: StyleKind) -> Style {
        var s = Style.learn(kind, from: samples)
        for a in removed { s.short = s.short.filter { $0.value != a } }
        for a in added where Style.long(a) != a { s.short[Style.long(a)] = a }
        return s
    }
}
public struct BlindResult: Codable, Equatable, Sendable {
    public var date: Date, right: Int, total: Int
    public init(date: Date, right: Int, total: Int) { self.date = date; self.right = right; self.total = total }
    public var passed: Bool { right * 10 >= total * 8 }
}

/// Everything about the person's styles, in one JSON file.
public final class StyleBook {
    private struct Saved: Codable { var training: [String: Training] = [:]; var test: BlindResult?; var changed: [String: Date]? }
    private var saved = Saved()
    private let file: URL
    public init(file: URL) {
        self.file = file
        guard let data = try? Data(contentsOf: file) else { return }
        if let s = try? JSONDecoder().decode(Saved.self, from: data) { saved = s }
        else { try? FileManager.default.moveItem(at: file, to: file.appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970))")) }
    }
    public subscript(_ k: StyleKind) -> Training? {
        get { saved.training[k.rawValue] }
        // A changed style makes the old score meaningless.
        set { set(k, newValue, now: Date()) }
    }
    public func set(_ k: StyleKind, _ t: Training?, now: Date) {
        guard saved.training[k.rawValue] != t else { return }
        saved.training[k.rawValue] = t; saved.changed = (saved.changed ?? [:]).merging([k.rawValue: now]) { $1 }; saved.test = nil; save()
    }
    /// For syncing. A style from before syncing existed counts as very old.
    var entries: [String: StyleEntry] {
        let dates = saved.changed ?? [:]
        return Dictionary(uniqueKeysWithValues: Set(saved.training.keys).union(dates.keys).map { ($0, StyleEntry(training: saved.training[$0], changed: dates[$0] ?? Date(timeIntervalSinceReferenceDate: 0))) })
    }
    /// Takes over a merged state. True if a style changed.
    @discardableResult public func take(_ s: SyncState) -> Bool {
        guard s.styles != entries else { return false }
        let new = s.styles.compactMapValues(\.training)
        let changed = new != saved.training
        saved.training = new; saved.changed = s.styles.mapValues(\.changed)
        if changed { saved.test = nil }
        save(); return changed
    }
    public var test: BlindResult? { get { saved.test } set { saved.test = newValue; save() } }
    private func save() {
        Files.save(saved, to: file)
    }
}

/// Ten messages, each written three ways: once in the person's own style and
/// twice in made-up people's. They pick the one that sounds like them.
public struct BlindTest: Sendable {
    public struct Round: Sendable, Equatable { public let kind: StyleKind, said: String, options: [String], mine: Int }
    public let rounds: [Round]
    public private(set) var picks: [Int?] = []
    public var current: Round? { picks.count < rounds.count ? rounds[picks.count] : nil }
    public var right: Int { zip(rounds, picks).filter { $0.0.mine == $0.1 }.count }
    public mutating func pick(_ i: Int?) { if picks.count < rounds.count { picks.append(i) } }

    public init(_ styles: [StyleKind: Style], keep: [String] = [], using g: inout some RandomNumberGenerator) {
        var out: [Round] = []
        for (kind, said) in Self.messages {
            guard let mine = styles[kind] else { continue }
            let me = mine.apply(to: said, keep: keep)
            var others: [String] = []
            for o in Self.others(kind, name: mine.signOff.flatMap(Self.name)).shuffled(using: &g) where others.count < 2 {
                let t = o.apply(to: said, keep: keep)
                // Two that nearly match can't be told apart by anyone.
                if ([me] + others).allSatisfy({ Self.differences($0, t) >= 2 }) { others.append(t) }
            }
            guard others.count == 2 else { continue }
            let all = ([me] + others).shuffled(using: &g)
            out.append(Round(kind: kind, said: said, options: all, mine: all.firstIndex(of: me)!))
        }
        rounds = Array(out.shuffled(using: &g).prefix(10))
    }

    static func differences(_ a: String, _ b: String) -> Int {
        func words(_ s: String) -> [String] { s.replacingOccurrences(of: "\n", with: " ⏎ ").components(separatedBy: " ") }
        return words(a).difference(from: words(b)).insertions.count
    }
    private static func name(_ signOff: String) -> String? { let l = signOff.components(separatedBy: "\n"); return l.count > 1 ? l.last : nil }

    /// Made-up writers. Emails get the person's own name, so it gives nothing away.
    static func others(_ kind: StyleKind, name: String?) -> [Style] {
        let end = name.map { "\n" + $0 } ?? ""
        func make(_ f: (inout Style) -> Void) -> Style { var s = Style(); f(&s); return s }
        switch kind {
        case .casual: return [
            make { _ in },
            make { $0.finalPeriod = false; $0.friendly = true; $0.commas = false },
            make { $0.lowercase = true; $0.lowercaseNames = true; $0.lowercaseI = true; $0.finalPeriod = false; $0.between = .line },
            make { $0.lowercase = true; $0.lowercaseNames = true; $0.lowercaseI = true; $0.finalPeriod = false; $0.apostrophes = false; $0.short = ["you": "u", "your": "ur", "because": "bc", "tomorrow": "tmrw", "please": "pls", "are": "r"] },
            make { $0.finalPeriod = false; $0.apostrophes = false; $0.short = ["because": "cuz", "you": "u", "tonight": "tn", "probably": "prob"] },
            make { $0.lowercase = true; $0.lowercaseI = true; $0.commas = false; $0.between = .nothing; $0.finalPeriod = false; $0.short = ["going to": "gonna", "because": "cause"] },
        ]
        case .work: return [
            make { $0.greeting = "Hi"; $0.greetingEnd = "!"; $0.friendly = true; $0.polite = true },
            make { $0.greeting = "Hello"; $0.greetingLines = true; $0.plainWords = true; $0.fullForms = true; $0.polite = true },
            make { $0.greeting = ""; $0.greetingEnd = " -"; $0.plainWords = true },
            make { $0.lowercase = true; $0.lowercaseI = true; $0.finalPeriod = false },
            make { $0.greeting = "Hey"; $0.greetingEnd = "!"; $0.finalPeriod = false; $0.commas = false; $0.short = ["because": "bc", "tomorrow": "tmrw"] },
        ]
        case .email: return [
            make { $0.greeting = "Dear"; $0.greetingLines = true; $0.fullForms = true; $0.plainWords = true; $0.plainAnswers = true; $0.polite = true; $0.signOff = "Kind regards," + end },
            make { $0.greeting = "Hi"; $0.greetingEnd = "!"; $0.greetingLines = true; $0.friendly = true; $0.signOff = "Thanks so much!" + end },
            make { $0.greeting = ""; $0.greetingEnd = ","; $0.greetingLines = true; $0.signOff = "Best," + end },
            make { $0.greeting = "Hello"; $0.greetingLines = true; $0.plainWords = true; $0.polite = true; $0.signOff = "Sincerely," + end },
            make { $0.greeting = "Good morning"; $0.greetingLines = true; $0.fullForms = true; $0.plainWords = true; $0.signOff = "Regards," + end },
        ]
        }
    }
    static let messages: [(StyleKind, String)] = [
        (.casual, "Yeah, I'm gonna be there tomorrow. You don't have to bring anything."),
        (.casual, "I can't find your jacket. Did you leave it in the car because it was hot?"),
        (.casual, "I'm probably not going tonight, I'm so tired. Tell Jordan I said hi."),
        (.casual, "Please don't forget the charger. My phone's gonna die because I didn't charge it."),
        (.casual, "That movie was so good. You should watch it with your brother tomorrow."),
        (.work, "Hey Priya, can you send me the slides? I'm gonna finish the report tomorrow because the client moved the meeting."),
        (.work, "Hey Marcus, I'm running late because of traffic. Can you start without me? I'll be there by ten."),
        (.work, "Hey Nina, I fixed the error on page four. Can you check it tomorrow? I don't want to miss anything."),
        (.email, "Hi Professor Chen, I'm gonna miss class on Monday because I have a dentist appointment. Can you tell me what I should read?"),
        (.email, "Hi Laura, I got the package today, but one of the plates is broken. Can you send a new one? I don't need a refund."),
        (.email, "Hi David, it's great to hear from you. I'm free on Tuesday after two. Can we meet at the library?"),
    ]
}
