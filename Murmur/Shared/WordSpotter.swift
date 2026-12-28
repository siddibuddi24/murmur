import Foundation
import MurmurCore
import Speech
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Listens to a dictation a second time for slang and the user's own words.
/// Shared by the Mac app and the iPhone keyboard.
actor WordSpotter {
    let folder: URL
    private var models: CtcModels?
    private var session: VocabularyBoostingSession?
    private var words: [Word] = []
    private var slang = true
    init(folder: URL) { self.folder = folder }
    static func isDownloaded(_ folder: URL) -> Bool {
        // The weights get their final name only once they are complete.
        ["tokenizer.json", "vocab.json"].allSatisfy { FileManager.default.fileExists(atPath: folder.appending(path: $0).path) }
            && ["AudioEncoder", "CtcHead", "MelSpectrogram"].allSatisfy { m in ["coremldata.bin", "weights/weight.bin"].allSatisfy { FileManager.default.fileExists(atPath: folder.appending(path: "\(m).mlmodelc/\($0)").path) } }
    }

    /// Tells it which words to listen for. Without the model, spelling rules still work.
    func listenFor(_ words: [Word], slang: Bool) async throws {
        self.words = words; self.slang = slang; session = nil
        guard Self.isDownloaded(folder) else { return }
        var terms = words.filter { $0.heard.isEmpty && $0.write.count > 2 }.map { CustomVocabularyTerm(text: $0.write) }
        if slang {
            let mine = Set(terms.map(\.textLowercased))
            terms += Slang.terms.filter { !mine.contains($0.text) }.map { CustomVocabularyTerm(text: $0.text, aliases: $0.soundsLike.isEmpty ? nil : $0.soundsLike, neverReplace: $0.never.isEmpty ? nil : $0.never) }
        }
        guard !terms.isEmpty else { return }
        if models == nil { models = try await CtcModels.loadDirect(from: folder) }
        // Rescue mode swaps words that don't look alike at all; it wrecked ordinary sentences.
        let made = try await VocabularyBoostingSession(vocabulary: .init(terms: terms), ctcModels: models!, config: .init(spotterRescueEnabled: false), thresholds: .init(cbw: 1.5, minSimilarity: 0.5))
        // The list may have changed again while this was loading.
        if self.words == words, self.slang == slang { session = made }
    }

    func fix(_ heard: String, timings: [TokenTiming], samples: [Float]) async -> String {
        var text = heard
        if let session, let r = await session.rescore(text: text, tokenTimings: timings, audioSamples: samples), r.wasModified { text = await Self.swap(r.replacements, in: text) }
        if slang { text = Slang.settle(text) }
        // The user's own rules come last, so they always win.
        return Rules.apply(words, to: text)
    }

    /// Makes only the swaps the rules allow, leaving everything else untouched.
    @MainActor private static func swap(_ list: [VocabularyRescorer.RescoringResult], in text: String) -> String {
        var done = "", rest = Substring(text)
        for r in list where r.shouldReplace {
            let original = WordList.tidy(r.originalWord)
            guard let new = r.replacementWord.map(WordList.tidy), !original.isEmpty, let at = rest.range(of: original) else { continue }
            let before = done + rest[..<at.lowerBound], after = rest[at.upperBound...]
            done = before + (Slang.allows(original, new, before: before, after: String(after), isRealWord: isRealWord) ? new : original); rest = after
        }
        return done + rest
    }
    @MainActor private static func isRealWord(_ word: String) -> Bool {
        let w = word.lowercased()
        #if os(macOS)
        return NSSpellChecker.shared.checkSpelling(of: w, startingAt: 0, language: "en", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound
        #else
        return UITextChecker().rangeOfMisspelledWord(in: w, range: NSRange(location: 0, length: (w as NSString).length), startingAt: 0, wrap: false, language: "en_US").location == NSNotFound
        #endif
    }
}
