// Shared by the app and the keyboard extension: the App Group, where the
// models and the word list live, logging, and memory measurement.

import Speech
import Foundation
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

    private static var base: URL { (AppGroup.container ?? .temporaryDirectory).appendingPathComponent("Library/Application Support", isDirectory: true) }
    static var dictionary: URL { base.appendingPathComponent("dictionary.json") }
    /// Hears slang and dictionary words on a second listen.
    static var spotter: URL { base.appendingPathComponent("Models/parakeet-ctc-110m-coreml", isDirectory: true) }

    static var isStaged: Bool {
        guard let folder else { return false }
        return AsrModels.modelsExist(at: folder, version: version)
    }
}

/// Logs go to the unified log. Watch them in Console.app (filter on the
/// subsystem) with the phone connected. Lines from the keyboard carry its
/// memory footprint, which is what the extension memory limit judges.
let log = Logger(subsystem: "murmur-test", category: "asr")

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

/// Test measurements, one JSON object per line, kept in the App Group on this phone.
enum TestLog {
    static var file: URL? {
        guard let root = AppGroup.container else { return nil }
        let new = root.appendingPathComponent("Library/Application Support/test-log.jsonl")
        // Earlier builds wrote to the group's top folder, which the Mac may not read.
        let old = root.appendingPathComponent("test-log.jsonl")
        if FileManager.default.fileExists(atPath: old.path), !FileManager.default.fileExists(atPath: new.path) {
            try? FileManager.default.moveItem(at: old, to: new)
        }
        return new
    }
    static func add(_ event: String, _ fields: [String: Any] = [:]) {
        var d = fields
        d["event"] = event; d["time"] = ISO8601DateFormatter().string(from: Date()); d["memory"] = Memory.summary()
        guard let file, let line = try? JSONSerialization.data(withJSONObject: d, options: [.sortedKeys]) else { return }
        if !FileManager.default.fileExists(atPath: file.path) { FileManager.default.createFile(atPath: file.path, contents: nil) }
        guard let h = try? FileHandle(forWritingTo: file) else { return }
        defer { try? h.close() }
        _ = try? h.seekToEnd(); try? h.write(contentsOf: line + Data("\n".utf8))
    }
}
