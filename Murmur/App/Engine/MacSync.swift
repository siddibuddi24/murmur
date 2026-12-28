import Foundation
import MurmurCore

/// Keeps the iPhone's words, snippets and styles the same as this Mac's. The
/// iPhone does the asking, so this only has to be open.
@MainActor @Observable final class MacSync {
    /// What is worth remembering between launches.
    private struct Saved: Codable { var last: Date?, phoneEnds: Date? }
    private(set) var state = SyncServer.State.off
    private(set) var connected = false
    private var saved: Saved
    var last: Date? { saved.last }
    /// When the iPhone app stops working unless it is renewed.
    var phoneEnds: Date? { saved.phoneEnds }
    @ObservationIgnored private var server: SyncServer?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let absorb: @MainActor (SyncState) -> SyncState
    private var file: URL { folder.appending(path: "sync.json") }

    init(folder: URL, absorb: @escaping @MainActor (SyncState) -> SyncState) {
        self.folder = folder; self.absorb = absorb
        saved = (try? Data(contentsOf: folder.appending(path: "sync.json"))).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
    }
    /// The key may arrive later, when renew.command is run for the first time.
    func start() {
        guard server == nil, timer == nil else { return }
        if open() { return }
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { if self?.open() == true { self?.timer?.invalidate(); self?.timer = nil } } }
    }
    func stop() { timer?.invalidate(); timer = nil; server?.stop(); server = nil }
    private func open() -> Bool {
        guard let key = SyncKey(file: folder.appending(path: "sync.key")) else { return false }
        connected = true
        let s = SyncServer(key, changed: { s in Task { @MainActor [weak self] in self?.state = s } }, answer: { [weak self] in await self?.answer($0) ?? SyncState() })
        server = s; s.start(); return true
    }
    private func answer(_ theirs: SyncState) -> SyncState {
        let mine = absorb(theirs)
        saved = Saved(last: Date(), phoneEnds: theirs.phoneEnds ?? saved.phoneEnds)
        if let d = try? JSONEncoder().encode(saved) { try? d.write(to: file, options: .atomic) }
        return mine
    }

    func status(on: Bool) -> String {
        if !connected { return "Not connected yet. Run the renew command once to connect it." }
        if !on { return "Off. Changes stay on this Mac." }
        if state == .denied { return "Turn on Murmur in System Settings, Privacy & Security, Local Network." }
        guard let last else { return "Open Murmur on your iPhone, on the same Wi-Fi." }
        return "Words, snippets and styles. Last synced \(last.friendly)."
    }
    var daysLeft: Int? { phoneEnds.map { Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: Calendar.current.startOfDay(for: $0)).day ?? 0 } }
}
extension Date {
    /// "today at 7:12 PM"
    var friendly: String {
        let f = DateFormatter(); f.doesRelativeDateFormatting = true; f.dateStyle = .medium; f.timeStyle = .short
        let s = f.string(from: self); return s.prefix(1).lowercased() == s.prefix(1) || !(Calendar.current.isDateInToday(self) || Calendar.current.isDateInYesterday(self)) ? s : s.prefix(1).lowercased() + s.dropFirst()
    }
}
