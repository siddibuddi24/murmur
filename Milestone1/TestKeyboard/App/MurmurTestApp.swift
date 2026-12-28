import AVFAudio
import CoreML
import MurmurCore
import Speech
import SwiftUI

@main struct MurmurTestApp: App { var body: some Scene { WindowGroup { SetupView() } } }

struct SetupView: View {
    @State private var mic = "Not asked yet"
    @State private var model = "Checking…"
    @State private var ready = false
    @State private var busy = false
    @State private var text = ""
    @State private var slang = "Checking…"
    @State private var list = WordList(file: Models.dictionary)
    @State private var words: [Word] = []
    @Environment(\.scenePhase) private var scene
    var body: some View {
        NavigationStack {
            Form {
                Section("Try it") {
                    TextField("Tap here, then switch with the globe key", text: $text, axis: .vertical).lineLimit(4...)
                    Text("The first load can take up to a minute. Then try it in Messages or Notes.").font(.footnote).foregroundStyle(.secondary)
                }
                Section("Dictionary") {
                    Text("Select a word in any app, then tap “Add to dictionary” on the Murmur keyboard.").font(.footnote).foregroundStyle(.secondary)
                    ForEach(words) { w in LabeledContent(w.write, value: w.heard.isEmpty ? "" : "instead of “\(w.heard)”") }
                        .onDelete { for i in $0 { list.delete(words[i].id) }; words = list.words }
                }
                Section("This app") {
                    LabeledContent("Microphone", value: mic)
                    LabeledContent("Speech model", value: model)
                    LabeledContent("Slang model", value: slang)
                    if !ready || slang.hasPrefix("Failed") { Button("Retry") { Task { await setUp() } } }
                }
                Section("Turn on the keyboard") {
                    Text("Settings › General › Keyboard › Keyboards › Add New Keyboard › Murmur Test. Then tap it and turn on Allow Full Access.")
                }
            }.navigationTitle("Murmur Test")
        }.onChange(of: text) { list = WordList(file: Models.dictionary); words = list.words }.onChange(of: scene, initial: true) { list = WordList(file: Models.dictionary); words = list.words; if scene == .active { Task { await setUp() } } }
    }
    /// Launched from the Mac to time a model load in a fresh process.
    func timeLoad(_ folder: URL) async {
        let config = MLModelConfiguration(); config.computeUnits = .cpuAndNeuralEngine
        let t0 = Date()
        do {
            _ = try await AsrModels.load(from: folder, configuration: config, version: Models.version)
            TestLog.add("app load", ["seconds": Date().timeIntervalSince(t0)])
        } catch { TestLog.add("app load", ["error": "\(error)"]) }
    }
    func setUp() async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        mic = await AVAudioApplication.requestRecordPermission() ? "Allowed" : "Off. Turn it on in Settings"
        guard let folder = Models.folder else { model = "App Group missing"; return }
        if !Models.isStaged {
            do {
                try FileManager.default.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
                _ = try await AsrModels.download(to: folder, version: Models.version) { p in
                    Task { @MainActor in if !ready { model = "Downloading \(Int(p.fractionCompleted * 100))% of 465 MB" } }
                }
            } catch { model = "Failed: \(error.localizedDescription)"; TestLog.add("download", ["error": "\(error)"]); return }
        }
        ready = Models.isStaged; model = ready ? "Ready" : "Incomplete"
        TestLog.add("app", ["mic": mic, "model": model])
        if !WordSpotter.isDownloaded(Models.spotter) {
            slang = "Downloading, about 105 MB"
            do { _ = try await CtcModels.download(to: Models.spotter) } catch { slang = "Failed: \(error.localizedDescription)"; TestLog.add("slang download", ["error": "\(error)"]) }
        }
        if WordSpotter.isDownloaded(Models.spotter) {
            slang = "Ready"
            // Left behind by an interrupted download.
            for end in ["partial", "partial.etag"] { try? FileManager.default.removeItem(at: Models.spotter.appendingPathComponent("AudioEncoder.mlmodelc/weights/weight.bin.\(end)")) }
        }
        TestLog.add("slang model", ["state": slang])
        if ready, ProcessInfo.processInfo.arguments.contains("-time-load") { await timeLoad(folder) }
    }
}
