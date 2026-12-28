import Foundation
import NaturalLanguage

/// Turns what was said into what was meant: no "um", no stutters, only the
/// final version after "no, wait", and spoken lists on numbered lines.
///
/// Plain rules do everything predictable. A language model sees only the
/// sentences where the speaker seems to change their mind, and its edit is used
/// only if `Safety` agrees. Otherwise the speaker's own words stay.
public enum Cleanup {
    public struct Edit: Sendable, Equatable { public var said, wrote: String; public var refused: String? }
    public struct Result: Sendable { public var text: String; public var edits: [Edit] = [] }

    /// `model` is nil when there is none; the rules still run.
    public static func run(_ text: String, model: (@Sendable (String) async throws -> String)?) async -> Result {
        let parts = split(Spoken.format(Fillers.remove(from: text)))
        guard let model, parts.contains(where: \.changesMind) else { return Result(text: SpokenList.format(parts.map(\.text).joined(separator: " "))) }
        var out = parts.map(\.text), edits: [(Int, Edit)] = []
        await withTaskGroup(of: (Int, Edit).self) { g in
            for (i, p) in parts.enumerated() where p.changesMind {
                g.addTask {
                    do {
                        let again = secondTry(p.text)
                        // Said in one breath: ask about that first, or "Can you ask" gets lost.
                        if let again, again.before.isEmpty {
                            let e = try await ask(again.said, model)
                            if e.refused == nil { return (i, Edit(said: p.text, wrote: e.wrote)) }
                        }
                        let first = try await ask(p.text, model)
                        guard first.refused != nil, let again, !again.before.isEmpty else { return (i, first) }
                        var e = try await ask(again.said, model)
                        guard e.refused == nil else { return (i, first) }
                        if again.lowered, let f = e.wrote.first { e.wrote = f.lowercased() + e.wrote.dropFirst() }
                        return (i, Edit(said: p.text, wrote: again.before + e.wrote))
                    } catch { return (i, Edit(said: p.text, wrote: "", refused: "model: \(error)")) }
                }
            }
            for await e in g { edits.append(e); if e.1.refused == nil { out[e.0] = tidy(e.1.wrote, said: e.1.said) } }
        }
        return Result(text: SpokenList.format(out.joined(separator: " ")), edits: edits.sorted { $0.0 < $1.0 }.map(\.1))
    }

    private static func ask(_ said: String, _ model: @Sendable (String) async throws -> String) async throws -> Edit {
        let w = try await model(said).trimmingCharacters(in: .whitespacesAndNewlines)
        return Edit(said: said, wrote: w, refused: Safety.objection(said: said, wrote: w))
    }
    /// A clearer version to ask about when the first edit was refused.
    static func secondTry(_ text: String) -> (before: String, said: String, lowered: Bool)? {
        // "Ask Aiden? No. Ask Liam if he's in." was one breath: "Ask Aiden, no, ask Liam if he's in?"
        if let r = text.range(of: "[.?!] (No|Wait|Sorry)[.,] (?=\\p{L})", options: .regularExpression), repeats(text[..<r.lowerBound], text[r.upperBound...]) {
            let word = text[r].filter(\.isLetter).lowercased(), rest = text[r.upperBound...]
            var said = text[..<r.lowerBound] + ", \(word), " + rest.prefix(1).lowercased() + rest.dropFirst()
            if text[r].first == "?", said.last == "." { said.removeLast(); said += "?" }
            return ("", String(said), false)
        }
        // A long sentence: only the clause with the correction in it.
        guard let cue = text.range(of: inside, options: [.regularExpression, .caseInsensitive]),
              let comma = text[..<cue.lowerBound].range(of: ", ", options: .backwards),
              text[comma.upperBound..<cue.lowerBound].split(separator: " ").count >= 4, let f = text[comma.upperBound...].first else { return nil }
        return (String(text[..<comma.upperBound]), f.uppercased() + text[comma.upperBound...].dropFirst(), f.isLowercase)
    }

    /// In "Chris, I mean Craig, that…" both commas belong to the correction, so the second one goes too.
    static func tidy(_ wrote: String, said: String) -> String {
        guard let re = try? NSRegularExpression(pattern: ", +(?:(?:no|wait|sorry|actually|i mean|or rather|or no)[, ]+)+((?:[^ ,.?!]+ ){0,3}[^ ,.?!]+), +(?!so\\b|but\\b|and\\b|or\\b|which|who|because|please|then\\b)([^ ]+)", options: .caseInsensitive) else { return wrote }
        var t = wrote; let ns = said as NSString
        for m in re.matches(in: said, range: NSRange(location: 0, length: ns.length)) {
            let new = ns.substring(with: m.range(at: 1)), next = ns.substring(with: m.range(at: 2))
            t = t.replacingOccurrences(of: "\(new), \(next)", with: "\(new) \(next)")
        }
        return t
    }

    // MARK: Finding changes of mind

    struct Part: Equatable { var text: String; var changesMind: Bool }

    /// Groups each change of mind with the sentence it corrects, so the model
    /// sees enough to fix it and nothing it could damage.
    static func split(_ text: String) -> [Part] {
        var parts: [Part] = [], joinNext = false
        for s in sentences(text) {
            let opens = has("^((hmm|oh|well|and|but|yeah)[, ]+)*(no|nope|wait|sorry|actually|i mean|never ?mind|scratch that|strike that|or rather|make (that|it))\\b", s) && !has(notCues, s) && !has(newThought, s)
            if opens, var last = parts.popLast() { last.text += " " + s; last.changesMind = true; parts.append(last); joinNext = true }
            else if joinNext, has("^(yeah|yes|yep)[, ]", s) || repeats(parts[parts.count - 1].text, s) { parts[parts.count - 1].text += " " + s }
            else { parts.append(Part(text: s, changesMind: has(inside, s))); joinNext = parts.last!.changesMind }
        }
        return parts
    }
    /// "Ask Aiden? No." then "Ask Liam…": the same sentence, started again.
    private static func repeats(_ before: String, _ next: String) -> Bool {
        guard let r = before.range(of: "[.?!] (No|Wait|Sorry)\\.$", options: .regularExpression) else { return false }
        return repeats(before[..<r.lowerBound], next[...])
    }
    private static func repeats(_ before: Substring, _ next: Substring) -> Bool {
        guard let w = next.split(whereSeparator: { !$0.isLetter }).first?.lowercased(), w.count > 2 else { return false }
        return before.lowercased().split(whereSeparator: { !$0.isLetter }).contains { $0 == w }
    }
    /// "Wait, what happened?" and "Oh wait, I'm off then" add something; they don't take anything back.
    private static let newThought = "^((hmm|oh|well|and|but|yeah)[, ]+)*(wait|sorry|actually)[, ]+(i'm|i am|i've|i have|i can't|that's|there's|don't|do|did|does|is|are|was|were|what|when|where|who|why|how|can|could|would|should|will)\\b"
    private static let notCues = "^(no|wait|sorry|actually)[, ]*(way|one|idea|problem|worries|doubt|cap|need|matter|for|about|until|till|seriously|really|honestly|literally|joke|kidding)\\b"
    private static let inside = "(,|[.?!…]| -+| —) *(oh |well |or |and |but |um )*((no|nope)(?! (way|one|idea|problem|worries|doubt|cap|need|matter|longer|more|less)|,? (seriously|really|honestly|literally|joke|kidding))|wait|sorry|actually|i mean|never ?mind|scratch that|strike that|rather|make (that|it))\\b|\\b(scratch that|strike that|no wait|wait no|or rather|actually make)\\b"

    static func sentences(_ text: String) -> [String] {
        var out: [String] = [], now = ""
        for w in text.split(separator: " ", omittingEmptySubsequences: true) {
            now += (now.isEmpty ? "" : " ") + w
            if let l = w.last, ".?!".contains(l), !has("^(dr|mr|mrs|ms|st|vs|etc|jr|sr|[a-z]\\.[a-z])\\.$", String(w)) { out.append(now); now = "" }
        }
        if !now.isEmpty { out.append(now) }
        return out
    }
    static func has(_ p: String, _ s: String) -> Bool { s.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }
}

/// "Um", "uh", "you know" and stutters, removed without a model.
enum Fillers {
    static func remove(from text: String) -> String {
        var t = text
        // "From, um, from history": the word was said again after the pause.
        t = t.replacingOccurrences(of: "(?<![\\p{L}\\p{N}'’-])((?!(?:[Nn]o|[Yy]es|[Yy]eah|[Vv]ery|[Ss]o|[Rr]eally)\\b)[\\p{L}'’]+(?: [\\p{L}'’]+)?)(?:,|\\.\\.\\.|…)? (?:[Uu]+m+|[Uu]+h+m*|[Ee]rm?),? \\1(?![\\p{L}\\p{N}'’-])", with: "$1", options: .regularExpression)
        // Lowercase only after the first letter, so "the ER" and "UM" stay. "Uh-oh" and "uh-huh" stay too.
        while let r = t.range(of: "(?<![\\p{L}\\p{N}'’-])([Uu]+m+|[Uu]+h+m*|[Ee]r|[Ee]rm)(?![\\p{L}\\p{N}'’-])", options: .regularExpression) { t = cut(r, from: t) }
        for p in ["(?<=, )[Yy]ou know(?=,)", "(?<=, )like(?=,)"] { while let r = t.range(of: p, options: .regularExpression) { t = cut(r, from: t) } }
        // One word said twice, then two or three words said twice.
        for p in ["\\b(i|we|he|she|they|it|the|a|an|to|and|of|my|your|our|but|if|can|was|for|with|i'm|it's|that's|he's|she's|we're|they're)(?:,? \\1)+(?!['’\\p{L}])",
                  "\\b((?:i|we|you|he|she|they|it|can|if|the|i'm|it's|that's|we're)(?: [\\p{L}'’]+){1,2}),? \\1(?!['’\\p{L}])"] {
            t = t.replacingOccurrences(of: p, with: "$1", options: [.regularExpression, .caseInsensitive])
        }
        t = t.trimmingCharacters(in: .whitespaces)
        return t.contains(where: { $0.isLetter || $0.isNumber }) ? t : text
    }
    private static func cut(_ r: Range<String.Index>, from t: String) -> String {
        var before = String(t[..<r.lowerBound]), after = String(t[r.upperBound...])
        while before.last == " " { before.removeLast() }
        let starts = before.last.map { ".?!\n…".contains($0) } ?? true
        let commaAfter = after.first == ","
        if commaAfter || (starts && after.first == ".") { after.removeFirst() }
        while after.first == " " { after.removeFirst() }
        if starts { return before + (before.isEmpty || after.isEmpty ? "" : " ") + (after.first.map { $0.uppercased() + after.dropFirst() } ?? "") }
        let commaBefore = before.last == ","
        if commaBefore { before.removeLast() }
        guard let next = after.first else { return before }
        if ".?!,;:".contains(next) { return before + after }
        return before + (commaBefore || commaAfter ? needsComma(before, after) ? ", " : " " : " ") + after
    }
    /// "Yeah, uh, sure" keeps a comma; "can we, uh, meet" doesn't.
    private static func needsComma(_ before: String, _ after: String) -> Bool {
        let last = before.split(separator: " ").last.map(String.init) ?? ""
        if ["yeah", "yes", "no", "nah", "okay", "ok", "well", "hey", "hi", "oh", "right", "sure", "thanks", "yo", "bro", "dude", "one", "two", "three", "four", "five", "six", "first", "second", "third", "fourth", "fifth"].contains(last.lowercased()) { return true }
        let s = before + " " + after, tag = NLTagger(tagSchemes: [.lexicalClass]); tag.string = s
        let a = tag.tag(at: s.index(s.startIndex, offsetBy: max(before.count - 1, 0)), unit: .word, scheme: .lexicalClass).0
        let b = tag.tag(at: s.index(s.startIndex, offsetBy: before.count + 1), unit: .word, scheme: .lexicalClass).0
        return a == .noun && b != .preposition && b != .verb && b != .adverb
    }
}

/// "One, eggs. Two, milk." becomes numbered lines.
enum SpokenList {
    private static let cardinal = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
    private static let ordinal = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth"]

    static func format(_ text: String) -> String {
        for (family, loose) in [(cardinal, false), (ordinal, true)] { if let t = format(text, family, loose) { return t } }
        return text
    }
    private static func format(_ text: String, _ words: [String], _ loose: Bool) -> String? {
        var marks: [(Range<String.Index>)] = [], from = text.startIndex
        for (n, w) in words.enumerated() {
            // At the start of a sentence, and followed by a pause.
            let forms = loose ? "\(w)(?:ly)?( of all)?" : "(?:number )?(?:\(w)|\(n + 1))"
            guard let r = text.range(of: "(?<=^|[.:?!;\\n] |, |and )\(forms)[,.:] ", options: [.regularExpression, .caseInsensitive], range: from..<text.endIndex) else { break }
            marks.append(r); from = r.upperBound
        }
        guard marks.count >= 2 else { return nil }
        let intro = text[..<marks[0].lowerBound].trimmingCharacters(in: .whitespaces)
        if loose, marks.count < 3, !Cleanup.has("\\b(things|reasons|steps|agenda|list|plan|ways|points|items|tasks|questions|options|to-?dos?|to do)\\b", intro) { return nil }
        var items: [String] = [], rest = ""
        for (i, m) in marks.enumerated() {
            var item = String(text[m.upperBound..<(i + 1 < marks.count ? marks[i + 1].lowerBound : text.endIndex)])
            let s = Cleanup.sentences(item)
            if i + 1 == marks.count { item = s.first ?? ""; rest = s.dropFirst().joined(separator: " ") } else if s.count > 1 { return nil }
            item = item.replacingOccurrences(of: "[\\s,;.]*( and)?[\\s,;.]*$", with: "", options: .regularExpression)
            guard let f = item.first, item.split(separator: " ").count <= 20 else { return nil }
            items.append("\(i + 1). " + f.uppercased() + item.dropFirst())
        }
        let head = intro.isEmpty ? "" : intro.replacingOccurrences(of: "[.,;:]$", with: "", options: .regularExpression) + (intro.hasSuffix("?") || intro.hasSuffix("!") ? "\n" : ":\n")
        return head + items.joined(separator: "\n") + (rest.isEmpty ? "" : "\n\n" + rest)
    }
}

/// Decides whether a model's edit may be typed. An edit may only take words
/// away, and only around a change of mind.
public enum Safety {
    /// The reason to refuse the edit, or nil if it is fine.
    public static func objection(said: String, wrote: String) -> String? {
        let i = tokens(said), o = tokens(wrote)
        if o.isEmpty { return "empty" }
        let known = Set(i), new = o.filter { !known.contains($0) }
        if !new.isEmpty { return "added: " + new.prefix(4).joined(separator: " ") }
        if said.last == "?", wrote.last != "?" { return "lost the question" }
        if wrote.contains("?"), !said.contains("?") { return "made it a question" }
        if wrote.contains("\n") { return "added lines" }
        if Cleanup.has("(,|[.?!]) *(oh |well |or )*((no|nope|wait|sorry)[,. ]+(no|wait|sorry|actually|the|a|\\d)|scratch that|never ?mind|i mean |make that)", wrote) { return "correction left in" }
        // The same edit can be lined up in two ways when words repeat.
        let a = dropped(i, o, late: true)
        guard let a, a != lostOpening else { return a }
        return dropped(i, o, late: false) == nil ? nil : a
    }

    private static let cues: Set<String> = ["no", "nope", "wait", "sorry", "actually", "rather", "nevermind", "mean", "mind", "scratch", "strike", "make"]
    private static let lostOpening = "dropped the opening"
    private static let weak: Set<String> = ["actually", "mean", "sorry", "rather"]
    private static let empty: Set<String> = ["like", "you", "know", "hmm", "well", "um", "uh"]
    /// Little words that may go too, but only along with a correction.
    private static let small: Set<String> = ["yeah", "yes", "so", "oh", "okay", "and", "or", "but", "then", "never", "that", "i", "it", "its", "it's", "let's", "just", "was", "the", "a", "an", "to", "in", "on", "at", "of", "for", "i'm", "i'll", "i've", "we're", "we'll", "he's", "she's", "you're", "they're", "that's", "is", "are", "my"]

    private static func dropped(_ i: [String], _ o: [String], late: Bool) -> String? {
        let n = i.count, m = o.count
        var d = [[Int]](repeating: [Int](repeating: 0, count: m + 1), count: n + 1)
        for a in stride(from: n - 1, through: 0, by: -1) { for b in stride(from: m - 1, through: 0, by: -1) { d[a][b] = i[a] == o[b] ? d[a + 1][b + 1] + 1 : max(d[a + 1][b], d[a][b + 1]) } }
        var kept = [Bool](repeating: false, count: n), a = 0, b = 0
        while a < n, b < m {
            if late, d[a + 1][b] == d[a][b] { a += 1 }
            else if i[a] == o[b], d[a + 1][b + 1] + 1 == d[a][b] { kept[a] = true; a += 1; b += 1 }
            else if d[a + 1][b] == d[a][b] { a += 1 } else { b += 1 }
        }
        let moved = m - d[0][0]
        var runs: [[String]] = [], now: [String] = []
        for (k, w) in i.enumerated() { if kept[k] { if !now.isEmpty { runs.append(now); now = [] } } else { now.append(w) } }
        if !now.isEmpty { runs.append(now) }
        let real = runs.map { $0.filter { !empty.contains($0) } }.filter { !$0.isEmpty }
        guard !real.isEmpty else { return moved == 0 ? nil : "reordered" }
        guard real.contains(where: { !cues.isDisjoint(with: $0) }) else { return "dropped: " + real[0].prefix(5).joined(separator: " ") }
        // "No, wait for me" must not become "Wait for me".
        if moved == 0, real.allSatisfy({ $0.allSatisfy { cues.contains($0) || small.contains($0) } }) { return "nothing was corrected" }
        if moved > 3 { return "reordered" }
        for r in real {
            if let c = r.firstIndex(where: cues.contains) {
                // Losing the whole opening takes a clear "no" or "never mind", or a second try that repeats part of it.
                if !kept[0], r == real.first, weak.isSuperset(of: cues.intersection(r)) {
                    let again = Set(r[c...] + zip(i, kept).filter(\.1).map(\.0))
                    if !r[..<c].contains(where: { again.contains($0) && !small.contains($0) }) { return lostOpening }
                }
                if c > (r == real.first && !kept[0] ? 14 : 7) { return "dropped too much" }
                // "6:15, sorry, 6:50" must become 6:50, so words before the "sorry" go, not only the ones after.
                let content = { (w: String) in !cues.contains(w) && !small.contains(w) }
                if moved == 0, !r[..<c].contains(where: content), r[c...].contains(where: content) { return "kept the old version" }
            }
            else if !r.allSatisfy(small.contains), r.count > (moved > 0 ? moved + 1 : 0) { return "dropped: " + r.prefix(5).joined(separator: " ") }
        }
        return nil
    }

    // MARK: Words

    private static let units = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
    private static let tens = ["twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90]
    private static let ordinals = ["first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5, "sixth": 6, "seventh": 7, "eighth": 8, "ninth": 9, "tenth": 10]

    /// Words in lowercase and numbers by value, so "two thirty" equals "2:30".
    static func tokens(_ s: String) -> [String] {
        var t = s.lowercased().replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "p.m.", with: "pm").replacingOccurrences(of: "a.m.", with: "am").replacingOccurrences(of: "%", with: " percent")
        t = t.replacingOccurrences(of: "(?<=\\d),(?=\\d{3})", with: "", options: .regularExpression).replacingOccurrences(of: "\\$([\\d.]+)", with: "$1 dollars", options: .regularExpression)
        var out: [String] = [], tensOpen = false
        for w in t.components(separatedBy: CharacterSet.alphanumerics.union(.init(charactersIn: "'")).inverted).map({ $0.trimmingCharacters(in: .init(charactersIn: "'")) }) where !w.isEmpty {
            let stem = ["st", "nd", "rd", "th"].contains(w.suffix(2)) ? String(w.dropLast(2)) : w
            if let n = tens[w] { out.append("\(n)"); tensOpen = true; continue }
            if let n = units.firstIndex(of: w) ?? ordinals[w] {
                if tensOpen, (1...9).contains(n), let l = out.last.flatMap({ Int($0) }) { out[out.count - 1] = "\(l + n)" } else { out.append("\(n)") }
            } else { out.append(Int(stem) != nil ? stem : w) }
            tensOpen = false
        }
        return out
    }
}
