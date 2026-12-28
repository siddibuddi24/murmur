import Foundation
import MurmurCore
import Speech

/// Parakeet, on the Neural Engine. Nothing leaves the Mac.
actor SpeechEngine {
    static let folder = URL.applicationSupportDirectory.appending(path: "Murmur/Models/parakeet-tdt-0.6b-v2", directoryHint: .isDirectory)
    static var isDownloaded: Bool { AsrModels.modelsExist(at: folder, version: .v2) }
    private var manager: AsrManager?
    private var loading: Task<AsrManager, Error>?

    /// The only network use in the app, and only if the model isn't on this Mac yet.
    func download(_ progress: @escaping @Sendable (Double) -> Void) async throws {
        try FileManager.default.createDirectory(at: Self.folder.deletingLastPathComponent(), withIntermediateDirectories: true)
        _ = try await AsrModels.download(to: Self.folder, version: .v2) { progress($0.fractionCompleted) }
    }

    @discardableResult func load() async throws -> AsrManager {
        if let manager { return manager }
        if let loading { return try await loading.value }
        let task = Task {
            let models = try await AsrModels.load(from: Self.folder, version: .v2)
            let m = AsrManager(config: ASRConfig(tdtConfig: TdtConfig(blankId: AsrModelVersion.v2.blankId), encoderHiddenSize: AsrModelVersion.v2.encoderHiddenSize))
            try await m.loadModels(models)
            // One silent run, so the first real dictation isn't the slow one.
            var warm = TdtDecoderState.make(decoderLayers: await m.decoderLayerCount)
            _ = try? await m.transcribe([Float](repeating: 0, count: 16_000), decoderState: &warm)
            return m
        }
        loading = task; defer { loading = nil }
        let m = try await task.value
        manager = m
        return m
    }

    private let spotter = WordSpotter(folder: folder.deletingLastPathComponent().appending(path: "parakeet-ctc-110m-coreml", directoryHint: .isDirectory))
    func listenFor(_ words: [Word], slang: Bool) async {
        do { try await spotter.listenFor(words, slang: slang) } catch { log.error("Word spotting: \(error)") }
    }
    func transcribe(_ samples: [Float]) async throws -> String {
        let h = try await hear(samples)
        return await spotter.fix(h.text, timings: h.timings, samples: h.samples)
    }

    struct Heard: Sendable { var text: String; var timings: [TokenTiming]; var samples: [Float] }
    func hear(_ samples: [Float]) async throws -> Heard {
        let m = try await load()
        // The model needs a second of audio; pad short words with silence.
        let padded = samples.count < 16_000 ? samples + [Float](repeating: 0, count: 16_000 - samples.count) : samples
        var state = TdtDecoderState.make(decoderLayers: await m.decoderLayerCount)
        let r = try await m.transcribe(padded, decoderState: &state)
        return Heard(text: r.text.trimmingCharacters(in: .whitespacesAndNewlines), timings: r.tokenTimings ?? [], samples: padded)
    }
}
