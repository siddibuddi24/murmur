// Shared by the app and the keyboard: the folder and settings both can reach,
// logging, and memory measurement.

import Foundation
import MurmurCore
import Network
import Speech
import os

enum AppGroup {
    /// Set once in project.yml (APP_GROUP_ID) and passed through Info.plist,
    /// so the Swift code, both entitlements and both targets always agree.
    static let id: String = {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "AppGroupID") as? String, !id.isEmpty else {
            fatalError("AppGroupID missing from Info.plist")
        }
        return id
    }()

    static var container: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
    }
}

enum Models {
    /// The model the keyboard runs. Parakeet TDT v2 (English) had the lowest
    /// word error rate of every FluidAudio model in our tests and fits the
    /// keyboard's memory limit easily. See the README.
    static let version: AsrModelVersion = .v2

    /// The folder for `version` inside the App Group, named the way FluidAudio
    /// names it. AsrModels.download(to:) and load(from:) both take this folder.
    static var folder: URL? {
        AppGroup.container?
            .appendingPathComponent("Library/Application Support/Models", isDirectory: true)
            .appendingPathComponent(AsrModels.defaultCacheDirectory(for: version).lastPathComponent,
                                    isDirectory: true)
    }

    private static var base: URL { Store.folder }
    /// Hears slang and dictionary words on a second listen.
    static var spotter: URL { base.appendingPathComponent("Models/parakeet-ctc-110m-coreml", isDirectory: true) }

    static var isStaged: Bool {
        guard let folder else { return false }
        return AsrModels.modelsExist(at: folder, version: version)
    }
}

/// What the app and the keyboard both read and write. Either one can change a
/// file while the other is running, so read it again before using it.
enum Store {
    static var folder: URL { (AppGroup.container ?? .temporaryDirectory).appendingPathComponent("Library/Application Support", isDirectory: true) }
    static var dictionary: URL { folder.appendingPathComponent("dictionary.json") }
    static var styles: URL { folder.appendingPathComponent("styles.json") }
    static var snippets: URL { folder.appendingPathComponent("snippets.json") }
    /// The secret shared with the Mac. renew.command puts it here.
    static var syncKey: URL { folder.appendingPathComponent("sync.key") }
    private static var historyFile: URL { folder.appendingPathComponent("history.json") }
    static var history: History { History(file: historyFile, retention: retention) }

    private static let d = UserDefaults(suiteName: AppGroup.id) ?? .standard
    /// Nil writes what was said, only cleaned up.
    static var style: StyleKind? {
        get { d.string(forKey: "style").flatMap(StyleKind.init) }
        set { d.set(newValue?.rawValue, forKey: "style") }
    }
    static var cleanUp: Bool { get { d.object(forKey: "cleanUp") as? Bool ?? true } set { d.set(newValue, forKey: "cleanUp") } }
    static var retention: Retention { get { d.string(forKey: "retention").flatMap(Retention.init) ?? .week } set { d.set(newValue.rawValue, forKey: "retention") } }
    /// Only a keyboard with Full Access can write here, so this proves it is on.
    static var keyboardSeen: Date? { get { d.object(forKey: "keyboardSeen") as? Date } set { d.set(newValue, forKey: "keyboardSeen") } }

    static var lastSync: Date? { get { d.object(forKey: "lastSync") as? Date } set { d.set(newValue, forKey: "lastSync") } }

    static func readStyles() -> [StyleKind: Style] {
        let book = StyleBook(file: styles)
        return Dictionary(uniqueKeysWithValues: StyleKind.allCases.compactMap { k in book[k].map { (k, $0.style(k)) } })
    }
}

/// Swaps words, snippets and styles with the Mac, when it is on the same Wi-Fi.
enum MacLink {
    static var isSetUp: Bool { SyncKey(file: Store.syncKey) != nil }
    /// In the simulator a port in sync.port reaches a test copy on this Mac directly.
    private static var testAddress: NWEndpoint? {
        #if targetEnvironment(simulator)
        guard let s = try? String(contentsOf: Store.folder.appendingPathComponent("sync.port"), encoding: .utf8), let p = NWEndpoint.Port(s.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        return .hostPort(host: "127.0.0.1", port: p)
        #else
        return nil
        #endif
    }
    /// True if anything here changed.
    @MainActor static func sync() async throws -> Bool {
        guard let key = SyncKey(file: Store.syncKey) else { return false }
        func lists() -> (WordList, SnippetList, StyleBook) { (WordList(file: Store.dictionary), SnippetList(file: Store.snippets), StyleBook(file: Store.styles)) }
        let l = lists(); var mine = SyncState(l.0, l.1, l.2); mine.phoneEnds = Renewal.ends
        let theirs = try await SyncClient.exchange(mine, key, at: testAddress)
        // Read again: something may have been added while waiting.
        let (w, s, b) = lists(), m = SyncState.merge(SyncState(w, s, b), theirs), none = StyleKind.allCases.allSatisfy { b[$0] == nil }
        let a = w.take(m), c = s.take(m), e = b.take(m)
        // The first styles to arrive switch one on, the same as teaching one does.
        if e, none, Store.style == nil { Store.style = StyleKind.allCases.first { b[$0] != nil } }
        Store.lastSync = Date()
        return a || c || e
    }
}

/// Apple lets a free account's app run for 7 days after it is signed.
enum Renewal {
    static let ends: Date? = {
        guard let u = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"), let d = try? Data(contentsOf: u) else { return nil }
        let s = String(decoding: d, as: UTF8.self)
        guard let k = s.range(of: "<key>ExpirationDate</key>"), let a = s.range(of: "<date>", range: k.upperBound..<s.endIndex), let b = s.range(of: "</date>", range: a.upperBound..<s.endIndex) else { return nil }
        return ISO8601DateFormatter().date(from: String(s[a.upperBound..<b.lowerBound]))
    }()
    static var daysLeft: Int? { ends.flatMap { let c = Calendar.current; return c.dateComponents([.day], from: c.startOfDay(for: Date()), to: c.startOfDay(for: $0)).day } }
}

let log = Logger(subsystem: "app.murmur.phone", category: "asr")

enum Memory {
    /// phys_footprint in MB: what iOS's memory limit (jetsam) measures.
    static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return kr == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
    }

    /// "footprint 37.4 MB, limit ≈177 MB". Footprint plus the memory still
    /// available is the process's limit.
    static func summary() -> String {
        let footprint = footprintMB()
        let available = Double(os_proc_available_memory()) / 1_048_576
        return String(format: "footprint %.1f MB, limit ≈%.0f MB", footprint, footprint + available)
    }
}

/// Timings and memory, one JSON object per line, kept on this phone. Never
/// what was said.
enum Timings {
    static var file: URL { Store.folder.appendingPathComponent("timings.jsonl") }
    static func add(_ event: String, _ fields: [String: Any] = [:]) {
        var d = fields
        d["event"] = event; d["time"] = ISO8601DateFormatter().string(from: Date()); d["memory"] = Memory.summary()
        guard let line = try? JSONSerialization.data(withJSONObject: d, options: [.sortedKeys]) else { return }
        // Start again now and then instead of growing forever.
        if let size = try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int, size > 500_000 { try? FileManager.default.removeItem(at: file) }
        if !FileManager.default.fileExists(atPath: file.path) { FileManager.default.createFile(atPath: file.path, contents: nil) }
        guard let h = try? FileHandle(forWritingTo: file) else { return }
        defer { try? h.close() }
        _ = try? h.seekToEnd(); try? h.write(contentsOf: line + Data("\n".utf8))
    }
}
