import Foundation
import Testing
@testable import MurmurCore

/// A device: its three files, and the exchange the apps do.
private final class Device {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    lazy var words = WordList(file: folder.appending(path: "dictionary.json"))
    lazy var snippets = SnippetList(file: folder.appending(path: "snippets.json"))
    lazy var styles = StyleBook(file: folder.appending(path: "styles.json"))
    var state: SyncState { SyncState(words, snippets, styles) }
    func take(_ s: SyncState) { let m = SyncState.merge(state, s); words.take(m); snippets.take(m); styles.take(m) }
    /// The phone sends, the Mac merges and answers, the phone merges.
    func sync(with mac: Device) throws { mac.take(try wire(state)); take(try wire(mac.state)) }
    private func wire(_ s: SyncState) throws -> SyncState {
        let d = try SyncFrame.pack(s); #expect(SyncFrame.length(d.prefix(4)) == d.count - 4)
        return try SyncFrame.unpack(d.dropFirst(4))
    }
    func reopen() { words = WordList(file: folder.appending(path: "dictionary.json")); snippets = SnippetList(file: folder.appending(path: "snippets.json")); styles = StyleBook(file: folder.appending(path: "styles.json")) }
    deinit { try? FileManager.default.removeItem(at: folder) }
}
private func at(_ s: Double) -> Date { Date(timeIntervalSinceNow: s) }

@Suite struct SyncTests {
    @Test func aMacWordReachesThePhoneAndBack() throws {
        let mac = Device(), phone = Device()
        mac.words.add(write: "Okonkwo"); phone.words.add(write: "holon", heard: "hold on")
        try phone.sync(with: mac); mac.reopen(); phone.reopen()
        #expect(Set(phone.words.words.map(\.write)) == ["Okonkwo", "holon"])
        #expect(mac.words.words == phone.words.words)
    }
    @Test func deletedStaysDeleted() throws {
        let mac = Device(), phone = Device()
        let w = try #require(mac.words.add(write: "Okonkwo")), s = try #require(mac.snippets.save(say: "my address", text: "12 Example Street"))
        try phone.sync(with: mac); #expect(phone.words.words.count == 1 && phone.snippets.items.count == 1)
        phone.words.delete(w.id); mac.snippets.delete(s.id); phone.reopen(); mac.reopen()
        try phone.sync(with: mac); try phone.sync(with: mac)
        #expect(phone.words.words.isEmpty && mac.words.words.isEmpty && phone.snippets.items.isEmpty && mac.snippets.items.isEmpty)
        // Adding it again later still works.
        mac.words.add(write: "Okonkwo"); try phone.sync(with: mac)
        #expect(phone.words.words.map(\.write) == ["Okonkwo"])
    }
    @Test func aReplacedWordDoesNotReturnOnceDeleted() throws {
        let mac = Device(), phone = Device()
        mac.words.add(write: "js", heard: "just", now: at(-30)); try phone.sync(with: mac)
        let new = try #require(mac.words.add(write: "jus", heard: "Just", now: at(-20))); mac.words.delete(new.id)
        try phone.sync(with: mac)
        #expect(phone.words.words.isEmpty && mac.words.words.isEmpty)
    }
    @Test func theNewestSpellingWins() throws {
        let mac = Device(), phone = Device()
        mac.words.add(write: "holon", heard: "hold on", now: at(-60)); phone.words.add(write: "hol up", heard: "Hold On", now: at(-10))
        try phone.sync(with: mac)
        #expect(mac.words.words.map(\.write) == ["hol up"] && phone.words.words == mac.words.words)
    }
    @Test func theNewestSnippetEditWins() throws {
        let mac = Device(), phone = Device()
        let s = try #require(mac.snippets.save(say: "my link", text: "one", now: at(-90))); try phone.sync(with: mac)
        phone.snippets.save(say: "my link", text: "two", id: s.id, now: at(-60)); mac.snippets.save(say: "my link", text: "three", id: s.id, now: at(-30))
        try phone.sync(with: mac)
        #expect(mac.snippets.items.map(\.text) == ["three"] && phone.snippets.items == mac.snippets.items)
    }
    @Test func stylesTravelAndTheNewestWins() throws {
        let mac = Device(), phone = Device()
        phone.styles.set(.casual, Training(samples: ["old"]), now: at(-90)); mac.styles.set(.casual, Training(samples: ["new"]), now: at(-30)); mac.styles.set(.email, Training(samples: ["Dear"]), now: at(-20))
        mac.styles.test = BlindResult(date: Date(), right: 9, total: 10)
        try phone.sync(with: mac); mac.reopen(); phone.reopen()
        #expect(phone.styles[.casual]?.samples == ["new"] && phone.styles[.email]?.samples == ["Dear"] && phone.styles[.work] == nil)
        // The Mac's styles didn't change, so its score still counts.
        #expect(mac.styles.test?.right == 9)
        phone.styles.set(.casual, Training(samples: ["newer"]), now: at(-5)); try phone.sync(with: mac)
        #expect(mac.styles[.casual]?.samples == ["newer"] && mac.styles.test == nil)
    }
    @Test func filesFromBeforeSyncingStillOpen() throws {
        let mac = Device(), phone = Device()
        try FileManager.default.createDirectory(at: phone.folder, withIntermediateDirectories: true)
        try Data(#"[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","write":"holon","heard":"Hold on","added":820000000}]"#.utf8).write(to: phone.folder.appending(path: "dictionary.json"))
        try Data(#"{"training":{"casual":{"samples":["yo"],"added":[],"removed":[]}}}"#.utf8).write(to: phone.folder.appending(path: "styles.json"))
        try Data(#"[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FE","say":"my link","text":"x","added":820000000}]"#.utf8).write(to: phone.folder.appending(path: "snippets.json"))
        try phone.sync(with: mac)
        #expect(mac.words.words.count == 1 && mac.styles[.casual]?.samples == ["yo"] && mac.snippets.items.count == 1)
    }
    /// Random changes on both sides, synced now and then, always end up equal.
    @Test func bothSidesAlwaysAgree() throws {
        var g = Seeded(state: 7)
        for _ in 0..<60 {
            let mac = Device(), phone = Device(); var t = -5000.0
            for _ in 0..<25 {
                let d = Bool.random(using: &g) ? mac : phone; t += Double(Int.random(in: 0...2, using: &g))
                switch Int.random(in: 0..<7, using: &g) {
                case 0, 1: d.words.add(write: "w\(Int.random(in: 0..<5, using: &g))", heard: Bool.random(using: &g) ? "h\(Int.random(in: 0..<3, using: &g))" : "", now: at(t))
                case 2: if let w = d.words.words.randomElement(using: &g) { d.words.delete(w.id, now: at(t)) }
                case 3: d.snippets.save(say: "say \(Int.random(in: 0..<3, using: &g))", text: "\(t)", id: d.snippets.items.randomElement(using: &g)?.id, now: at(t))
                case 4: if let s = d.snippets.items.randomElement(using: &g) { d.snippets.delete(s.id, now: at(t)) }
                case 5: d.styles.set(StyleKind.allCases.randomElement(using: &g)!, Training(samples: ["\(t)"]), now: at(t))
                default: try phone.sync(with: mac)
                }
            }
            #expect(SyncState.merge(mac.state, phone.state) == SyncState.merge(phone.state, mac.state))
            try phone.sync(with: mac); #expect(mac.state == phone.state)
            let before = mac.state; try phone.sync(with: mac); #expect(mac.state == before)
        }
    }
    @Test func nonsenseLengthsAreRefused() {
        #expect(SyncFrame.length(Data([0xff, 0xff, 0xff, 0xff])) == nil); #expect(SyncFrame.length(Data([0, 0, 0, 0])) == nil); #expect(SyncFrame.length(Data([0, 0])) == nil)
        #expect(throws: (any Error).self) { try SyncFrame.unpack(Data("{}".utf8)) }
    }
}
private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 { state = state &* 6364136223846793005 &+ 1442695040888963407; return state ^ (state >> 31) }
}
