import AVFAudio
import CoreML
import MurmurCore
import Speech
import SwiftUI

@main struct PhoneApp: App {
    @State private var phone = Phone()
    var body: some Scene { WindowGroup { HomeView().environment(phone).tint(Theme.accent) } }
}

/// What the app knows: whether everything is set up, and the files it shares
/// with the keyboard.
@MainActor @Observable final class Phone {
    enum Model: Equatable { case checking, downloading(Int), ready, failed(String) }
    private(set) var model = Model.checking
    private(set) var micAllowed = false
    private(set) var micDenied = false
    private(set) var keyboardOn = false
    private(set) var fullAccess = false
    private(set) var styles: [StyleKind: Style] = [:]
    private(set) var words: [Word] = []
    private(set) var items: [Dictation] = []
    private(set) var snippets: [Snippet] = []
    enum Link: Equatable { case notSetUp, looking, synced(Date), notFound, notAllowed, otherVersion }
    private(set) var link = Link.looking
    var cleanUp = Store.cleanUp { didSet { Store.cleanUp = cleanUp } }
    var retention = Store.retention { didSet { Store.retention = retention; items = Store.history.items } }
    @ObservationIgnored private var busy = false

    var isReady: Bool { model == .ready && micAllowed && keyboardOn && fullAccess }

    /// The keyboard may have changed anything since the app was last in front.
    func refresh() {
        styles = Store.readStyles(); words = WordList(file: Store.dictionary).words; items = Store.history.items; snippets = SnippetList(file: Store.snippets).items
        let mic = AVAudioApplication.shared.recordPermission
        micAllowed = mic == .granted; micDenied = mic == .denied
        let mine = (Bundle.main.bundleIdentifier ?? "") + ".keyboard"
        keyboardOn = (UserDefaults.standard.stringArray(forKey: "AppleKeyboards") ?? []).contains(mine)
        fullAccess = keyboardOn && Store.keyboardSeen != nil
    }

    // MARK: Setup

    func askForMic() async { _ = await AVAudioApplication.requestRecordPermission(); refresh() }
    /// The only time the app uses the internet: both speech models, once.
    func download() async {
        guard !busy, let folder = Models.folder else { return }
        busy = true; defer { busy = false }
        do {
            if !Models.isStaged {
                model = .downloading(0)
                try FileManager.default.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
                _ = try await AsrModels.download(to: folder, version: Models.version) { p in
                    Task { @MainActor in if case .downloading = self.model { self.model = .downloading(Int(p.fractionCompleted * 82)) } }
                }
            }
            if !WordSpotter.isDownloaded(Models.spotter) {
                model = .downloading(82)
                _ = try await CtcModels.download(to: Models.spotter)
                // Left behind by an interrupted download.
                for end in ["partial", "partial.etag"] { try? FileManager.default.removeItem(at: Models.spotter.appendingPathComponent("AudioEncoder.mlmodelc/weights/weight.bin.\(end)")) }
            }
            model = Models.isStaged ? .ready : .failed("The download is incomplete.")
        } catch { log.error("Download: \(error)"); model = .failed(error.localizedDescription) }
    }

    // MARK: Mac

    /// Keeps up with the Mac while the app is in front.
    func followMac() async {
        while !Task.isCancelled {
            await syncOnce()
            try? await Task.sleep(for: .seconds(4))
        }
    }
    private func syncOnce() async {
        guard MacLink.isSetUp else { link = .notSetUp; return }
        do { if try await MacLink.sync() { refresh() }; link = .synced(Date()) }
        catch SyncProblem.notAllowed { link = .notAllowed }
        catch SyncProblem.otherVersion { link = .otherVersion }
        catch { if !Task.isCancelled { link = .notFound } }
    }

    // MARK: Styles, dictionary, snippets, history

    func saveSnippet(_ say: String, _ text: String, id: UUID?) -> Bool { defer { refresh() }; return SnippetList(file: Store.snippets).save(say: say, text: text, id: id) != nil }
    func deleteSnippet(_ s: Snippet) { SnippetList(file: Store.snippets).delete(s.id); refresh() }

    func training(_ k: StyleKind) -> Training { StyleBook(file: Store.styles)[k] ?? Training() }
    func learn(_ k: StyleKind, _ t: Training) {
        StyleBook(file: Store.styles)[k] = t
        // The first style taught is switched on, so it does something at once.
        if styles.isEmpty { Store.style = k }
        refresh()
    }
    func addWord(_ write: String, heard: String) -> Bool { defer { refresh() }; return WordList(file: Store.dictionary).add(write: write, heard: heard) != nil }
    func deleteWord(_ w: Word) { WordList(file: Store.dictionary).delete(w.id); refresh() }
    func delete(_ d: Dictation) { Store.history.delete(d.id); refresh() }
    func mark(_ d: Dictation, wrong: String?) { Store.history.mark(d.id, wrong: wrong); refresh() }
    func deleteAll() { Store.history.deleteAll(); refresh() }
}
