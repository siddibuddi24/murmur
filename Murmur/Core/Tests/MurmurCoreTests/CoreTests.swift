import AppKit
import Testing
@testable import MurmurCore

/// Runs (event, time) pairs and returns the commands.
private func run(_ events: [(KeyGesture.Event, TimeInterval)], handsFree: Bool = true) -> ([KeyGesture.Command], KeyGesture) {
    var g = KeyGesture(allowsHandsFree: handsFree)
    return (events.compactMap { g.handle($0.0, at: $0.1) }, g)
}

@Suite struct Gesture {
    @Test func holdAndRelease() { #expect(run([(.down, 0), (.up, 2)]).0 == [.begin, .finish]) }
    @Test func singleTapTypesNothing() { let r = run([(.down, 0), (.up, 0.1)]); #expect(r.0 == [.begin, .discard]); #expect(!r.1.isRecording) }
    @Test func doubleTapThenTap() {
        #expect(run([(.down, 0), (.up, 0.1), (.down, 0.3), (.up, 0.4), (.down, 9), (.up, 9.1)]).0 == [.begin, .discard, .begin, .handsFree, .finish])
    }
    @Test func slowSecondTapIsNotDouble() { #expect(run([(.down, 0), (.up, 0.1), (.down, 1), (.up, 1.1)]).0 == [.begin, .discard, .begin, .discard]) }
    @Test func tapThenHoldDictates() { #expect(run([(.down, 0), (.up, 0.1), (.down, 0.3), (.up, 3)]).0 == [.begin, .discard, .begin, .finish]) }
    @Test func handsFreeOff() { #expect(run([(.down, 0), (.up, 0.1), (.down, 0.3), (.up, 0.4)], handsFree: false).0 == [.begin, .discard, .begin, .discard]) }
    @Test func shortcutIsNotDictation() { #expect(run([(.down, 0), (.otherKey, 0.2), (.up, 1)]).0 == [.begin, .discard]) }
    @Test func brushedKeyKeepsSpeech() { #expect(run([(.down, 0), (.otherKey, 3), (.up, 4)]).0 == [.begin, .finish]) }
    @Test func escapeWhileHolding() { #expect(run([(.down, 0), (.escape, 1), (.up, 2)]).0 == [.begin, .cancel]) }
    @Test func typingDuringHandsFree() { #expect(run([(.down, 0), (.up, 0.1), (.down, 0.3), (.up, 0.4), (.otherKey, 1), (.escape, 2)]).0 == [.begin, .discard, .begin, .handsFree, .cancel]) }
    @Test func escapeAloneIsIgnored() { #expect(run([(.escape, 0), (.otherKey, 1), (.up, 2)]).0.isEmpty) }
}

@Suite struct SpacingTests {
    @Test(arguments: [("Hello", nil, "Hello"), ("Hello", "." as Character?, " Hello"), ("Hello", " ", "Hello"), ("Hello", "\n", "Hello"), ("Hello", "(", "Hello"), (", and", "d", ", and"), ("", "a", "")])
    func fits(_ c: (String, Character?, String)) { #expect(Spacing.fitted(c.0, after: c.1) == c.2) }
    @Test func loudness() {
        #expect(Loudness.loudestWindow([]) == 0)
        #expect(Loudness.loudestWindow([Float](repeating: 0.0005, count: 16_000)) < Loudness.silence)
        var x = [Float](repeating: 0, count: 32_000); for i in 9_000..<12_000 { x[i] = 0.02 }
        #expect(Loudness.loudestWindow(x) > Loudness.silence)
    }
}

@Suite struct HistoryTests {
    let file = FileManager.default.temporaryDirectory.appending(path: "murmur-\(UUID()).json")
    func d(_ t: String, daysAgo: Double = 0) -> Dictation { .init(date: Date(timeIntervalSinceNow: -daysAgo * 86_400), app: "Notes", text: t, typed: true, milliseconds: 1, seconds: 1) }
    @Test func savesReloadsAndPrunes() {
        let h = History(file: file, retention: .forever)
        h.add(d("old", daysAgo: 8)); h.add(d("new"))
        #expect(History(file: file, retention: .forever).items.map(\.text) == ["new", "old"])
        #expect(History(file: file, retention: .week).items.map(\.text) == ["new"])
        #expect(h.items.matching("NEW").count == 1 && h.items.matching("notes ").count == 2)
    }
    @Test func keepNothingStillPastesLast() {
        let h = History(file: file, retention: .none); h.add(d("x"))
        #expect(h.items.isEmpty && h.last?.text == "x")
        #expect(History(file: file, retention: .forever).items.isEmpty)
    }
    @Test func damagedFileIsSetAside() throws {
        try Data("not json".utf8).write(to: file)
        let h = History(file: file, retention: .week); h.add(d("ok"))
        #expect(History(file: file, retention: .week).items.count == 1)
        #expect(try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path).contains { $0.hasPrefix(file.lastPathComponent + ".unreadable") })
    }
}

@Suite struct ClipboardTests {
    let board = NSPasteboard(name: .init("murmur-test-\(UUID())"))
    @Test func putsBackEverything() {
        let i = NSPasteboardItem(); i.setString("mine", forType: .string); i.setData(Data([1, 2, 3]), forType: .png)
        board.clearContents(); board.writeObjects([i])
        let loan = ClipboardLoan("dictated", on: board)
        #expect(board.string(forType: .string) == "dictated")
        #expect(loan.restore()); #expect(board.string(forType: .string) == "mine"); #expect(board.data(forType: .png) == Data([1, 2, 3]))
    }
    @Test func leavesNewerCopyAlone() {
        let loan = ClipboardLoan("dictated", on: board)
        board.clearContents(); board.setString("newer", forType: .string)
        #expect(!loan.restore()); #expect(board.string(forType: .string) == "newer")
    }
    @Test func emptyStaysEmpty() { board.clearContents(); #expect(ClipboardLoan("x", on: board).restore()); #expect(board.string(forType: .string) == nil) }
}
