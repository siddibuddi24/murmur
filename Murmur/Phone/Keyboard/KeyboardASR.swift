// Adapted from github.com/tgrozier25/parakeet-keyboard (MIT, see LICENSE-parakeet-keyboard).
// Records and transcribes inside the keyboard extension.
//
// Recording: iOS refuses to let a keyboard extension open the microphone
// (the audio daemon logs that the process "is an extension and doesn't have
// entitlements to record audio"). WebKit doesn't have that problem: a hidden
// WKWebView calls getUserMedia, WebKit's media process records under the
// containing app's microphone permission, and the page posts PCM back to
// Swift. Technique from Hex (https://github.com/anomalyco/hex/pull/1999).
//
// Transcription: FluidAudio's Parakeet TDT v2, loaded from the App Group
// where the app downloaded it, on the Neural Engine (CPU if that load fails).
// Compiled CoreML weights are clean, file-backed memory, so they don't count
// against the extension's ~177 MB limit; the keyboard stays around 40-50 MB.

import Accelerate
import AVFAudio
import CoreML
import MurmurCore
import Speech
import UIKit
import WebKit

@MainActor
final class KeyboardASR {
    /// One engine per keyboard process: iOS can rebuild the view controller
    /// while the process lives, and the model should survive that.
    static let shared = KeyboardASR()

    /// A clip whose loudest 100 ms stays below this is silence (a dead or
    /// muted mic), and Parakeet invents filler for it ("Mm-hmm.", "Okay.").
    /// Across 60+ test clips: silence measured at most 0.00098, the quietest real
    /// speech (one quiet word) 0.0019.
    static let silenceRMS: Float = 0.0013

    /// RMS of the loudest 100 ms window (50% overlap). One click can't raise
    /// it and one short word does, unlike the clip's peak or overall RMS.
    static func loudestWindowRMS(_ x: [Float], rate: Double) -> Float {
        let n = max(1, Int(rate / 10))
        var best: Float = 0
        x.withUnsafeBufferPointer { b in
            guard let base = b.baseAddress else { return }
            let len = min(n, b.count)
            var i = 0
            repeat {
                var sumSq: Float = 0
                vDSP_svesq(base + i, 1, &sumSq, vDSP_Length(min(len, b.count - i)))
                best = max(best, sumSq / Float(len))
                i += max(1, n / 2)
            } while i + n <= b.count
        }
        return best.squareRoot()
    }

    /// Recordings stop themselves here. Bounds memory (48 kHz Float32 is
    /// ~0.2 MB/s, copied again at stop) and how long the mic can stay on if
    /// the keyboard is dismissed mid-recording and never comes back.
    static let maxRecordingSeconds: Double = 180

    enum Phase: Equatable { case idle, loading, recording, transcribing }
    enum Failure: Error, CustomStringConvertible {
        case noAppGroup, notDownloaded, notLoaded
        var description: String {
            switch self {
            case .noAppGroup: "App Group unavailable. Is Full Access on?"
            case .notDownloaded: "Model not downloaded. Open the app once."
            case .notLoaded: "Model not loaded"
            }
        }
    }

    private(set) var phase: Phase = .idle { didSet { onPhase?(phase) } }
    var isRecording: Bool { phase == .recording }
    var isBusy: Bool { phase != .idle }

    var onPhase: ((Phase) -> Void)?
    /// A short note for the person using the keyboard.
    var onNote: ((String) -> Void)?
    /// Receives each finished transcription. Set by the current view
    /// controller, so text lands in whichever keyboard view is live.
    var onText: ((String) -> Void)?
    /// No audio arrived, even after retrying with a fresh web view. Seen when
    /// the host app holds the audio session (e.g. a video is playing):
    /// getUserMedia then hangs without an error.
    var onMicUnavailable: (() -> Void)?

    /// For the status line.
    private(set) var preloadStartedAt: Date?
    private(set) var micRequestedAt: Date?
    private(set) var captureStartedAt: Date?
    private(set) var micAttempt = 1
    private(set) var lastResult: (words: Int, audioSeconds: Double, ms: Double)?

    private var manager: AsrManager?
    private var loadTask: Task<Void, Error>?
    private var capture: WebMicCapture?
    private weak var host: UIView?
    private var samples: [Float] = []
    private var sampleRate: Double = 48_000
    /// True once real (non-zero) audio has arrived, not merely when the page
    /// reports the mic open: over Bluetooth the page has reported "started"
    /// and then delivered nothing, or only exact zeros after an AirPod was
    /// removed.
    private var captureStarted = false
    private var stopRequested = false
    private var interruption: String?
    private var micWatchdog: Task<Void, Never>?
    private var stopWatchdog: Task<Void, Never>?
    private var unhealthyRebuilds = 0
    private var tappedAt: Date?
    /// The keyboard on screen. Text that finishes while there is none waits
    /// here, because the next one may open in a different chat.
    weak var showing: AnyObject?
    /// True in search and address boxes, where a style makes no sense.
    var isPlainField: (() -> Bool)?
    private(set) var waiting: (text: String, since: Date)?

    // MARK: - Dictionary

    private var list = WordList(file: Store.dictionary)
    private var styles: [StyleKind: Style] = [:]
    private var snippets: [Snippet] = []
    private var lastTry = Date.distantPast
    /// Something new came from the Mac.
    var onSynced: (() -> Void)?
    private let spotter = WordSpotter(folder: Models.spotter)
    /// After the speech model, so it never delays the first dictation.
    private func loadSpotter() async {
        let t0 = Date()
        #if targetEnvironment(simulator)
        let limit = 999.0 // the simulator has no limit and reports 0
        #else
        let limit = Double(os_proc_available_memory()) / 1_048_576
        #endif
        guard limit > 90 else { Timings.add("spotter", ["skipped": "only \(Int(limit)) MB left"]); return }
        do { try await spotter.listenFor(list.words, slang: true); Timings.add("spotter", ["seconds": Date().timeIntervalSince(t0), "downloaded": WordSpotter.isDownloaded(Models.spotter)]) }
        catch { Timings.add("spotter", ["error": "\(error)"]) }
    }
    func addWord(write: String, heard: String) -> Word? {
        // The app or the Mac may have changed the list since it was last read.
        list = WordList(file: Store.dictionary)
        guard let w = list.add(write: write, heard: heard) else { return nil }
        syncWithMac(now: true)
        Task { try? await spotter.listenFor(list.words, slang: true) }
        return w
    }

    /// The app may have changed these since the keyboard was last open.
    func readAgain() {
        let fresh = WordList(file: Store.dictionary), changed = fresh.words != list.words
        list = fresh; styles = Store.readStyles(); snippets = SnippetList(file: Store.snippets).items
        if changed, manager != nil { Task { try? await spotter.listenFor(list.words, slang: true) } }
    }
    /// Only once the app has synced, so the question about Local Network is
    /// asked there and never over someone's chat.
    func syncWithMac(now: Bool = false) {
        guard Store.lastSync != nil, now || Date().timeIntervalSince(lastTry) > 20 else { return }
        lastTry = Date()
        Task {
            let t = Date()
            do {
                let new = try await MacLink.sync()
                Timings.add("sync", ["ms": Int(Date().timeIntervalSince(t) * 1000), "changed": new])
                if new { readAgain(); onSynced?() }
            } catch { Timings.add("sync", ["ms": Int(Date().timeIntervalSince(t) * 1000), "problem": "\(error)"]) }
        }
    }
    func isTaught(_ k: StyleKind) -> Bool { styles[k] != nil }
    /// The chosen style, if it has been taught.
    var style: StyleKind? { Store.style.flatMap { styles[$0] == nil ? nil : $0 } }
    func takeWaiting() -> String? { defer { waiting = nil }; return waiting?.text }
    func dropOldWaiting() { if let w = waiting, Date().timeIntervalSince(w.since) > 600 { waiting = nil } }

    /// `note` is for the user; `message` goes to the log.
    private func status(_ message: String, note: String? = nil) {
        log.info("\(message, privacy: .public) [\(Memory.summary(), privacy: .public)]")
        Timings.add("status", ["message": message])
        if let note { onNote?(note) }
    }

    // MARK: - Loading

    /// Call when the keyboard appears: loads the model and builds the hidden
    /// recording page, so neither waits for the first tap.
    func preload(host: UIView) {
        guard phase == .idle else { return }
        self.host = host
        // A view controller rebuilt in the same process has a new host view;
        // a web view left in the old one hangs in getUserMedia. Rebuild it.
        if capture?.isHosted(in: host) != true { rebuildCapture(in: host) }
        guard manager == nil, loadTask == nil else {
            return
        }
        let t0 = Date()
        preloadStartedAt = t0
        status("Getting ready. You can already talk.")
        Task {
            do {
                try await ensureLoaded()
                status(String(format: "Ready (model loaded in %.1f s)", Date().timeIntervalSince(t0)))
                await loadSpotter()
            } catch {
                status("Load failed: \(error)", note: Models.isStaged ? "Couldn’t get ready. Close the keyboard and try again." : "Open the Murmur app to finish setup")
            }
            preloadStartedAt = nil
            onPhase?(phase)
        }
    }

    /// Loads once; concurrent callers share the same in-flight load.
    private func ensureLoaded() async throws {
        if manager != nil { return }
        if let loadTask { return try await loadTask.value }
        let task = Task {
            guard let folder = Models.folder else { throw Failure.noAppGroup }
            guard Models.isStaged else { throw Failure.notDownloaded }
            do {
                try await load(from: folder, units: .cpuAndNeuralEngine)
            } catch {
                // An ANE load has never failed in the keyboard, but CPU still
                // works if it ever does.
                status("Neural Engine load failed (\(error)); retrying on CPU")
                try await load(from: folder, units: .cpuOnly)
            }
        }
        loadTask = task
        defer { loadTask = nil }
        try await task.value
    }

    private func load(from folder: URL, units: MLComputeUnits) async throws {
        let config = MLModelConfiguration()
        config.computeUnits = units
        // The first load after an install compiles the model (tens of
        // seconds); CoreML caches it, and later loads take about a second.
        let models = try await AsrModels.load(from: folder, configuration: config, version: Models.version)
        let manager = AsrManager(config: ASRConfig(
            tdtConfig: TdtConfig(blankId: Models.version.blankId),
            encoderHiddenSize: Models.version.encoderHiddenSize))
        try await manager.loadModels(models)
        // One silent decode so the first real one isn't slower.
        var warm = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        _ = try? await manager.transcribe([Float](repeating: 0, count: 16_000), decoderState: &warm)
        self.manager = manager
    }

    // MARK: - Recording

    func start(host: UIView) {
        guard phase == .idle else { return }
        tappedAt = Date()
        // Listen at once. If the speech model is still loading, it finishes
        // while the user talks and transcribe() waits for whatever is left.
        if manager == nil { Task { try? await ensureLoaded() } }
        if Store.cleanUp { AppleRewriter.warmUp() }
        do {
            samples.removeAll(keepingCapacity: true)
            self.host = host
            // The view controller can be rebuilt while we were busy, which
            // skips preload's rebuild; a web view left in the old view hangs.
            if capture?.isHosted(in: host) != true { rebuildCapture(in: host) }
            phase = .recording
            captureStarted = false
            stopRequested = false
            interruption = nil
            captureStartedAt = nil
            micRequestedAt = Date()
            micAttempt = 1
            #if targetEnvironment(simulator)
            if useTestClip() { return }
            #endif
            capture?.start()
            armMicWatchdog(attempt: 1)
        }
    }

    #if targetEnvironment(simulator)
    /// Tests: a clip in the App Group stands in for the microphone.
    private var testClip = false
    private func useTestClip() -> Bool {
        testClip = false
        let url = Store.folder.appendingPathComponent("test.wav")
        guard let f = try? AVAudioFile(forReading: url), let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)), (try? f.read(into: b)) != nil else { return false }
        samples = Array(UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength))); sampleRate = f.processingFormat.sampleRate
        captureStarted = true; captureStartedAt = Date(); testClip = true
        return true
    }
    #endif

    /// Throws the recording away.
    func cancel() {
        guard isRecording else { return }
        micWatchdog?.cancel(); stopWatchdog?.cancel()
        capture?.stop()
        // A late "stopped" from the page finds the phase idle and is ignored.
        samples.removeAll(); phase = .idle
        status("Cancelled")
    }

    /// Stops recording; the text arrives through onText.
    func stop() {
        guard isRecording, !stopRequested else { return }
        #if targetEnvironment(simulator)
        if testClip { transcribe(); return }
        #endif
        stopRequested = true
        micWatchdog?.cancel()
        capture?.stop()
        guard captureStarted else {
            // Stopped before any audio arrived: the page releases the mic,
            // and there's nothing to transcribe.
            samples.removeAll()
            phase = .idle
            status("Stopped before the mic opened")
            return
        }
        // The page confirms with "stopped". If it never does, transcribe what
        // arrived rather than stay stuck in Listening.
        stopWatchdog?.cancel()
        stopWatchdog = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, !Task.isCancelled, self.isRecording else { return }
            log.info("No stop confirmation from the page in 2 s; transcribing what arrived")
            self.transcribe()
        }
    }

    /// No audio 2.5 s after the request (getUserMedia never resolved, or it
    /// did and nothing arrived). First time: a fresh web view. Second: give up.
    private func armMicWatchdog(attempt: Int) {
        micWatchdog?.cancel()
        micWatchdog = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(2500))
            guard let self, !Task.isCancelled, self.isRecording, !self.captureStarted, !self.stopRequested else { return }
            if attempt == 1 {
                self.retryMic("No audio in 2.5 s")
            } else {
                self.capture?.stop()
                self.samples.removeAll()
                self.phase = .idle
                self.status("Mic unavailable")
                self.onMicUnavailable?()
            }
        }
    }

    /// Second and last attempt: a fresh web view, a new session, and the
    /// watchdog again. Stale messages from the old page are ignored.
    private func retryMic(_ reason: String) {
        guard let host else { return }
        status("\(reason); retrying with a fresh recorder")
        micAttempt = 2
        samples.removeAll(keepingCapacity: true)
        rebuildCapture(in: host)
        micRequestedAt = Date()
        capture?.start()  // runs once the fresh page has loaded
        armMicWatchdog(attempt: 2)
    }

    private func rebuildCapture(in host: UIView) {
        capture?.tearDown()
        let fresh = WebMicCapture(host: host)
        fresh.onEvent = { [weak self] event in self?.handle(event) }
        capture = fresh
    }

    private func handle(_ event: WebMicCapture.Event) {
        switch event {
        case .started(let rate, let getUserMediaMs):
            guard isRecording else { return }
            guard rate > 0 else {
                // A context created mid route change; it never delivers audio.
                if !stopRequested, micAttempt == 1 { micWatchdog?.cancel(); retryMic("Mic opened at 0 Hz") }
                return
            }
            sampleRate = rate
            let fromTap = tappedAt.map { Date().timeIntervalSince($0) * 1000 } ?? -1
            status(String(format: "Mic open at %d Hz (getUserMedia %.0f ms, tap to mic %.0f ms)",
                          Int(rate), getUserMediaMs, fromTap))
        case .info(let message):
            log.info("Page: \(message, privacy: .public)")
        case .healthy:
            unhealthyRebuilds = 0
        case .unhealthy:
            // The page didn't answer its health check; a page like that is
            // the one whose getUserMedia later hangs. Rebuild while idle.
            guard phase == .idle, unhealthyRebuilds < 3, let host else { return }
            unhealthyRebuilds += 1
            log.info("Recording page failed its health check; rebuilding (#\(self.unhealthyRebuilds))")
            rebuildCapture(in: host)
        case .samples(let chunk):
            guard isRecording else { return }
            if !captureStarted {
                // Exact zeros are a dead capture, not a quiet room; the
                // watchdog retries if nothing else arrives.
                guard chunk.contains(where: { $0 != 0 }) else { return }
                captureStarted = true
                captureStartedAt = Date()
                micWatchdog?.cancel()
            }
            samples.append(contentsOf: chunk)
            if !stopRequested, Double(samples.count) >= Self.maxRecordingSeconds * sampleRate {
                status(String(format: "Reached the %.0f-minute limit", Self.maxRecordingSeconds / 60))
                stop()
            }
        case .interrupted(let reason):
            // The mic track ended (input lost). The page
            // stops itself and reports "stopped", which transcribes what
            // arrived. Before any audio, it's a failed start: retry once.
            guard isRecording else { return }
            log.info("Mic interrupted: \(reason, privacy: .public)")
            if !captureStarted, !stopRequested, micAttempt == 1 {
                micWatchdog?.cancel()
                retryMic("Mic ended before any audio")
            } else {
                interruption = reason
            }
        case .stopped:
            transcribe()
        case .failed(let message):
            guard isRecording else { return }
            micWatchdog?.cancel()
            phase = .idle
            status("Mic error: \(message)", note: "The mic didn’t start. Tap to try again.")
        case .processTerminated:
            capture?.tearDown()
            capture = nil
            if isRecording, captureStarted {
                status("Recorder stopped unexpectedly; transcribing what arrived")
                transcribe()
            } else if isRecording {
                micWatchdog?.cancel()
                phase = .idle
                status("Recorder stopped unexpectedly", note: "The mic didn’t start. Tap to try again.")
            } else {
                // iOS reclaims WebKit's process while the keyboard is hidden.
                // The next appearance or tap builds a fresh page.
                log.info("WebKit process ended while idle; rebuilding on next use")
            }
        }
    }

    // MARK: - Transcription

    private func transcribe() {
        stopWatchdog?.cancel()
        micWatchdog?.cancel()
        // Only a live recording can be transcribed; a late "stopped" from an
        // earlier page must not touch a newer phase.
        guard phase == .recording else { return }
        lastResult = nil
        let seconds = Double(samples.count) / sampleRate
        // Parakeet rejects empty audio, and a fraction of a second is a stray
        // tap, not speech.
        guard seconds >= 0.3 else {
            samples.removeAll()
            phase = .idle
            status(interruption == nil ? "Too short to transcribe" : "Mic interrupted", note: "Didn’t hear anything")
            return
        }
        guard Self.loudestWindowRMS(samples, rate: sampleRate) >= Self.silenceRMS else {
            samples.removeAll()
            phase = .idle
            status("No speech heard", note: "Didn’t hear anything")
            return
        }
        phase = .transcribing
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))
        else { samples.removeAll(); phase = .idle; return }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { src in
            if let base = src.baseAddress { buffer.floatChannelData![0].update(from: base, count: samples.count) }
        }
        samples.removeAll()
        Task {
            let stopped = Date()
            do {
                try await ensureLoaded()
                guard let manager = self.manager else { throw Failure.notLoaded }
                let t0 = Date()
                let waited = Int(t0.timeIntervalSince(stopped) * 1000)
                // Parakeet wants 16 kHz; WebKit records at the device rate.
                var samples16k = try AudioConverter().resampleBuffer(buffer)
                // The model needs a second of audio; pad short words with silence.
                if samples16k.count < 16_000 { samples16k += [Float](repeating: 0, count: 16_000 - samples16k.count) }
                var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
                let result = try await manager.transcribe(samples16k, decoderState: &state)
                // Slang and the dictionary, before the clean-up sees it.
                let text = await spotter.fix(result.text.trimmingCharacters(in: .whitespacesAndNewlines), timings: result.tokenTimings ?? [], samples: samples16k)
                let ms = Date().timeIntervalSince(t0) * 1000
                if !text.isEmpty { lastResult = (text.split(whereSeparator: \.isWhitespace).count, seconds, ms) }
                status(String(format: "Transcribed %.1f s of audio in %.0f ms", seconds, ms))
                guard !text.isEmpty else { phase = .idle; status("Nothing recognised", note: "Didn’t hear anything"); return }
                let t1 = Date()
                let clean = Store.cleanUp ? await Self.cleaned(text) : text
                let cleanMs = Int(Date().timeIntervalSince(t1) * 1000)
                // Chosen now, so the style can still be changed while talking.
                let plain = isPlainField?() ?? false, kind = plain ? nil : style
                // The clean-up may undo a spelling the user chose.
                let own = Rules.apply(list.words, to: clean), words = list.words
                // The dictionary may have respelled a snippet's phrase, so listen for that too.
                let ready = snippets.flatMap { s in let r = Rules.apply(words, to: s.say); return r == s.say ? [s] : [s, Snippet(say: r, text: s.text)] }
                var final = Snippets.apply(ready, to: own) { t in kind.flatMap { styles[$0] }?.apply(to: t, keep: words.map(\.write)) ?? t }
                if plain, final.hasSuffix(".") { final.removeLast() }
                let total = Int(Date().timeIntervalSince(stopped) * 1000), live = showing != nil && onText != nil
                Store.history.add(Dictation(app: "", text: final, typed: live, milliseconds: total, seconds: seconds, spoken: final == text ? nil : text, style: kind))
                phase = .idle
                if live { onText?(final) } else { waiting = (final, Date()) }
                Timings.add("total", ["stopToTextMs": total, "waitedForModelMs": waited, "cleanUpMs": cleanMs, "audioSeconds": seconds, "style": kind?.rawValue ?? "none"])
            } catch {
                // Idle first, so the view shows the message (it ignores
                // status while transcribing).
                phase = .idle
                status("Transcription failed: \(error)", note: Models.isStaged ? "Couldn’t write that down. Try again." : "Open the Murmur app to finish setup")
            }
        }
    }
}

// MARK: - Clean-up, the same as on the Mac

extension KeyboardASR {
    /// Plain rules do most of it. Apple's model is asked only about sentences
    /// where the speaker changed their mind, and if it is slow, missing or
    /// wrong, the speaker's own words stay.
    static func cleaned(_ spoken: String) async -> String {
        var ask: (@Sendable (String) async throws -> String)?
        if AppleRewriter.isAvailable { ask = { s in try await AppleRewriter.rewrite(s, limit: .seconds(5)) } }
        let r: Cleanup.Result = await Cleanup.run(spoken, model: ask)
        // Reasons only, never what was said.
        if !r.edits.isEmpty { Timings.add("clean-up", ["edits": r.edits.map { String(($0.refused ?? "used").prefix { $0 != ":" }) }]) }
        return r.text
    }
}

// MARK: - Microphone capture through WebKit

/// getUserMedia in a 2×2 pt, nearly transparent WKWebView. Float32 PCM comes
/// back as base64 through a script message handler. Every recording gets a
/// session number, and messages from an older session are dropped, so a late
/// reply from a stopped recording can't end or feed a newer one.
@MainActor
private final class WebMicCapture: NSObject, WKUIDelegate, WKNavigationDelegate, WKScriptMessageHandler {
    enum Event {
        case started(sampleRate: Double, getUserMediaMs: Double)
        case info(String)
        case healthy
        case unhealthy
        case samples([Float])
        case interrupted(String)
        case stopped
        case failed(String)
        case processTerminated
    }

    var onEvent: ((Event) -> Void)?
    private let webView: WKWebView
    private var loaded = false
    private var startWhenLoaded = false
    private var answeredHealthCheck = false
    private var session = 0

    init(host: UIView) {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = .nonPersistent()
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 2, height: 2), configuration: config)
        super.init()
        config.userContentController.add(WeakHandler(self), name: "mic")
        webView.uiDelegate = self
        webView.navigationDelegate = self
        webView.isUserInteractionEnabled = false
        webView.accessibilityElementsHidden = true
        webView.alpha = 0.02  // must stay in the view hierarchy, so not hidden or 0
        host.addSubview(webView)
        // getUserMedia needs a secure origin; the page is inline, so any
        // https base URL works.
        webView.loadHTMLString(Self.page, baseURL: URL(string: "https://keyboard.local/"))
    }

    func isHosted(in host: UIView) -> Bool { webView.superview === host }

    func start() {
        session += 1
        guard loaded else { startWhenLoaded = true; return }
        webView.evaluateJavaScript("micStart(\(session))")
    }

    func stop() {
        startWhenLoaded = false
        webView.evaluateJavaScript("micStop()")
    }

    func tearDown() {
        onEvent = nil
        startWhenLoaded = false
        webView.stopLoading()
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "mic")
        webView.removeFromSuperview()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded = true
        // Warm up before the first tap: create the AudioContext and list
        // devices, which starts WebKit's media process without opening the
        // mic. This cut the first getUserMedia from ~1.9 s to ~0.5 s.
        webView.evaluateJavaScript("micWarm(); prewarmDevices()")
        // A page whose device listing doesn't answer within a second was, in
        // testing, the one whose getUserMedia later hung.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let self, !self.answeredHealthCheck, self.onEvent != nil else { return }
            self.onEvent?(.unhealthy)
        }
        if startWhenLoaded { startWhenLoaded = false; webView.evaluateJavaScript("micStart(\(session))") }
    }

    /// The page asks for the mic; grant it. The actual permission check is
    /// the containing app's microphone permission.
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        decisionHandler(type == .microphone ? .grant : .deny)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loaded = false
        onEvent?(.processTerminated)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        // Session-scoped messages from an earlier recording are stale.
        if let from = body["session"] as? Int, from != session { return }
        switch type {
        case "started":
            onEvent?(.started(sampleRate: (body["rate"] as? Double) ?? 48_000,
                              getUserMediaMs: (body["gumMs"] as? Double) ?? -1))
        case "info":
            onEvent?(.info((body["message"] as? String) ?? ""))
        case "devices":
            answeredHealthCheck = true
            onEvent?(.healthy)
        case "pcm":
            guard let b64 = body["data"] as? String, let data = Data(base64Encoded: b64) else { return }
            onEvent?(.samples(data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }))
        case "interrupted":
            onEvent?(.interrupted((body["reason"] as? String) ?? "unknown"))
        case "stopped":
            onEvent?(.stopped)
        case "error":
            onEvent?(.failed((body["message"] as? String) ?? "unknown"))
        default:
            break
        }
    }

    private static let page = """
    <!doctype html><meta charset="utf-8"><script>
    let ctx = null, stream, src, node, on = false, session = 0;
    const post = (m) => webkit.messageHandlers.mic.postMessage(m);
    const release = (s) => s.getTracks().forEach((t) => t.stop());
    // A suspended AudioContext doesn't open the mic (no orange dot).
    function micWarm() {
      if (ctx) return;
      try { ctx = new AudioContext(); if (ctx.state === "running") ctx.suspend(); } catch (e) { ctx = null; }
    }
    // A context pre-warmed before AirPods connected or disconnected can come
    // up at 0 Hz and deliver nothing. Rebuild it when devices change.
    function rewarm() {
      if (on || !ctx) return;
      const c = ctx; ctx = null;
      c.close().catch(() => {});
      micWarm();
    }
    navigator.mediaDevices.addEventListener("devicechange", rewarm);
    function rewarm_now() { const c = ctx; ctx = null; c.close().catch(() => {}); }
    function prewarmDevices() {
      navigator.mediaDevices.enumerateDevices()
        .then(() => post({ type: "devices" }))
        .catch((e) => post({ type: "info", message: "enumerateDevices failed: " + e }));
    }
    // The input went away: stop, say why, and let micStop's "stopped"
    // deliver what was captured.
    function interrupted(s, reason) {
      if (!on || session !== s) return;
      post({ type: "interrupted", session: s, reason: reason });
      micStop();
    }
    async function micStart(s) {
      if (on) return;
      on = true; session = s;
      const t0 = performance.now();
      let gumMs = 0;
      try {
        if (ctx && !(ctx.sampleRate > 0)) rewarm_now();
        micWarm();
        // Request the mic and resume the context in parallel.
        const gum = navigator.mediaDevices.getUserMedia({ audio: { channelCount: 1,
          echoCancellation: false, noiseSuppression: false, autoGainControl: false } })
          .then((m) => { gumMs = performance.now() - t0; return m; });
        let m;
        try { [m] = await Promise.all([gum, ctx.resume()]); }
        catch (err) { gum.then(release, () => {}); throw err; }  // never leave a late stream open
        // Stopped (or restarted) while getUserMedia was pending: release it.
        if (!on || session !== s) { release(m); return; }
        stream = m;
        const track = stream.getAudioTracks()[0];
        if (track) track.onended = () => interrupted(s, "track ended");
        // Logged only: stopping on context changes could cut off a recording
        // when the user briefly switches apps.
        ctx.onstatechange = () => { if (ctx && on && session === s) post({ type: "info", session: s, message: "audio context " + ctx.state }); };
        src = ctx.createMediaStreamSource(stream);
        node = ctx.createScriptProcessor(4096, 1, 1);
        node.onaudioprocess = (e) => {
          if (!on || session !== s) return;
          const f = new Float32Array(e.inputBuffer.getChannelData(0));
          const b = new Uint8Array(f.buffer); let str = "";
          for (let i = 0; i < b.length; i += 0x8000) str += String.fromCharCode.apply(null, b.subarray(i, i + 0x8000));
          post({ type: "pcm", session: s, data: btoa(str) });
        };
        src.connect(node); node.connect(ctx.destination);
        post({ type: "started", session: s, rate: ctx.sampleRate, gumMs: gumMs });
      } catch (err) {
        if (!on || session !== s) return;  // stopped while starting: not an error
        on = false;
        post({ type: "error", session: s, message: String(err && (err.name + ": " + err.message) || err) });
      }
    }
    async function micStop() {
      // Only a recording that actually opened the mic reports "stopped".
      const was = on && !!stream, s = session;
      // Take this recording's objects off the globals before awaiting: a
      // start that arrives during close() must get a fresh context, and
      // must not have its stream cleared when this one finishes.
      const c = ctx, st = stream, sr = src, n = node;
      on = false; ctx = null; stream = src = node = null;
      if (c) c.onstatechange = null;
      try { n && n.disconnect(); sr && sr.disconnect(); } catch (e) {}
      if (st) release(st);
      if (c) { try { await c.close(); } catch (e) {} }
      if (was) post({ type: "stopped", session: s });
      micWarm();
    }
    </script>
    """
}

/// WKUserContentController retains its handlers; this breaks the cycle.
private final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        target?.userContentController(c, didReceive: m)
    }
}
