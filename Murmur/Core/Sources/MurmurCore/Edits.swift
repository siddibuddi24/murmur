import Foundation
import NaturalLanguage

/// Command mode: "make this shorter" said over selected text.
public enum Edits {
    public enum Problem: String, Error, Sendable { case empty, same, invented, lost, offTopic }
    /// About what the on-device model can read and write in one go.
    public static let longest = 4000

    private static func has(_ p: String, _ s: String) -> Bool { s.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }
    private static let shorter = "\\b(shorter|shorten|fewer words|more concise|concise|trim|condense|cut (?:it|this) down|tighten|briefer|brief)\\b"
    private static let summary = "\\b(summari[sz]e|summary|sum (?:it|this) up|key points|main points|tl;?dr)\\b"
    private static let removes = "\\b(remove|delete|take out|drop|get rid|cut|without|change|replace|swap|instead)\\b"
    private static let writes = "\\b(answer|reply|respond|response|write|draft|add|longer|expand|continue|finish|more detail)\\b"
    private static let translates = "\\b(translate|translation|in(?:to)? (?:spanish|french|german|italian|portuguese|hindi|telugu|tamil|chinese|mandarin|japanese|korean|arabic|russian|dutch|english|polish|turkish|vietnamese|swedish|urdu|bengali|punjabi|gujarati|marathi))\\b"

    /// Edits that need no model. Exact every time.
    public static func direct(_ instruction: String, _ text: String, style: (StyleKind) -> Style?, keep: [String] = []) -> String? {
        let i = instruction.lowercased()
        guard i.split(separator: " ").count <= 10 else { return nil }
        // "Fix the lowercase i" is about part of the text, not all of it.
        let part = has("\\b(not|remove|without|fix|correct|proper\\w*|first|words?|letters?|start|names?)\\b", i)
        if has("\\b(all caps|upper ?case|all capitals|in caps)\\b", i), !part { return text.uppercased() }
        if has("\\b(no capitals|no caps)\\b", i) || (has("\\blower ?case\\b", i) && !part) { return text.lowercased() }
        if has("\\btitle case\\b", i) { return text.capitalized }
        // "My casual style" is the one the user taught.
        if has("\\bmy (?:own )?(?:casual|work|email|text|texting) (?:style|voice|way)\\b", i) || has("\\b(?:how|way|like) i (?:text|write|email)\\b", i) {
            let k: StyleKind = has("\\bwork\\b", i) ? .work : has("\\bemails?\\b", i) ? .email : .casual
            if let s = style(k) { return s.apply(to: text, keep: keep) }
        }
        return nil
    }

    /// Says what a short request means, so the model really does it.
    public static func spelledOut(_ instruction: String, again: Bool = false) -> String {
        var i = instruction.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".,")))
        if let r = i.range(of: "^(?:hey |okay |ok |um |uh |so )*(?:can|could|would|will) you (?:please )?|^please |,? please$", options: [.regularExpression, .caseInsensitive]) { i.removeSubrange(r) }
        i = i.prefix(1).uppercased() + i.dropFirst()
        if again {
            // Asking the same way would only give the same answer.
            if has(shorter, i) || has(summary, i) { return "Say the same thing in one short sentence, from the same person to the same person. Keep the numbers and dates." }
            if has("\\b(harsh|rude|mean|angry|nicer|kinder|friendl\\w+|gentler|softer)\\b", i) { return "Rewrite this as a kind person would say it. Keep who did what, and every number." }
        }
        var how: [String] = []
        if has(summary, i) { how.append("Give only the most important point or points, in far fewer words than the text.") }
        else if has(shorter, i) { how.append("Use about half as many words. Drop small talk and filler. Keep who, when, numbers and any question.") }
        if has("\\b(casual|informal|relaxed|chill)\\b", i) { how.append("Rewrite it the way you would text a friend: simple words, contractions, no formal phrases.") }
        if has("\\b(friendl\\w+|warmer|nicer|kinder|less harsh|softer|gentler|less rude|less mean|less angry)\\b", i) { how.append("Replace harsh or cold wording with kind wording, but keep every point.") }
        if has("\\b(swear\\w*|curse|cursing|profanity|bad words|cuss\\w*)\\b", i) { how.append("Delete every swear word, or use a clean word in its place.") }
        if has("\\b(formal|professional|business)\\b", i), !has("less (?:formal|professional)", i) { how.append("Use complete sentences and polite, standard English. No slang.") }
        if has("\\b(confident|assertive|stronger|direct)\\b", i) { how.append("Remove hedging such as I think, maybe, possibly and if that's okay.") }
        if has("\\b(simpl\\w+|easier|plain)\\b", i) { how.append("Use short, everyday words.") }
        if again { how.append("The result must be different from the text and must still be about the same thing.") }
        return ([i + "."] + how).joined(separator: " ")
    }

    /// Small talk and padding that can go from any message without losing anything.
    private static let padding: [(String, String)] = [
        ("(?<=^|[.!?,\\n] )(?:I )?hope (?:you(?:'re| are|r|’re)?|this|all|everything|things)\\b[^.!?\\n]*[.!] ?", ""),
        ("\\bI(?: just|'m just| am just)? ?(?:wanted|want|writing|am writing|'m writing) to (?:quickly )?(?:(?:reach out|follow up|touch base|check in|write)(?: to you)? (?:and|to) )?(?:let you know|tell you|say|inform you) that ", ""),
        ("\\bI(?: was)? just (?=want|wonder)", "I "), ("\\bI was wondering if you (could|would|can)\\b", "$1 you"),
        ("\\b(?:quickly )?(?:reach out|follow up|touch base|check in) and (?=check|see|ask|find)", ""),
        ("\\bdue to the fact that\\b", "because"), ("\\bat this point in time\\b", "now"), ("\\bin the event that\\b", "if"), ("\\bin order to\\b", "to"), ("\\bwhether or not\\b", "whether"),
        ("(?:^|(?<=[.!?] ))(?:so )?basically,? (?:what happened is (?:that )?)?", ""),
    ]
    static func trimmed(_ s: String) -> String {
        var t = s
        for (p, r) in padding { t = t.replacingOccurrences(of: p, with: r, options: [.regularExpression, .caseInsensitive]) }
        guard t != s else { return s }
        // Cutting the start of a sentence leaves a small letter behind.
        if let re = try? NSRegularExpression(pattern: "(?:^|[.!?] )(\\p{Ll})"), s.first?.isUppercase == true {
            let whole = t as NSString; let out = NSMutableString(string: t)
            for m in re.matches(in: t, range: NSRange(location: 0, length: whole.length)) { let r = m.range(at: 1); out.replaceCharacters(in: r, with: whole.substring(with: r).uppercased()) }
            t = out as String
        }
        return t
    }

    /// Takes off "Sure, here's the shorter version:" and quotes the text didn't have.
    public static func tidied(_ s: String, from old: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if let r = t.range(of: "^(?:sure|certainly|of course|okay|here(?:'s| is| are))[^\\n]{0,90}:\\s*\\n+", options: [.regularExpression, .caseInsensitive]) { t.removeSubrange(r) }
        if t.hasPrefix("Text: ") { t.removeFirst(6) }
        for (a, b) in [("\"", "\""), ("“", "”")] where t.count > 2 && t.hasPrefix(a) && t.hasSuffix(b) && !old.hasPrefix(a) { t = String(t.dropFirst().dropLast()) }
        // Keep the space around the selection, so neighbours don't touch.
        let lead = old.prefix { $0.isWhitespace }, trail = String(old.reversed().prefix { $0.isWhitespace }.reversed())
        return t.isEmpty ? "" : lead + t + trail
    }

    /// Why an edit shouldn't replace the text, or nil when it is fine.
    public static func problem(_ instruction: String, old: String, new: String, anyShorter: Bool = false) -> Problem? {
        let a = words(old), b = words(new)
        guard !b.isEmpty else { return .empty }
        if new.trimmingCharacters(in: .whitespacesAndNewlines) == old.trimmingCharacters(in: .whitespacesAndNewlines) { return .same }
        let isShorter = has(shorter, instruction), isSummary = has(summary, instruction)
        if isShorter || isSummary, a.count >= 10, anyShorter ? b.count >= a.count : b.count * 10 > a.count * 9 { return .same }
        if new.contains("["), !old.contains("[") { return .invented }
        if has(translates, instruction) { return nil }
        let known = Set(a + words(instruction)), free = has(writes, instruction)
        // Numbers may not appear from nowhere, nor quietly vanish.
        let given = numbers(old).union(numbers(instruction)), now = numbers(new)
        if !free, !now.subtracting(given).isEmpty { return .invented }
        if !isShorter, !isSummary, !has(removes, instruction), !free, !numbers(old, digitsOnly: true).subtracting(now).isEmpty { return .lost }
        // A lost question usually means the model answered it.
        if !free, !isSummary, old.contains("?"), !new.contains("?"), !has(removes, instruction), !has("\\b(statement|sentence)\\b", instruction) { return .lost }
        if !free {
            // Capitalized inside a sentence and never mentioned: a made-up name.
            for w in inner(new) {
                if !known.contains(where: { near($0, w) || typo($0, w) }), !["i'm", "i'll", "i've", "i'd", "english", "internet", "mr", "mrs", "ms", "dr"].contains(w) { return .invented }
            }
            // The first word of a sentence is always capitalized, so ask whether it is a name.
            for w in names(new) where !known.contains(where: { near($0, w) || typo($0, w) }) { return .invented }
            // Most of a rewrite's bigger words should come from the text.
            let big = b.filter { $0.count >= 4 && !common.contains($0) }
            if big.count >= 3, big.filter({ w in known.contains { near($0, w) } }).count * 4 < big.count { return .offTopic }
        }
        if !free, swappedPeople(a, b), !has("\\b(change|replace|swap|person|perspective)\\b", instruction) { return .invented }
        if !free, b.count > max(30, a.count * 3) { return .invented }
        return nil
    }
    /// Names that turned up in the model's own examples.
    private static let borrowed: Set<String> = ["tara", "dana", "priya"]
    private static func names(_ s: String) -> [String] {
        let tagger = NLTagger(tagSchemes: [.nameType]); tagger.string = s
        var found = words(s).filter { borrowed.contains($0) }
        tagger.enumerateTags(in: s.startIndex..<s.endIndex, unit: .word, scheme: .nameType, options: [.omitWhitespace, .omitPunctuation]) { tag, r in
            if tag == .personalName || tag == .placeName, s[r].first?.isUppercase == true { found += words(String(s[r])) }
            return true
        }
        return found
    }
    /// Capitalized words that don't start a sentence, lowercased.
    private static func inner(_ s: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: "(?<=[\\p{Ll},;] )\\p{Lu}[\\p{L}'’]+") else { return [] }
        let s = s.replacingOccurrences(of: "(?<=\\p{L})-(?=\\p{L})", with: "", options: .regularExpression)
        return re.matches(in: s, range: NSRange(location: 0, length: (s as NSString).length)).map { (s as NSString).substring(with: $0.range).lowercased() }
    }
    /// "You forgot" turned into "I forgot": who did it changed.
    private static func swappedPeople(_ a: [String], _ b: [String]) -> Bool {
        let who: Set<String> = ["i", "you", "he", "she", "we", "they"], small: Set<String> = ["am", "are", "is", "was", "were", "can", "could", "will", "would", "have", "has", "had", "do", "did", "does", "to", "should", "may", "might", "really", "just", "also", "please"]
        func pairs(_ w: [String]) -> [(String, String)] { zip(w, w.dropFirst()).filter { who.contains($0) && !small.contains($1) && $1.count > 2 } }
        let before = pairs(a)
        return pairs(b).contains { n in before.contains { $0.1 == n.1 && $0.0 != n.0 } && !before.contains { $0 == n } }
    }
    private static let common: Set<String> = ["that", "this", "with", "have", "will", "would", "could", "please", "they", "them", "your", "from", "also", "very", "just", "about", "there", "their", "been", "were", "what", "when"]
    /// "wensday" and "wednesday": at most two letters apart.
    private static func typo(_ a: String, _ b: String) -> Bool {
        let a = Array(a), b = Array(b)
        guard min(a.count, b.count) >= 5, abs(a.count - b.count) <= 2, a[0] == b[0] else { return false }
        var row = Array(0...b.count)
        for i in 1...a.count {
            var corner = row[0]; row[0] = i
            for j in 1...b.count { let up = row[j]; row[j] = min(up + 1, row[j - 1] + 1, corner + (a[i - 1] == b[j - 1] ? 0 : 1)); corner = up }
        }
        return row[b.count] <= 2
    }
    private static func near(_ a: String, _ b: String) -> Bool { a == b || (min(a.count, b.count) >= 4 && a.prefix(4) == b.prefix(4)) }
    private static func words(_ s: String) -> [String] { s.lowercased().replacingOccurrences(of: "(?<=\\p{L})-(?=\\p{L})", with: "", options: .regularExpression).replacingOccurrences(of: "’", with: "'").split { !($0.isLetter || $0.isNumber || $0 == "'") }.map(String.init) }
    private static let spelled = ["one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9", "ten": "10", "eleven": "11", "twelve": "12", "fifteen": "15", "twenty": "20", "thirty": "30", "first": "1", "second": "2", "third": "3", "noon": "12", "half": "30"]
    private static func numbers(_ s: String, digitsOnly: Bool = false) -> Set<String> {
        // "1. " at the start of a line only counts the list.
        let t = s.replacingOccurrences(of: "(?m)^\\s*\\d+[.)] ", with: "", options: .regularExpression)
            .replacingOccurrences(of: "(?i)\\b(?:b4|gr8|l8r|m8|2day|2nite|2morrow|h8)\\b", with: "", options: .regularExpression)
        var n = Set(t.split { !$0.isNumber }.map(String.init))
        if !digitsOnly { for w in words(t) { if let d = spelled[w] { n.insert(d) } } }
        return n
    }

    /// The whole edit: plain code when it can, else the model with one retry.
    public static func run(_ instruction: String, _ text: String, style: (StyleKind) -> Style?, keep: [String] = [], model: (@Sendable (String, String) async throws -> String)?) async throws -> String {
        if let d = direct(instruction, text, style: style, keep: keep) { if d == text { throw Problem.same }; return d }
        guard let model else { throw Problem.empty }
        var last = Problem.empty, missing = "", bitShorter: String?
        let short = has(shorter, instruction) ? trimmed(text) : text
        for again in [false, true] {
            let out = tidied(try await model(spelledOut(instruction, again: again) + missing, short), from: text)
            guard let p = problem(instruction, old: text, new: out) else { return out }
            last = p
            if p == .same, problem(instruction, old: text, new: out, anyShorter: true) == nil { bitShorter = bitShorter ?? out }
            let gone = numbers(text, digitsOnly: true).subtracting(numbers(out)).sorted()
            if p == .invented { missing = " Do not add any name, number or fact." }
            if p == .lost, !gone.isEmpty { missing = " The result must include " + gone.joined(separator: " and ") + "." }
        }
        if short != text, problem(instruction, old: text, new: short) == nil { return short }
        // A little shorter still beats nothing.
        if let bitShorter { return bitShorter }
        throw last
    }
}
