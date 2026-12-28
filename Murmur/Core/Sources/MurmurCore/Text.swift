import Foundation

public enum Spacing {
    /// Adds a space when the cursor sits right after a word or sentence, so
    /// two dictations in a row don't run together.
    public static func fitted(_ text: String, after previous: Character?) -> String {
        guard let previous, let first = text.first else { return text }
        if previous.isWhitespace || "([{\"'“‘/@#-–—_".contains(previous) || first.isWhitespace { return text }
        if ",.?!;:)]}".contains(first) { return text }
        return " " + text
    }
}

public enum Loudness {
    /// Below this, a clip is silence and the speech model invents words for it.
    public static let silence: Float = 0.0013

    /// RMS of the loudest 100 ms. A click can't raise it; one short word does.
    public static func loudestWindow(_ x: [Float], rate: Int = 16_000) -> Float {
        let n = max(1, rate / 10)
        guard !x.isEmpty else { return 0 }
        var best: Float = 0, i = 0
        repeat {
            let end = min(i + n, x.count)
            var sum: Float = 0
            for j in i..<end { sum += x[j] * x[j] }
            best = max(best, sum / Float(end - i))
            i += n / 2
        } while i + n <= x.count
        return best.squareRoot()
    }
}
