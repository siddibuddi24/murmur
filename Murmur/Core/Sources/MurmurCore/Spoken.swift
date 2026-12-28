import Foundation

/// Times and web addresses, written the way people type them. Only where the
/// words around them leave no doubt: a price or a room number must stay as said.
enum Spoken {
    static func format(_ text: String) -> String {
        var t = text
        for (p, w) in rules { t = t.replacingOccurrences(of: p, with: w, options: .regularExpression) }
        return hourWords(t)
    }
    private static let sites = "(?:com|org|net|edu|gov|io|ai|app|dev|co|us|uk|ca)"
    private static let rules: [(String, String)] = [
        // "645 pm", "lands at 645", "at 645 tonight".
        ("(?<![\\d.,:$€£#])\\b([1-9]|1[0-2])([0-5]\\d)(?= ?(?i:am|pm|a\\.m\\.|p\\.m\\.)(?![\\p{L}\\d]))", "$1:$2"),
        ("(?<=\\b(?i:lands|land|landing|leaves|leave|leaving|arrives|arrive|arriving|meet|meeting|boards|boarding|there|home|dinner|lunch|breakfast|me up|you up|us up|him up|her up|them up) at |\\b(?i:call|meeting|dinner|lunch|practice|appointment|class|session|party) (?:back |up )?to )([1-9]|1[0-2])([0-5][05])(?<!00)(?![\\d:]|[.,]\\d| \\p{Lu}| (?i:dollars|bucks|degrees|people))", "$1:$2"),
        ("(?<=\\b(?i:at|by|until|till|around|before|after) )([1-9]|1[0-2])([0-5][05])(?<!00)(?= (?i:tonight|tomorrow|today|in the (?:morning|afternoon|evening)|sharp)\\b)", "$1:$2"),
        // "example.com slash help", "my email is sam at gmail.com".
        ("(?<=[\\p{L}\\d]\\.\(sites)) slash ([\\p{L}\\d-]+)", "/$1"),
        ("(?<=[\\p{L}\\d]\\.\(sites)/[\\p{L}\\d-]{1,40}) slash ([\\p{L}\\d-]+)", "/$1"),
        ("(?<![\\p{L}\\d.])([\\p{L}\\d_-]+(?:\\.[\\p{L}\\d_-]+)+) at ([\\p{L}\\d-]+(?:\\.[\\p{L}\\d-]+)*\\.\(sites))\\b", "$1@$2"),
        ("(?<=\\b(?i:email|e-mail|address) (?i:is|me at|him at|her at|them at|us at) )([\\p{L}\\d_-]+) at ([\\p{L}\\d-]+(?:\\.[\\p{L}\\d-]+)*\\.\(sites))\\b", "$1@$2"),
    ]
    private static let hours = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"]
    /// "Seven-thirty" is 7:30. "Ten-fifteen minutes" is not a time.
    private static func hourWords(_ text: String) -> String {
        guard let re = try? NSRegularExpression(pattern: "(?:(?<![\\p{L}\\d-])(\(hours.joined(separator: "|")))-|(?<=\\b(?:at|by|until|till|around|before|after|to) )(\(hours.joined(separator: "|"))) )(fifteen|thirty|forty[- ]five)(?![\\p{L}\\d-]| (?:second|minute|hour|day|week|month|year|people|dollar|buck|percent|page|time|one|two|three|four|five|six|seven|eight|nine)s?\\b)", options: .caseInsensitive) else { return text }
        var t = text
        for m in re.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let all = Range(m.range, in: text), let h = Range(m.range(at: 1), in: text) ?? Range(m.range(at: 2), in: text), let q = Range(m.range(at: 3), in: text), let n = hours.firstIndex(of: text[h].lowercased()) else { continue }
            let minutes = text[q].lowercased().hasPrefix("fi") ? "15" : text[q].lowercased() == "thirty" ? "30" : "45"
            t.replaceSubrange(all, with: "\(n + 1):\(minutes)")
        }
        return t
    }
}
