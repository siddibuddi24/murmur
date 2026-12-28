import Foundation
import NaturalLanguage
import os

public enum StyleKind: String, Codable, CaseIterable, Sendable {
    case casual, work, email
    public var title: String { switch self { case .casual: "Casual"; case .work: "Work"; case .email: "Email" } }
}

/// How one person writes in one setting, measured from what they typed.
/// Applying it only changes how words look, plus a greeting and sign-off in
/// place of the spoken ones. It never changes who or what a message is about.
public struct Style: Codable, Equatable, Sendable {
    public enum Break: String, Codable, Sendable { case period, comma, line, nothing }
    public var lowercase = false          // sentence starts and "i"
    public var lowercaseNames = false
    public var lowercaseI = false
    public var finalPeriod = true
    public var between = Break.period     // what separates two sentences
    public var commas = true
    public var apostrophes = true
    public var friendly = false           // "Thanks!" rather than "Thanks."
    public var fullForms = false          // "I am", not "I'm"
    public var plainWords = false         // "going to", not "gonna"
    public var plainAnswers = false       // "yes", not "yeah"
    public var polite = false             // "could you", not "can you"
    public var time: String?              // how "3 p.m." is written: "pm", " pm", " PM", " p.m."
    public var short: [String: String] = [:]   // "you": "u"
    public var greeting: String?          // "Hi"
    public var greetingEnd = ","
    public var greetingLines = false
    public var signOff: String?           // "Best,\nSam"
    public init() {}

    // MARK: Known short forms

    /// Short form first. A short form is only ever used if the person uses it.
    static let shortForms: [(String, String)] = [
        ("u", "you"), ("ur", "your"), ("r", "are"), ("y", "why"), ("js", "just"), ("jus", "just"), ("jst", "just"), ("shld", "should"), ("cld", "could"), ("wld", "would"),
        ("smth", "something"), ("sth", "something"), ("sumn", "something"), ("smn", "someone"), ("sm1", "someone"), ("evry", "every"), ("tmrw", "tomorrow"), ("tmr", "tomorrow"), ("tmw", "tomorrow"), ("tn", "tonight"), ("rn", "right now"),
        ("bc", "because"), ("cuz", "because"), ("cus", "because"), ("bcuz", "because"), ("cause", "because"), ("pls", "please"), ("plz", "please"), ("thx", "thanks"), ("tysm", "thank you so much"), ("ty", "thank you"), ("msg", "message"), ("ppl", "people"), ("abt", "about"),
        ("w", "with"), ("b4", "before"), ("prob", "probably"), ("probs", "probably"), ("prolly", "probably"), ("def", "definitely"), ("rly", "really"), ("rlly", "really"), ("srsly", "seriously"), ("sry", "sorry"), ("srry", "sorry"),
        ("idk", "i don't know"), ("idc", "i don't care"), ("ngl", "not gonna lie"), ("nvm", "never mind"), ("lmk", "let me know"), ("omw", "on my way"), ("ik", "i know"), ("ig", "i guess"), ("tbh", "to be honest"), ("imo", "in my opinion"), ("btw", "by the way"), ("dw", "don't worry"), ("wyd", "what are you doing"), ("hbu", "how about you"), ("wbu", "what about you"), ("ily", "i love you"), ("ttyl", "talk to you later"), ("asap", "as soon as possible"), ("fs", "for sure"),
        ("gonna", "going to"), ("wanna", "want to"), ("gotta", "have to"), ("kinda", "kind of"), ("lemme", "let me"), ("gimme", "give me"), ("dunno", "don't know"),
        ("thurs", "thursday"), ("thur", "thursday"), ("fri", "friday"), ("mon", "monday"), ("tues", "tuesday"), ("weds", "wednesday"), ("sat", "saturday"),
        ("yea", "yeah"), ("ya", "yeah"), ("ye", "yeah"), ("ok", "okay"), ("k", "okay"), ("kk", "okay"), ("til", "until"), ("till", "until"), ("thru", "through"), ("tho", "though"), ("bday", "birthday"), ("n", "and"), ("&", "and"), ("mins", "minutes"), ("min", "minutes"), ("hrs", "hours"), ("pic", "picture"), ("pics", "pictures"), ("appt", "appointment"), ("mtg", "meeting"), ("sched", "schedule"), ("wknd", "weekend"), ("wk", "week"),
    ]
    /// Offered as extras on the training page, most common first.
    public static let suggestions = ["u", "ur", "js", "bc", "tmrw", "rn", "pls", "idk", "lmk", "shld", "smth", "abt", "prob", "gonna", "wanna", "rly", "ppl", "tn"]
    public static func long(_ s: String) -> String { shortForms.first { $0.0 == s }?.1 ?? s }
    /// Without their apostrophe these are different words.
    private static let risky: Set<String> = ["we're", "we'll", "he'll", "she'll", "i'd", "he'd", "she'd", "we'd", "they'd", "i'll"]
    private static let spoken = [("gonna", "going to"), ("wanna", "want to"), ("gotta", "have to"), ("kinda", "kind of"), ("lemme", "let me"), ("gimme", "give me"), ("cuz", "because"), ("dunno", "don't know")]
    private static let answers = [("yeah", "yes"), ("yep", "yes"), ("nah", "no")]
    private static let full: [(String, String)] = {
        var r: [(String, String)] = [("can't", "cannot"), ("won't", "will not"), ("i'm", "I am")]
        for v in ["do", "does", "did", "is", "are", "was", "were", "would", "could", "should", "has", "have", "had"] { r.append((v + "n't", v + " not")) }
        for w in ["i", "you", "we", "they", "he", "she", "it", "that", "there"] {
            let who = w == "i" ? "I" : w
            r.append((w + "'ll", who + " will")); r.append((w + "'ve", who + " have")); r.append((w + "'re", who + " are"))
        }
        return r
    }()
    private static let greetWords = "(?i:good morning|good afternoon|good evening|hello|hiya|hey|hi|dear|yo|sup)"
    /// A name must be followed by a pause or by words that start a new thought:
    /// "Hey Tom, call me" and "Hey Tom can you", but not "Hey, Tom is here".
    private static let spokenName: String = {
        let word = " +(?!(?:I|Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday)\\b)\\p{Lu}[\\p{L}'-]*"
        return ",?(?: +(?:Dr|Mr|Mrs|Ms|Prof)\\b\\.?)?(?:" + word + "){1,2}(?: and" + word + ")?(?= *[,.!:]| +(?:(?:can|could|would|will|did|do|are) you|I|I'm|thanks|thank|please|sorry|what|when|where|how|why)\\b|$)"
    }()
    private static let closeWords = "(?i:best regards|kind regards|warm regards|many thanks|thanks so much|thank you so much|thanks again|thank you|thanks|all the best|best wishes|best|regards|sincerely|yours truly|cheers|warmly|respectfully|talk soon|take care|love|xoxo|xx)"

    // MARK: Learning

    /// Each text is one message the person typed.
    public static func learn(_ kind: StyleKind, from texts: [String]) -> Style {
        var s = Style(); let texts = texts.map { $0.replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !texts.isEmpty else { return s }
        // Greeting and sign-off come off first, so they don't count as sentences.
        var bodies: [String] = []
        for t in texts {
            var b = t
            if let m = groups("^(\(greetWords))\\b((?:,? +\\p{L}[\\p{L}'.-]*){0,3}?)( *[,!:.–-]+|(?=\\n))(\\s*)", b), kind != .casual || m[3].contains("\n") {
                s.greeting = first(m[1]); s.greetingEnd = m[3].trimmingCharacters(in: .whitespaces); s.greetingLines = m[4].contains("\n"); b = String(b.dropFirst(m[0].count))
            } else if kind != .casual, let m = groups("^(\(greetWords)) +(\\p{Lu}[\\p{L}'-]*) +", b) { s.greeting = first(m[1]); s.greetingEnd = ""; b = String(b.dropFirst(m[0].count)) }
            else if kind != .casual, let m = groups("^(\\p{L}[\\p{L}'-]*)( *[,:]| +[-–—])(\\s*)(?=\\S)", b), m[1].first!.isUppercase, m[3].contains("\n") || m[2].last.map({ "-–—".contains($0) }) == true {
                s.greeting = ""; s.greetingEnd = m[2]; s.greetingLines = m[3].contains("\n"); b = String(b.dropFirst(m[0].count))
            }
            if let m = groups("(?:\\n|(?<=[.!?] ))\\s*((?:\(closeWords)))( *[,!.–-]*)(\\s*)((?:\\p{L}[\\p{L}'.-]* ?){0,3})\\s*$", b) {
                let name = m[4].trimmingCharacters(in: .whitespacesAndNewlines)
                if kind != .casual || m[0].hasPrefix("\n") { s.signOff = m[1] + m[2].trimmingCharacters(in: .whitespaces) + (name.isEmpty ? "" : (m[3].contains("\n") ? "\n" : " ") + name); b = String(b.dropLast(m[0].count)) }
            } else if kind == .email, let m = groups("\\n\\s*(\\p{Lu}[\\p{L}'-]*(?: \\p{Lu}[\\p{L}'-]*)?)\\s*$", b) { s.signOff = m[1]; b = String(b.dropLast(m[0].count)) }
            b = b.trimmingCharacters(in: .whitespacesAndNewlines); if !b.isEmpty { bodies.append(b) }
        }
        let all = bodies.joined(separator: "\n"), low = all.lowercased()
        let tokens = matches("[\\p{L}\\p{N}&][\\p{L}\\p{N}']*", low), seen = Set(tokens)
        guard !tokens.isEmpty else { return s }

        // Capitals
        let starts = matches("(?:^|[.!?\\n]\\s*)(\\p{L})", all, group: 1), small = starts.filter { $0 == $0.lowercased() }.count
        s.lowercase = small * 2 > starts.count
        let i = matches("(?<![\\p{L}'])(i)(?=$|[^\\p{L}'])|(?<![\\p{L}'])(i)(?='(?:m|ll|ve|d)\\b)", all).filter { $0 == "i" }.count, bigI = matches("(?<!\\p{L})I(?=\\W|$)", all).count
        s.lowercaseI = i > bigI || (i + bigI == 0 && s.lowercase)
        // iPhones capitalize names on their own, so look at the names too.
        let names = matches("\\b(monday|tuesday|wednesday|thursday|friday|saturday|sunday|thurs?|fri|mon|tues|weds|sat|alex|january|february|april|june|july|august|september|october|november|december)\\b", all)
        s.lowercaseNames = s.lowercase && (names.isEmpty || names.filter { $0 == $0.lowercased() }.count * 2 >= names.count)

        // Punctuation
        let ends = bodies.filter { !$0.hasSuffix("?") && !$0.hasSuffix("!") }
        if !ends.isEmpty { s.finalPeriod = ends.filter { $0.hasSuffix(".") }.count * 2 > ends.count } else { s.finalPeriod = all.contains(". ") }
        let periods = matches("\\.(?=\\s+\\S)", all).count, lines = bodies.map { matches("[^\\n]\\n+(?=[^\\n])", $0).count }.reduce(0, +), other = matches("[?!](?=\\s+\\S)", all).count
        if periods == 0, kind == .casual {
            if lines > 0 { s.between = .line }
            else if tokens.count / max(1, bodies.count) >= 14 { s.between = other > 0 ? .period : all.contains(",") ? .comma : .nothing }
        }
        s.commas = kind != .casual || tokens.count < 18 || all.contains(",")
        let bangs = matches("!", all).count
        s.friendly = bangs > 0 && bangs * 2 >= periods + (s.finalPeriod ? 1 : 0)

        // Apostrophes
        let with = matches("\\b\\p{L}+'(?:t|m|ll|re|ve|d|s)\\b", low), bare = Set(["dont", "cant", "wont", "isnt", "didnt", "doesnt", "wasnt", "arent", "havent", "hasnt", "wouldnt", "couldnt", "shouldnt", "im", "ive", "ill", "youre", "theyre", "thats", "whats", "hes", "shes", "youll", "itll", "theres"]).intersection(seen)
        s.apostrophes = bare.isEmpty || with.count > tokens.filter(bare.contains).count
        s.fullForms = kind != .casual && with.isEmpty && bare.isEmpty && has("\\b(i am|i will|i have|it is|do not|does not|did not|cannot|can not|will not|is not|are not|we are|you are|that is|would not|there is)\\b", low)
        s.plainWords = (kind == .email || s.fullForms || has("\\b(going to|want to|have to|kind of)\\b", low)) && kind != .casual && !has("\\b(gonna|wanna|gotta|kinda|lemme|cuz|yeah|yep|nah)\\b", low)
        s.plainAnswers = kind == .email && s.plainWords
        s.polite = kind != .casual && has("\\b(could|would) (you|we|it|friday)\\b", low) && !has("\\bcan (you|we)\\b", low)

        // Short words, in the form used most.
        for (a, b) in shortForms where seen.contains(a) && !ambiguous(a, low) {
            let count = tokens.filter { $0 == a }.count
            if let old = s.short[b], tokens.filter({ $0 == old }).count >= count { continue }
            // Writing it out more often than shortening it isn't a habit.
            if !b.contains(" "), tokens.filter({ $0 == b }).count > count { continue }
            s.short[b] = a
        }
        if let m = groups("\\d( ?)(pm|am|p\\.m\\.|a\\.m\\.|PM|AM)", all) { let x = m[2]; s.time = m[1] + (x.contains(".") ? "p.m." : x == x.uppercased() ? "PM" : "pm") }
        return s
    }
    /// "sat" and "mon" are also words; "w" and "y" need to stand alone.
    private static func ambiguous(_ a: String, _ low: String) -> Bool {
        switch a {
        case "sat": has("\\b(i|we|he|she|they|you|just|and) sat\\b", low)
        case "cause": has("\\b(the|a|to|will|may|can|could|would|not) cause\\b", low)
        default: false
        }
    }

    // MARK: Applying

    /// `keep` lists dictionary words that must stay exactly as spelled.
    public func apply(to text: String, keep: [String] = [], hour: Int = Calendar.current.component(.hour, from: Date())) -> String {
        var t = text.replacingOccurrences(of: "’", with: "'"), hello = "", bye = ""
        // Greeting: theirs in place of the spoken one, with the spoken name.
        if var g = greeting, let m = Self.groups("^(\(Self.greetWords))\\b(\(Self.spokenName)|,? (?:there|everyone|everybody|all|team|guys|folks)\\b|)( *[,.!:]+ *|\\s+|$)", t), Self.isGreeting(m, t) {
            let name = m[2].trimmingCharacters(in: CharacterSet(charactersIn: ", "))
            // "Dear," needs a name, and "Good afternoon" needs an afternoon.
            if g == "Dear", name.isEmpty { g = "Hello" }
            if g.hasPrefix("Good ") { g = m[1].lowercased().hasPrefix("good ") ? Self.first(m[1].lowercased()) : hour < 12 ? "Good morning" : hour < 18 ? "Good afternoon" : "Good evening" }
            let who = g.isEmpty ? (name.isEmpty ? Self.first(m[1].lowercased()) : name) : g + (name.isEmpty ? "" : " " + name)
            t = String(t.dropFirst(m[0].count))
            guard !t.isEmpty else { return who + (greetingEnd.hasSuffix("!") ? "!" : ".") }
            hello = who + greetingEnd + (greetingLines ? "\n\n" : " ")
            t = greetingLines || greetingEnd.hasSuffix("!") || greetingEnd.hasSuffix(".") ? Self.first(t) : Self.uncapital(t)
            if let s = signOff {
                // A spoken "Thanks" or "Best, Sam" at the end gives way to theirs.
                let word = String(s.lowercased().prefix { $0.isLetter || $0 == " " }).trimmingCharacters(in: .whitespaces)
                if let c = Self.groups("(?<=[.!?]) +(\(Self.closeWords))[,.!]*( +\\p{Lu}[\\p{L}'-]*)?[.!]*$", t), !c[2].isEmpty || word.hasPrefix(c[1].lowercased().prefix(5)) || !c[1].lowercased().contains("thank") { t = String(t.dropLast(c[0].count)) }
                bye = "\n\n" + s
            }
        }
        // Emails keep the speaker's exact names, links and codes.
        if plainWords { for (a, b) in Self.spoken { t = Self.swap(a, b, t, after: a == "gotta" ? "(?<!'ve )(?<!'s )" : "") } }
        if plainAnswers { for (a, b) in Self.answers { t = Self.swap(a, b, t) } }
        if polite { t = Self.swap("can you", "could you", t); t = Self.swap("can we", "could we", t) }
        if fullForms {
            // "Don't you" and "can't we" stay: "do not you" isn't English.
            for (a, b) in Self.full { t = Self.swap(a, b, t, before: b.hasSuffix(" have") ? "(?= (?!got\\b)\\p{L})" : b.hasSuffix("not") ? "(?! (?:i|you|we|they|he|she|it|that|this|there|the)\\b)" : "(?= \\p{L})") }
            t = Self.sub("(?i)\\b(it|that|there|he|she|what|here)'s(?= (?!been\\b|got\\b|had\\b|gone\\b|become\\b|taken\\b|done\\b|made\\b|always\\b|already\\b|never\\b|only\\b|just\\b|finally\\b|(?!supposed|closed|delayed|needed|canceled|cancelled)\\p{L}+ed\\b)\\p{L})", "$1 is", t)
        }
        if let time { t = Self.sub("(\\d) ?([ap])\\.?m\\b\\.?(?= [\\p{Lu}]|$)", "$1\(time.replacingOccurrences(of: "p", with: "$2").replacingOccurrences(of: "PM", with: "$2M")).", t); t = Self.sub("(\\d) ?([ap])\\.?m\\b\\.?", "$1\(time.replacingOccurrences(of: "p", with: "$2").replacingOccurrences(of: "PM", with: "$2M"))", t)
            if time.contains("PM") { t = Self.upper("(?<=\\d )[ap]M\\b|(?<=\\d)[ap]M\\b", t) }; if time.contains(".") { t = t.replacingOccurrences(of: ".m..", with: ".m.") } }
        for b in short.keys.sorted(by: { ($0.count, $0) > ($1.count, $1) }) {
            if b == "going to" { t = Self.gonna(t, short[b]!); continue }
            t = Self.swap(b, short[b]!, t, after: Self.guards[b] ?? "")
        }
        if let ur = short["your"], ur == "ur", !apostrophes { t = Self.swap("you're", "ur", t) }
        if short["you"] == "u" { t = Self.sub("(?i)\\byou'(ll|ve|d)\\b", "u'$1", t) }
        if !apostrophes { t = Self.replace("(?<![\\p{L}'])\\p{L}+'(?:t|m|ll|re|ve|d|s)(?![\\p{L}'])", t) { w in
            let l = w.lowercased()
            if l.hasSuffix("'s"), !["it's", "that's", "what's", "he's", "she's", "let's", "there's", "who's", "where's", "how's", "here's"].contains(l) { return w }
            return Self.risky.contains(l) && l != "i'll" ? w : w.replacingOccurrences(of: "'", with: "")
        } }
        if !apostrophes { t = Self.sub("(?<=\\p{L})'s(?= (?:gonna|going|not|so|too|a|the)\\b)", "s", t) }
        if friendly { t = Self.sub("(?i)(^|[.!?] )((?:thanks|thank you|thx|ty|see (?:you|u)|sounds good|great|awesome|perfect|congrats|can'?t wait)\\b[^.!?\\n]*|[^.!?\\n]*\\bworks for me)\\.", "$1$2!", t) }
        if !commas { t = Self.withoutCommas(t) }
        // Capitals first: joining sentences hides where they started.
        if lowercase { t = lowered(t, keep: keep) }
        t = punctuated(t)
        if lowercaseI, !lowercase { t = Self.replace("(?<![\\p{L}'])I(?='?(?:m|ll|ve|d)?(?![\\p{L}'])(?!\\.\\p{L}))", t) { $0.lowercased() } }
        for k in keep where k.contains(where: \.isUppercase) { t = Self.swap(k, k, t, exact: true) }
        return hello + t + bye
    }
    private static func isGreeting(_ m: [String], _ t: String) -> Bool {
        // "Hey can you" and "Hello is a word" have neither a name nor a pause.
        !m[2].trimmingCharacters(in: CharacterSet(charactersIn: ", ")).isEmpty || m[3].contains(where: { ",.!".contains($0) })
    }
    private func punctuated(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n")
        var out = text
        if between != .period {
            let joint = between == .comma ? ", " : between == .line ? "\n" : " "
            // Numbered lists keep their lines and marks.
            out = lines.map { l in Self.has("^\\d+\\. ", l) ? l : Self.joined(l, with: joint, small: between == .comma, "(?<!\\b[DMds]r)(?<!\\b[MDmd]rs)(?<!\\d)(?<![ap]\\.m)(?<!^\\d)\\. +(?=\\S)") }.joined(separator: "\n")
        }
        if !finalPeriod, out.hasSuffix("."), !out.hasSuffix(".."), !out.hasSuffix(".m.") { out.removeLast() }
        if finalPeriod, let l = out.last, l.isLetter || l.isNumber, !out.contains("\n") { out += "." }
        return out
    }
    private func lowered(_ text: String, keep: [String]) -> String {
        let kept = Set(keep.filter { $0.contains(where: \.isUppercase) }.map { $0.lowercased() })
        let tag = NLTagger(tagSchemes: [.nameType]); tag.string = text
        let days: Set<String> = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "january", "february", "april", "june", "july", "august", "september", "october", "november", "december"]
        return Self.replaceRanges("\\p{L}[\\p{L}\\p{N}'.@/]*", text) { w, r in
            if kept.contains(w.lowercased()) { return w }
            // "NASA", "iPhone", "McKay": capitals that carry meaning.
            if w.dropFirst().contains(where: \.isUppercase) { return w }
            guard w.first!.isUppercase else { return w }
            if w == "I" || w.hasPrefix("I'") || ["Im", "Ill", "Ive", "Id"].contains(w) { return lowercaseI ? w.lowercased() : w }
            if lowercaseNames { return w.lowercased() }
            let before = text[..<r.lowerBound].last { !$0.isWhitespace }, opens = before.map { ".?!\n".contains($0) } ?? true
            let name = tag.tag(at: r.lowerBound, unit: .word, scheme: .nameType).0
            let isName = days.contains(w.lowercased()) || [.personalName, .placeName, .organizationName].contains(name)
            return !opens || isName ? w : w.lowercased()
        }
    }
    /// "Eggs, milk and bread" keeps its commas.
    private static func withoutCommas(_ t: String) -> String {
        let list = "\\S+(?: \\S+)?(?:, \\S+(?: \\S+)?)+,? (?:and|or|n|&) \\S+"
        let ns = t as NSString; var safe: [NSRange] = []
        if let re = pattern(list) { for m in re.matches(in: t, range: NSRange(location: 0, length: ns.length)) where matches(", ", ns.substring(with: m.range)).count + (ns.substring(with: m.range).contains(", and") ? -1 : 0) >= 1 && !has("(?i)^(hey|hi|yeah|yes|no|so|well|okay|ok|sorry)\\b", ns.substring(with: m.range)) { safe.append(m.range) } }
        var out = "", i = 0
        for c in t { let n = String(c).utf16.count; defer { i += n }
            let next = i + 1 < ns.length ? ns.substring(with: NSRange(location: i + 1, length: 1)) : ""
            if c == ",", next == " " || next.isEmpty || next == "\n", !safe.contains(where: { NSLocationInRange(i, $0) }) { continue }
            out.append(c) }
        return out
    }

    // MARK: What the training page shows

    /// Short, plain descriptions of the habits found.
    public var habits: [String] {
        var h: [String] = []
        h.append(lowercase ? (lowercaseNames ? "All lowercase" : "Lowercase except names") : "Normal capitals")
        if !finalPeriod { h.append("no period at the end") }
        switch between { case .comma: h.append("commas between sentences"); case .line: h.append("a new line for each sentence"); case .nothing: h.append("no periods"); case .period: break }
        if !commas { h.append("few commas") }
        if !apostrophes { h.append("no apostrophes") }
        if friendly { h.append("exclamation marks") }
        if fullForms { h.append("“I am” over “I’m”") }
        if polite { h.append("“could you” over “can you”") }
        if let g = greeting { h.append(g.isEmpty ? "starts with just the name" : "starts with “\(g)”") }
        if let s = signOff { h.append("ends with “\(s.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .punctuationCharacters))”") }
        return h
    }

    // MARK: Text tools

    /// Building a pattern is the slow part, so each is built once.
    private static let built = OSAllocatedUnfairLock<[String: NSRegularExpression]>(initialState: [:])
    private static func pattern(_ p: String, _ o: NSRegularExpression.Options = []) -> NSRegularExpression? {
        let key = "\(o.rawValue)" + p
        if let r = built.withLock({ $0[key] }) { return r }
        guard let r = try? NSRegularExpression(pattern: p, options: o) else { return nil }
        built.withLock { $0[key] = r }; return r
    }
    private static func has(_ p: String, _ s: String) -> Bool { pattern(p)?.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil }
    private static func first(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
    private static func sub(_ p: String, _ with: String, _ s: String) -> String { pattern(p)?.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: with) ?? s }
    private static func groups(_ p: String, _ s: String) -> [String]? {
        guard let re = pattern(p), case let ns = s as NSString, let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
    }
    private static func matches(_ p: String, _ s: String, group: Int = 0) -> [String] {
        guard let re = pattern(p, p.contains("monday") ? .caseInsensitive : []) else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).compactMap { $0.range(at: group).location == NSNotFound ? nil : ns.substring(with: $0.range(at: group)) }
    }
    private static func replaceRanges(_ p: String, _ s: String, _ f: (String, Range<String.Index>) -> String) -> String {
        guard let re = pattern(p) else { return s }
        let ns = s as NSString; var out = "", at = 0
        for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: at, length: m.range.location - at)) + f(ns.substring(with: m.range), Range(m.range, in: s)!); at = m.range.location + m.range.length
        }
        return out + ns.substring(from: at)
    }
    private static func replace(_ p: String, _ s: String, _ f: (String) -> String) -> String { replaceRanges(p, s) { w, _ in f(w) } }
    private static func upper(_ p: String, _ s: String) -> String { replace(p, s) { $0.uppercased() } }
    /// Whole words, any case; keeps a capital at the start.
    private static func swap(_ a: String, _ b: String, _ s: String, after: String = "", before: String = "", exact: Bool = false) -> String {
        let p = "(?i)(?<![\\p{L}\\p{N}'])" + after + NSRegularExpression.escapedPattern(for: a) + "(?![\\p{L}\\p{N}]|'\\p{L})" + before
        return replace(p, s) { w in
            if exact || w.first!.isLowercase || b.hasPrefix("I ") { return b }
            return w.first == "I" && a.hasPrefix("i ") ? b : first(b)
        }
    }
    /// Where the short form would be wrong: "what kind of", "I'd have to", "I want to thank you".
    private static let guards = [
        "have to": "(?<=\\bi |\\bwe |\\byou |\\bthey |\\bi just |\\bi still |\\bi really )", "kind of": "(?<!what |some |any |this |that |which |one |every |a |the |same |of )",
        "thank you": "(?<=^|[.!?,\\n] |[.!?,\\n])", "sorry": "", "cause": "(?<!the |a )",
    ]
    /// "Going to leave" becomes "gonna leave", but "going to the store" stays.
    private static func gonna(_ s: String, _ short: String) -> String {
        let tag = NLTagger(tagSchemes: [.lexicalClass]); tag.string = s
        return replaceRanges("(?i)(?<![\\p{L}'])going to(?= \\p{Ll})", s) { w, r in
            guard let next = s.index(r.upperBound, offsetBy: 1, limitedBy: s.endIndex), next < s.endIndex, tag.tag(at: next, unit: .word, scheme: .lexicalClass).0 == .verb else { return w }
            return w.first!.isUppercase ? first(short) : short
        }
    }
    /// Lowercases the first word unless it is "I" or a name.
    private static func joined(_ s: String, with joint: String, small: Bool, _ mark: String) -> String {
        guard let re = pattern(mark) else { return s }
        let ns = s as NSString; var out = "", at = 0
        for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            out += part(ns.substring(with: NSRange(location: at, length: m.range.location - at)), small && at > 0) + joint; at = NSMaxRange(m.range)
        }
        return out + part(ns.substring(from: at), small && at > 0)
    }
    private static func part(_ s: String, _ small: Bool) -> String { small ? uncapital(s) : s }
    private static func uncapital(_ s: String) -> String {
        let word = String(s.prefix { $0.isLetter || $0 == "'" })
        guard let c = word.first, c.isUppercase, word != "I", !word.hasPrefix("I'"), !word.dropFirst().contains(where: \.isUppercase) else { return s }
        let tag = NLTagger(tagSchemes: [.nameType]); tag.string = s
        if let n = tag.tag(at: s.startIndex, unit: .word, scheme: .nameType).0, [.personalName, .placeName, .organizationName].contains(n) { return s }
        return s.prefix(1).lowercased() + s.dropFirst()
    }
}
