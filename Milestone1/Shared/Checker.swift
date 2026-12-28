// The safety checker, shared by the Mac scoring tool and the keyboard.
// If it rejects a rewrite, the plain transcript is typed instead.
import Foundation

public func has(_ p: String, _ s: String) -> Bool {
    s.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil
}

private func words(_ s: String) -> [String] {
    s.lowercased().replacingOccurrences(of: "’", with: "'")
        .components(separatedBy: CharacterSet.alphanumerics.union(.init(charactersIn: "'")).inverted).filter { !$0.isEmpty }
}

private let small = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen",
                     "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
private let tens = ["twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90]
private let ordinals = ["first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5, "sixth": 6, "seventh": 7, "eighth": 8, "ninth": 9, "tenth": 10]

/// Every number in the text by value, so "two thirty" and "2:30" compare equal.
private func numbers(_ list: [String]) -> Set<Int> {
    var out = Set<Int>(); var lastTens: Int?
    for w in list {
        let digits = w.hasSuffix("st") || w.hasSuffix("nd") || w.hasSuffix("rd") || w.hasSuffix("th") ? String(w.dropLast(2)) : w
        if let n = Int(digits) { out.insert(n); lastTens = nil }
        else if let n = small.firstIndex(of: w) { if let t = lastTens, n > 0, n < 10 { out.remove(t); out.insert(t + n) } else { out.insert(n) }; lastTens = nil }
        else if let n = tens[w] { out.insert(n); lastTens = n }
        else if let n = ordinals[w] { if let t = lastTens, n < 10 { out.remove(t); out.insert(t + n) } else { out.insert(n) }; lastTens = nil }
        else { lastTens = nil }
    }
    return out
}
private func isNumber(_ w: String) -> Bool { !numbers([w]).isEmpty }

/// Returns a reason to reject the rewrite, or nil if it is safe to type.
public func validate(input: String, output: String) -> String? {
    let i = words(input), o = words(output), known = Set(i)
    if o.isEmpty { return "empty" }
    let new = o.filter { !known.contains($0) && !isNumber($0) && !["am", "pm"].contains($0) }
    if !new.isEmpty { return "new words: \(new.prefix(4).joined(separator: ", "))" }

    // After a self-correction the result can be much shorter and may drop a number.
    let corrected = has("\\b(actually|no|wait|never mind|nevermind|scratch that|sorry|i mean|make that|make it)\\b", input)
    if Double(o.count) < Double(i.count) * (corrected ? 0.12 : 0.4) { return "too short" }
    // List markers (1. 2. 3.) are formatting, not numbers the speaker said.
    let body = output.replacingOccurrences(of: "(?m)^\\d+\\. ", with: "", options: .regularExpression)
    let said = numbers(i), typed = numbers(words(body))
    if !typed.isSubset(of: said) { return "changed number" }
    let isList = body != output
    if !corrected, !isList, !said.isSubset(of: typed) { return "dropped number" }

    if input.hasSuffix("?") && !output.contains("?") { return "lost question" }
    // A correction phrase that is still there means the correction was not applied.
    let cue = "[,.?] (((no|wait|no wait|well wait|sorry|scratch that|actually no|never mind)[,.])|(or no,|I mean |actually,? make that ))"
    if has(cue, input) && has(cue, output) { return "correction left in" }
    // Swearing is the speaker's choice; a model must not tidy it away.
    let kept = i.filter { ["fuck", "fucking", "shit", "ass", "damn", "hell", "bitch"].contains($0) }
    if !kept.allSatisfy(Set(o).contains) { return "removed swearing" }
    return nil
}
