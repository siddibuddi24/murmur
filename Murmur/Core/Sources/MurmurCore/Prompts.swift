import Foundation
import NaturalLanguage

/// Turns a rambled request into a clear prompt for an AI assistant.
///
/// The model sorts and rewords. Code then checks every line against what was
/// said: made-up lines go, and anything that got lost is put back.
public enum Prompts {
    public enum Problem: String, Error, Sendable { case empty, answered, invented, same }
    public static let longest = Edits.longest

    struct Draft: Equatable {
        var ask = "", context: [String] = [], needs: [String] = []
        var lines: [String] { [ask] + context + needs }
        var text: String {
            var s = ask
            if !context.isEmpty { s += "\n\nContext:\n" + context.map { "- " + $0 }.joined(separator: "\n") }
            if !needs.isEmpty { s += "\n\nRequirements:\n" + needs.map { "- " + $0 }.joined(separator: "\n") }
            return s
        }
    }

    public static func run(_ text: String, model: @Sendable (String) async throws -> String) async throws -> String {
        let (all, code) = split(text), said = plain(all)
        guard !Edits.words(said).isEmpty else { throw Problem.empty }
        var last = Problem.empty, hint = language(said), kept: Draft?
        for _ in 0..<2 {
            let out = try await model(said + hint)
            switch checked(out, said) {
            case .success(let d):
                // A name like "React" says what the whole request is about, so ask for it once more.
                let gone = Edits.inner(said).filter { w in !["i'm", "i'll", "i've", "i'd"].contains(w) && !d.text.lowercased().contains(w) }
                let idle = isFact(d.ask) && clauses(said).count > 1
                if kept != nil || (gone.isEmpty && !idle) { return try finish(d, code, text) }
                kept = d; hint = language(said) + "\n" + (idle ? "Start with a verb that says what the AI should do, like Give, Write, Help or Find." : "") + (gone.isEmpty ? "" : " Be sure to mention " + Set(gone).sorted().joined(separator: " and ") + ".")
            case .failure(let p): last = p; hint = language(said) + (p == .answered ? "\nDo not answer it. Only rewrite the request." : "\nUse only what is said here.")
            }
        }
        if let kept { return try finish(kept, code, text) }
        throw last
    }

    /// Left alone, the model turns every request into English.
    private static func language(_ s: String) -> String {
        guard Edits.words(s).count > 4, let l = NLLanguageRecognizer.dominantLanguage(for: s), l != .english, l != .undetermined, let name = Locale(identifier: "en").localizedString(forLanguageCode: l.rawValue) else { return "" }
        return "\nWrite the prompt in \(name), the language of the request."
    }
    /// "Can you quiz me" asks the AI, so it is just "quiz me".
    static func plain(_ s: String) -> String {
        s.replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "(?i)(^|[,.;!?\\n]\\s*|\\b(?:so|and|but|okay|ok|um|like|then)\\s+)(?:can|could|would|will) you (?:please )?", with: "$1", options: .regularExpression)
    }
    private static func finish(_ d: Draft, _ code: [String], _ old: String) throws -> String {
        let new = ([d.text] + code).joined(separator: "\n\n")
        if Edits.words(new) == Edits.words(old) { throw Problem.same }
        return new
    }

    /// Code between ``` marks is passed on exactly, never shown to the model.
    static func split(_ s: String) -> (String, [String]) {
        guard let re = try? NSRegularExpression(pattern: "```[\\s\\S]*?```") else { return (s, []) }
        let n = s as NSString, found = re.matches(in: s, range: NSRange(location: 0, length: n.length)).map { n.substring(with: $0.range) }
        let rest = found.reduce(s) { $0.replacingOccurrences(of: $1, with: " ") }
        return (rest.trimmingCharacters(in: .whitespacesAndNewlines), found)
    }

    // MARK: Checking

    static func checked(_ out: String, _ said: String) -> Result<Draft, Problem> {
        var d = parse(out)
        guard !d.ask.isEmpty else { return .failure(.empty) }
        if !has("\\b(you|your|you're)\\b", said) { d.ask = mine(d.ask); d.context = d.context.map(mine); d.needs = d.needs.map(mine) }
        d.context = d.context.map { ours($0, said) }; d.needs = d.needs.map { ours($0, said) }
        // "How do I tell him" asks for advice. "Tell him" is an order.
        if let how = clauses(said).first(where: { has("^how (?:do|can|should|would|could) (?:I|we) ", $0) }), let verb = Edits.words(d.ask).first, Edits.words(how).dropFirst(3).first == verb {
            d.ask = how.split(separator: " ").prefix(3).joined(separator: " ") + " " + d.ask.prefix(1).lowercased() + d.ask.dropFirst()
            d.ask = d.ask.prefix(1).uppercased() + d.ask.dropFirst().replacingOccurrences(of: "\\.$", with: "?", options: .regularExpression)
        }
        guard grounded(d.ask, said) else { return .failure(Edits.words(d.ask).count > 40 ? .answered : .invented) }
        // Far longer than what was said means it did the job itself.
        guard Edits.words(out).count <= max(40, Edits.words(said).count * 2) else { return .failure(.answered) }
        d.context.removeAll { !grounded($0, said) }; d.needs.removeAll { !grounded($0, said) }
        // The hint itself, copied back.
        if !has("\\bmention", said) { d.context.removeAll { has("^(be sure to )?mention\\b", $0) }; d.needs.removeAll { has("^(be sure to )?mention\\b", $0) } }
        whole(&d, said)
        restore(&d, said)
        // "It should be dark" is a wish and "I'm on a Mac" is a fact, wherever the model put them.
        let all = d.context + d.needs
        d.context = all.filter { isFact($0) || tells($0) || (d.context.contains($0) && !has(wish, $0)) }
        d.needs = all.filter { !d.context.contains($0) }.map { has("^(what|which|why|how|who|where|when)\\b", $0) && !$0.hasSuffix("?") ? "Tell me " + $0.prefix(1).lowercased() + $0.dropFirst() : $0 }
        // Said once is enough.
        var seen = key(d.ask).union(Edits.words(d.ask.replacingOccurrences(of: "-", with: " "))), denied: Set<String> = negative(d.ask) ? seen : [], kept: [String] = []
        let every = d.context + d.needs
        for (i, l) in every.enumerated() {
            let k = key(l), before = ([d.ask] + every.prefix(i)).joined(separator: "\n")
            // "SwiftUI" is not "ChartsView.swift".
            let new = !within(k, seen) || exactly(l).contains { !before.localizedCaseInsensitiveContains($0) }
            let fuller = !k.isEmpty && every.dropFirst(i + 1).contains { key($0).count > k.count && k.isSubset(of: key($0)) && (negative($0) || !negative(l)) }
            if k.isEmpty || (!fuller && (new || (negative(l) && !within(k, denied)))) { kept.append(l) }
            if negative(l) { denied.formUnion(k) }
            seen.formUnion(k)
        }
        let order = clauses(said).map(key), plain = clauses(said).map(Edits.words)
        /// In the order things were said, including what was put back.
        func sorted(_ l: [String]) -> [String] {
            var used: Set<String> = []
            return l.filter { kept.contains($0) && used.insert($0).inserted }.enumerated().map { (i, s) -> (Int, Int, String) in
                let k = key(s), hits = k.isEmpty ? plain.map { $0.filter(Edits.words(s).contains).count } : order.map { o in o.filter { w in k.contains { Edits.near($0, w) } }.count }
                return (hits.max() ?? 0 > 0 ? hits.firstIndex(of: hits.max()!)! : order.count, i, s)
            }.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2)
        }
        d.context = sorted(d.context); d.needs = sorted(d.needs)
        return .success(d)
    }

    static func parse(_ out: String) -> Draft {
        var d = Draft(), part = 0
        for raw in Edits.tidied(out, from: "").split(separator: "\n") {
            var l = raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "**", with: "")
            if has("^#*\\s*(context|background|contexto|contexte|kontext)\\s*:?$", l) { part = 1; continue }
            if has("^#*\\s*(requirements?|format|rules|requisitos|exigences|anforderungen)\\s*:?$", l) { part = 2; continue }
            if let r = l.range(of: "^(?:[-•*]|\\d+[.)])\\s+", options: .regularExpression) { l.removeSubrange(r); if part == 0 { part = 2 } }
            guard !l.isEmpty else { continue }
            if part == 0 { d.ask += (d.ask.isEmpty ? "" : " ") + l } else if part == 1 { d.context.append(sentence(l)) } else { d.needs.append(sentence(l)) }
        }
        return d
    }

    /// Nothing in the line may come from nowhere.
    static func grounded(_ line: String, _ said: String) -> Bool {
        let known = Set(Edits.words(said)), all = joined(said)
        guard numbers(line).isSubset(of: numbers(said)) else { return false }
        for w in Edits.inner(line) where !known.contains(where: { Edits.near($0, w) }) && !all.contains(w) && !["i'm", "i'll", "i've", "i'd", "ai"].contains(w) { return false }
        let big = key(line).filter { !$0.allSatisfy(\.isNumber) }
        guard big.count >= 2 else { return big.allSatisfy { w in known.contains { Edits.near($0, w) } } || big.isEmpty }
        return big.filter { w in known.contains { Edits.near($0, w) } || all.contains(w) }.count * 2 > big.count
    }

    /// "Six weeks" was "I have six weeks", and "explain the increase of 4.2 million"
    /// was "revenue was 4.2 million". Facts keep the words they were said in.
    static func whole(_ d: inout Draft, _ said: String) {
        let facts = clauses(said).filter { isFact($0) || (!numbers($0).isEmpty && has("\\b(was|were|went|is|are|has|had|got)\\b", $0) && !has(wish, $0)) }
        for l in d.needs + d.context {
            let w = Set(Edits.words(l)), retold = has("^(explain|show|mention|include|describe|state|note|highlight)\\b", l)
            guard facts.contains(where: { f in
                retold ? !Edits.words(f).contains(Edits.words(l)[0]) && (!numbers(l).isDisjoint(with: numbers(f)) || key(f).intersection(key(l)).count * 2 >= max(2, key(l).count)) :
                    has(hedge, f) && !has(hedge, l) && key(f).count > 0 && key(f).isSubset(of: key(l)) ? true : !isFact(l) && isFact(f) && ((w.count > 1 && w.isSubset(of: Set(Edits.words(f)))) || (key(l).count > 1 && key(l).isSubset(of: key(f)) && !has(wish, l)))
            }) else { continue }
            // `restore` puts the fact back in full.
            d.needs.removeAll { $0 == l }; d.context.removeAll { $0 == l }
        }
    }

    /// Puts back what was said and then lost, in the user's own words.
    static func restore(_ d: inout Draft, _ said: String) {
        for c in clauses(said) {
            let c = c.trimmingCharacters(in: .whitespaces), k = key(c), n = numbers(c), exact = exactly(c), now = d.lines.joined(separator: "\n")
            if k.isSubset(of: ["which", "why"]), n.isEmpty {
                // "Which one and why" has no big words, but it is half the question.
                let asks = Edits.words(c).filter { ["which", "why", "how"].contains($0) }
                // "Don't say it's not you, it's me" is all small words, and all of it matters.
                if asks.isEmpty, negative(c), Edits.words(c).count > 3, !Edits.words(now).joined(separator: " ").contains(Edits.words(c).joined(separator: " ")) { d.needs.append(sentence(c)) }
                if !asks.isEmpty, !asks.allSatisfy({ Edits.words(now).contains($0) }) { d.needs.append(sentence("Tell me " + c.prefix(1).lowercased() + c.dropFirst())) }
                continue
            }
            let there = key(now), found = k.filter { w in there.contains { Edits.near($0, w) } }.count
            let asks = Set(Edits.words(c)).intersection(["why", "which"])
            // "My boss" and "my best friend" say who it is for.
            let own = Edits.words(c), mine = own.indices.filter { own[$0] == "my" }.map { own[($0 + 1)...].prefix(2) }
            let whole = mine.allSatisfy { two in Edits.words(now).contains { w in two.contains { Edits.near($0, w) } } } && asks.isSubset(of: Set(Edits.words(now))) && n.isSubset(of: numbers(now)) && exact.allSatisfy { now.localizedCaseInsensitiveContains($0) } && (isFact(c) || tells(c) || has("^(what|how|why|which|should|do|does|is|are|can)\\b", c) ? found * 3 >= k.count * 2 : found * 2 >= k.count)
            if whole {
                // "Don't rewrite it" must not come out as "rewrite it".
                guard negative(c), !d.lines.contains(where: { negative($0) && !key($0).isDisjoint(with: k) }) else { continue }
                let i = d.lines.firstIndex { l in let o = key(l); return !o.isEmpty && o.intersection(k).count * 2 >= o.count } ?? 0
                if i > d.context.count { d.needs.remove(at: i - 1 - d.context.count) } else if i > 0 { d.context.remove(at: i - 1) }
            }
            let s = sentence(c)
            guard Edits.words(s).count > 1 else { continue }
            // The first thing said in fuller words: use it as the first line.
            let core = key(d.ask)
            if core.count > 1, core.isSubset(of: k), !isFact(s), !has("^(?:I|we)\\b", s) { d.ask = s; continue }
            if isFact(s) || (has("^(?:it's|it is|there)\\b|\\b(was|were|went)\\b", s) && !has(wish, s)) { d.context.append(s) } else { d.needs.append(s) }
        }
    }

    /// Something about the person or their situation, not a wish for the result.
    static func isFact(_ s: String) -> Bool { has("^(?:it's (?!got to)|it is |it (?:keeps?|says?|was|works?|worked|does|did|crash\\w*|happens|started|takes|took)\\b)|^(?:I|I'm|I've|I'd|I'll|we|we're|we've|my|our|he|she|he's|she's|they|they're)\\b(?<!\\b(?:I|we)(?= (?:wanna|want|need|would like|don't want|do not want)\\b))", s.replacingOccurrences(of: "’", with: "'")) && !has(wish, s) && !has("^my budget", s) }

    /// "Her husband's name is Marcus." Looser than `isFact`, for sorting only.
    private static func tells(_ s: String) -> Bool { !has(wish, s) && !s.hasSuffix("?") && has("^(?:now |but |also )?(?:we're|we|that|the|my|our|his|her|their) |^(?:\\S+\\s+){1,4}(?:is|are|was|were|says|said|keeps|went|came|takes|got)\\b", s.replacingOccurrences(of: "’", with: "'")) }

    /// The separate things that were said.
    static func clauses(_ s: String) -> [String] {
        pieces(s).reduce(into: []) { all, piece in
            // "Dev is away so don't give him any" only makes sense together.
            let after = piece.hasPrefix("\u{2}"), c = bare(after ? String(piece.dropFirst()) : piece)
            if after, key(c).isEmpty, let l = all.last { all[all.count - 1] = l + ", so " + c } else if !c.isEmpty { all.append(c) }
        }
    }
    private static func pieces(_ s: String) -> [String] {
        s.replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "(?:[,;!?\\n]|(?<!\\b(?:Dr|Mr|Mrs|Ms|St|vs|Prof))\\.(?=\\s|$))+\\s*|\\s+(?=so (?:no|don't|do not|not|nothing|explain|keep|make|be|use|go|tell|give|please)\\b)|\\s+(?:but\\b|and (?=[A-Z][a-z]+ (?:has|hasn't|is|isn't|was|keeps|said|says|won't|will|can't|did|didn't|does|doesn't|had)\\b)|and (?=(?:don't|do not|I|I'm|it|it's|no|not|never|make|keep|use|put|tell|also|then|if|she|he|they|we|the|my|our|her|his|their|one|some|there)\\b))\\s*", with: "\u{1}", options: .regularExpression)
            .replacingOccurrences(of: "\u{1}so ", with: "\u{1}\u{2}").split(separator: "\u{1}").map(String.init)
    }
    private static func bare(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespaces)
        while let r = t.range(of: "^(?:okay|ok|so|um|uh|and|but|like|basically|also|oh|well|yeah|yo|plus|then|or|here's the thing|the thing is|what I want is(?: for you to)?)\\b\\s*", options: [.regularExpression, .caseInsensitive]) { t.removeSubrange(r) }
        return t.replacingOccurrences(of: "(?i)\\b(?:um|uh|basically|you know) |(?<=\\b(?:is|was|it's|be|to|only do|in|at|of|for)) like(?= )", with: "", options: .regularExpression)
    }
    private static func sentence(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespaces); guard let f = t.first, let l = t.last else { return t }
        // "iPhone" and "npm" keep their small letter.
        let own = t.prefix { !$0.isWhitespace }.dropFirst().contains(where: \.isUppercase)
        return (own ? String(f) : f.uppercased()) + t.dropFirst() + (l.isLetter || l.isNumber || l == ")" || l == "%" ? "." : "")
    }
    /// "You have six weeks" is about the person who said it.
    private static func mine(_ s: String) -> String {
        var t = s
        for (p, r) in [("\\b[Yy]ou're\\b", "I'm"), ("\\b[Yy]ou are\\b", "I am"), ("\\b[Yy]ou've\\b", "I've"), ("\\b[Yy]ou'd\\b", "I'd"), ("(?<=\\b(?:for|to|with|give|help|tell|gives|show|of) )you\\b", "me"), ("\\b[Yy]ou\\b", "I"), ("\\bYour\\b", "My"), ("\\byour\\b", "my"), ("\\byours\\b", "mine")] { t = t.replacingOccurrences(of: p, with: r, options: .regularExpression) }
        return t
    }

    /// "We met in 6th grade" is about both of them.
    private static func ours(_ l: String, _ said: String) -> String {
        guard has("^I\\b", l) else { return l }
        let k = key(l), best = clauses(said).max { key($0).intersection(k).count < key($1).intersection(k).count } ?? ""
        guard has("^(?:and )?we\\b", best), !has("\\bI\\b", best), !key(best).isDisjoint(with: k) else { return l }
        return [("^I am\\b", "We are"), ("^I'm\\b", "We're"), ("^I was\\b", "We were"), ("^I\\b", "We")].reduce(l) { $0.replacingOccurrences(of: $1.0, with: $1.1, options: .regularExpression) }
    }
    private static let hedge = "\\b(think|maybe|might|may|probably|possibly|likely|guess|not sure|could be|suspect|perhaps|or|seems?)\\b"

    private static let wish = "^(?:it|this|that|they|the \\w+)?\\s*(?:should|must|has to|have to|needs?|can't|cannot)\\b|^(?:no|not|nothing|don't|do not|never|avoid|without|only use|just use|use|keep|make|put|include|be|budget|under|at most|max|maximum|at least|end|start|skip|focus|offer|tell|explain|give|show|check|write|ask|add|update|leave|stay|limit|cut|list|find|look|fix|change|remove|rotate|one(?! of)|two|three|only)\\b|^I (?:want|need|wanna|would like) it\\b"
    private static let filler: Set<String> = ["that", "this", "with", "have", "will", "would", "could", "please", "they", "them", "your", "from", "also", "very", "just", "about", "there", "their", "been", "were", "what", "when", "like", "trying", "decide", "between", "looking", "figure", "want", "wanna", "need", "needs", "really", "basically", "kind", "kinda", "sort", "sorta", "super", "some", "something", "thing", "things", "stuff", "okay", "maybe", "think", "gonna", "should", "must", "does", "doing", "make", "sure", "into", "than", "then", "it's", "that's", "don't", "can't", "isn't", "doesn't", "actually", "going", "every", "anything", "thanks", "because", "without", "issue", "problem", "where", "while", "bucks", "dollars", "percent", "request", "you're", "she's", "he's", "they're", "we're", "i've", "i'll", "being", "here", "only", "pretty", "literally", "whatever", "part", "give", "help", "tell", "let's"]
    /// The words that carry the meaning.
    private static func key(_ s: String) -> Set<String> {
        let n = numbers(s), t = s.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "(?<=\\d),(?=\\d{3})", with: "", options: .regularExpression)
        return n.union(Edits.words(t).filter { $0.count >= 3 && !filler.contains($0) && !small.contains($0) && !$0.contains(where: \.isNumber) && Edits.numbers($0).isEmpty })
    }
    private static let small: Set<String> = ["the", "and", "but", "for", "you", "can", "get", "got", "has", "had", "was", "are", "not", "its", "i'm", "i'd", "his", "her", "him", "she", "our", "out", "one", "any", "all", "how", "who", "too", "now", "let", "use", "say", "way", "see", "may", "did", "lot", "bit", "off", "own", "put", "add", "ask", "tho", "well", "yet", "nor", "yes", "yeah", "says", "kinda", "cause", "explain", "show", "list", "include", "write", "create", "keep", "know", "more", "much", "have", "haven't", "won't", "didn't", "wasn't", "never", "nothing", "without", "back", "even", "still", "again", "those", "these", "someone", "people", "said", "goes", "take", "takes"]
    private static func within(_ k: Set<String>, _ all: Set<String>) -> Bool { k.allSatisfy { w in all.contains { Edits.near($0, w) || $0 == w + "s" || $0 + "s" == w } } }
    private static func negative(_ s: String) -> Bool { has("\\b(no|not|don't|do not|never|without|nothing|none|avoid|can't|cannot|won't|isn't|doesn't|didn't|aren't|shouldn't|neither|nobody|instead of|hates?|un\\w{4,}|free of)\\b", s.replacingOccurrences(of: "’", with: "'")) }
    /// File names, links and code names have to survive letter for letter.
    private static func exactly(_ s: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: "\\S*\\w[._/@#]\\w\\S*|\\b\\w*[a-z][A-Z]\\w*|`[^`]+`") else { return [] }
        return re.matches(in: s, range: NSRange(location: 0, length: (s as NSString).length)).map { (s as NSString).substring(with: $0.range).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?()\"'`")) }
    }
    private static func numbers(_ s: String) -> Set<String> { Edits.numbers(s.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "(?<=\\d),(?=\\d{3})", with: "", options: .regularExpression)).subtracting(["1"]) }
    private static func joined(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
    private static func has(_ p: String, _ s: String) -> Bool { s.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }
}
