import AppKit
import AVFoundation
import MurmurCore

/// The whole dictation: key → microphone → speech model → text at the cursor.
@MainActor @Observable final class Dictator {
    enum Offer { case undo, fixMicrophone, retry, undoEdit }
    enum Pill: Equatable { case hidden, listening, asking, handsFree(Date), writing, editing, prompting, note(String), offer(String, String, Offer) }
    enum Model: Equatable { case missing, downloading(Double), loading, ready, failed(String) }
    static let bars = 16
    static let longest: TimeInterval = 600

    private(set) var pill = Pill.hidden
    private(set) var levels = [Float](repeating: 0, count: bars)
    private(set) var model = Model.loading
    private(set) var items: [Dictation] = []
    private(set) var micAllowed = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    private(set) var accessAllowed = AXIsProcessTrusted()
    private(set) var isPaused = false
    let settings: Settings
    let history: History
    let list: WordList
    private(set) var words: [Word] = []
    let book: StyleBook
    /// The styles learned so far, and the last blind test.
    private(set) var styles: [StyleKind: Style] = [:]
    private(set) var blindResult: BlindResult?
    let snippets: SnippetList
    private(set) var phrases: [Snippet] = []
    /// The text waiting in the "Add to dictionary" box.
    @ObservationIgnored var askAboutWord: ((String) -> Void)?

    @ObservationIgnored private var gesture = KeyGesture()
    @ObservationIgnored private let keys = KeyListener()
    @ObservationIgnored private let recorder = Recorder()
    @ObservationIgnored private let speech = SpeechEngine()
    @ObservationIgnored private let inserter = Inserter()
    @ObservationIgnored private var hide: Task<Void, Never>?
    @ObservationIgnored private var limit: Task<Void, Never>?
    @ObservationIgnored private var kept: [Float] = []
    @ObservationIgnored private var recording = false
    @ObservationIgnored private var busy = false
    /// The recording is an instruction for the selected text, not a dictation.
    @ObservationIgnored private var forEdit = false
    @ObservationIgnored private var changedIn: pid_t?

    init(settings: Settings, history: History, list: WordList, book: StyleBook, snippets: SnippetList) {
        self.settings = settings; self.history = history; self.list = list; self.book = book; self.snippets = snippets; phrases = snippets.items; items = history.items; words = list.words
        readStyles()
        keys.onAddWord = { [weak self] in self?.addSelection() }
        keys.onPrompt = { [weak self] in self?.makePrompt() }
        keys.onEvent = { [weak self] in self?.key($0, $1, $2) }
        keys.onPasteLast = { [weak self] in self?.pasteLast() }
        recorder.onLevel = { [weak self] in self?.level($0) }
        recorder.onFailure = { [weak self] error in
            log.error("Recorder: \(error)")
            guard let self, self.recording else { return }
            self.end(); self.show(.note("No microphone found"), for: 3)
        }
    }

    func start() {
        keys.use(settings.talkKey, edit: settings.editKey, prompts: settings.promptKey)
        refreshPermissions()
        Task { await loadModel() }
        // Accessibility gives no notice when it is switched on, so look.
        Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refreshPermissions() } }
    }
    func refreshPermissions() {
        let mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized, access = AXIsProcessTrusted()
        if mic != micAllowed { micAllowed = mic }
        if access != accessAllowed { accessAllowed = access }
        if access, !isPaused, !keys.isRunning { keys.start() }
    }
    func loadModel() async {
        do {
            if !SpeechEngine.isDownloaded {
                model = .downloading(0)
                try await speech.download { p in Task { @MainActor [weak self] in if case .downloading = self?.model { self?.model = .downloading(p) } } }
            }
            model = .loading
            try await speech.load(); model = .ready
            await speech.listenFor(words, slang: settings.slang)
        } catch { log.error("Speech model: \(error)"); model = .failed(error.localizedDescription) }
    }

    // MARK: Controls outside the key

    func talkKeyChanged() { keys.use(settings.talkKey, edit: settings.editKey, prompts: settings.promptKey); gesture.reset() }
    func togglePause() {
        isPaused.toggle()
        if isPaused { if recording { cancel(offer: false) }; keys.stop() } else { keys.start() }
    }
    func startHandsFree() {
        guard !recording, !busy else { return }
        forEdit = false
        guard begin() else { return }
        gesture.startHandsFree(); pill = .handsFree(Date())
    }
    func finishFromPill() { gesture.reset(); finish() }
    func cancelFromPill() { gesture.reset(); cancel(offer: true) }
    func pasteLast() {
        guard let d = history.last else { show(.note("Nothing to paste yet"), for: 2); return }
        Task {
            await keysUp()
            if !(await inserter.insert(d.text)) { show(.note("No text box here. Copied instead."), for: 3) }
        }
    }
    func copy(_ d: Dictation, spoken: Bool = false) { inserter.copy(spoken ? d.spoken ?? d.text : d.text) }
    func delete(_ d: Dictation) { history.delete(d.id); items = history.items }
    func mark(_ d: Dictation, wrong: String?) { history.mark(d.id, wrong: wrong); items = history.items }
    func deleteAll() { history.deleteAll(); items = [] }
    func retentionChanged() { history.retention = settings.retention; items = history.items }
    func take(_ offer: Offer) {
        switch offer {
        case .undo, .retry: let s = kept; kept = []; process(s, released: Date())
        case .undoEdit: pill = .hidden; if !inserter.undo(in: changedIn) { show(.note("Go back to that app and press ⌘Z"), for: 3) }
        case .fixMicrophone:
            pill = .hidden
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
        }
    }

    // MARK: Style

    private func readStyles() {
        for k in StyleKind.allCases { styles[k] = book[k].map { $0.style(k) } }
        blindResult = book.test
    }
    func learn(_ k: StyleKind, _ t: Training?) { book[k] = t; readStyles() }
    func finished(_ t: BlindTest) { book.test = BlindResult(date: Date(), right: t.right, total: t.rounds.count); readStyles() }
    var keep: [String] { words.map(\.write) }
    /// The style picked by hand. One that isn't taught yet counts as none.
    var active: StyleKind? { settings.style.flatMap { styles[$0] == nil ? nil : $0 } }
    /// The style for whatever is in front.
    func style(for app: String, _ url: URL?) -> StyleKind? {
        guard settings.styleByApp else { return active }
        return AppStyles.style(app: app, url: url, chosen: settings.appStyles, elsewhere: settings.styleElsewhere).flatMap { styles[$0] == nil ? nil : $0 }
    }

    // MARK: Sync

    /// Takes in what the iPhone has, and returns everything both now share.
    func absorb(_ theirs: SyncState) -> SyncState {
        let m = SyncState.merge(SyncState(list, snippets, book), theirs)
        if list.take(m) { wordsChanged() }
        if snippets.take(m) { phrases = snippets.items }
        if book.take(m) { styles = [:]; readStyles() }
        return SyncState(list, snippets, book)
    }

    // MARK: Snippets

    @discardableResult func saveSnippet(_ say: String, _ text: String, id: UUID? = nil) -> Bool { let ok = snippets.save(say: say, text: text, id: id) != nil; phrases = snippets.items; return ok }
    func deleteSnippet(_ s: Snippet) { snippets.delete(s.id); phrases = snippets.items }

    // MARK: Dictionary

    func addSelection() {
        Task {
            await keysUp()
            guard let s = await inserter.selection(), !WordList.tidy(s).isEmpty else { show(.note("Select a word first"), for: 3); return }
            guard WordList.tidy(s).count <= 60 else { show(.note("Select just the word"), for: 3); return }
            askAboutWord?(s)
        }
    }
    /// `selection` is the exact text still selected in the app, so it can be fixed too.
    @discardableResult func addWord(_ write: String, heard: String, selection: String? = nil) -> Bool {
        guard let w = list.add(write: write, heard: heard) else { return false }
        wordsChanged()
        if let selection {
            Task {
                // Wait for the box to close and the app to have its keyboard back.
                try? await Task.sleep(for: .milliseconds(120))
                let fixed = Rules.apply([w], to: selection)
                if fixed != selection { await inserter.replaceSelection(selection, with: fixed) }
                show(.note("Added “\(w.write)”"), for: 2.5)
            }
        }
        return true
    }
    func deleteWord(_ w: Word) { list.delete(w.id); wordsChanged() }
    func wordsChanged() { words = list.words; let w = words, on = settings.slang; Task { await speech.listenFor(w, slang: on) } }
    /// ⌃⌘ must be up before sending ⌘C or ⌘V, or the app sees a different shortcut.
    private func keysUp() async {
        // The keys themselves: modifierFlags can stay "down" after our own ⌘V.
        let held: [CGKeyCode] = [54, 55, 58, 59, 61, 62]
        for _ in 0..<40 { guard held.contains(where: { CGEventSource.keyState(.hidSystemState, key: $0) }) else { return }; try? await Task.sleep(for: .milliseconds(25)) }
    }

    // MARK: Dictating

    private func key(_ e: KeyGesture.Event, _ role: KeyListener.Role?, _ t: TimeInterval) {
        if let role {
            // While one key is recording, the other one does nothing.
            if recording, (role == .edit) != forEdit { return }
            if e == .down, !recording {
                if (role == .edit) != forEdit { gesture.reset() }
                forEdit = role == .edit
            }
        }
        gesture.allowsHandsFree = settings.handsFree && !forEdit; gesture.strict = forEdit
        switch gesture.handle(e, at: t) {
        case .begin: if !begin() { gesture.reset() }
        case .handsFree: pill = .handsFree(Date())
        case .finish: finish()
        case .discard: end(); recorder.stop { _ in }
        case .cancel: cancel(offer: true)
        case nil: break
        }
    }

    private func begin() -> Bool {
        guard !busy, !recording else { return false }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: break
        case .notDetermined: AVCaptureDevice.requestAccess(for: .audio) { _ in Task { @MainActor in self.refreshPermissions() } }; return false
        default: show(.offer("Microphone is off", "Fix", .fixMicrophone), for: 6); return false
        }
        recording = true; keys.setRecording(true); hide?.cancel(); pill = .hidden
        levels = [Float](repeating: 0, count: Self.bars)
        recorder.start(device: settings.microphone)
        if settings.cleanUp { AppleRewriter.warmUp() }
        if forEdit { AppleEditor.warmUp() }
        Task {
            // A quick tap shouldn't flash the pill. Shortcuts with ⌘ take a little longer.
            try? await Task.sleep(for: .milliseconds(forEdit ? 280 : 140))
            guard recording, pill == .hidden else { return }
            pill = forEdit ? .asking : .listening
            if settings.sound { NSSound(named: "Tink")?.play() }
        }
        limit = Task { try? await Task.sleep(for: .seconds(Self.longest)); if !Task.isCancelled, recording { finishFromPill() } }
        return true
    }
    private func end() { recording = false; keys.setRecording(false); limit?.cancel(); pill = .hidden }

    private func finish() {
        guard recording else { return }
        let released = Date(), edit = forEdit
        end(); busy = true
        Task {
            // Words are still arriving when the key comes up.
            try? await Task.sleep(for: .milliseconds(90))
            let s = await recorder.stop()
            if edit { change(s, released: released) } else { process(s, released: released) }
        }
    }
    private func cancel(offer: Bool) {
        guard recording else { return }
        let edit = forEdit
        end()
        recorder.stop { s in
            Task { @MainActor in
                guard offer, !edit, !self.recording, s.count > Int(Recorder.rate) else { return }
                self.kept = s; self.show(.offer("Cancelled", "Undo", .undo), for: 5)
            }
        }
    }

    private func process(_ samples: [Float], released: Date) {
        busy = true; hide?.cancel(); pill = .hidden
        Task {
            defer { busy = false }
            guard samples.count > Int(Recorder.rate * 0.3), Loudness.loudestWindow(samples) >= Loudness.silence else {
                show(.note("Didn’t hear anything"), for: 2); return
            }
            let slow = Task { try? await Task.sleep(for: .milliseconds(300)); if !Task.isCancelled { pill = .writing } }
            let spoken: String
            do { spoken = try await speech.transcribe(samples) } catch {
                slow.cancel(); log.error("Transcribing: \(error)")
                kept = samples; show(.offer("Couldn’t write that down", "Try again", .retry), for: 15); return
            }
            guard !spoken.isEmpty else { slow.cancel(); pill = .hidden; show(.note("Didn’t hear anything"), for: 2); return }
            let clean = settings.cleanUp ? await Self.cleaned(spoken).text : spoken
            // The dictionary may have respelled a phrase ("just" → "js"), so listen for that too.
            let ready = phrases.flatMap { s in let r = Rules.apply(words, to: s.say); return r == s.say ? [s] : [s, Snippet(say: r, text: s.text)] }
            let front = Inserter.front(), kind = style(for: front.id, front.url)
            let text = Snippets.apply(ready, to: clean) { t in kind.flatMap { styles[$0] }?.apply(to: t, keep: keep) ?? t }
            slow.cancel(); pill = .hidden
            let typed = await inserter.insert(text)
            history.add(Dictation(app: front.name, text: text, typed: typed, milliseconds: Int(Date().timeIntervalSince(released) * 1000), seconds: Double(samples.count) / Recorder.rate, spoken: text == spoken ? nil : spoken, style: kind))
            items = history.items
            if !typed { show(.note("No text box here. Copied instead."), for: 3) }
        }
    }

    /// Command mode: the recording says how to change the selected text.
    private func change(_ samples: [Float], released: Date) {
        busy = true; hide?.cancel(); pill = .hidden
        Task {
            defer { busy = false }
            // ⌘ is held for many other reasons, so silence says nothing.
            guard samples.count > Int(Recorder.rate * 0.3), Loudness.loudestWindow(samples) >= Loudness.silence else { return }
            var marks: [String] = [], last = Date()
            func mark(_ s: String) { marks.append("\(s) \(Int(-last.timeIntervalSinceNow * 1000))"); last = Date() }
            await keysUp(); mark("keys")
            let asked: String
            do { asked = try await speech.transcribe(samples) } catch { log.error("Transcribing: \(error)"); show(.note("Couldn’t hear that. Try again."), for: 3); return }
            guard !asked.isEmpty else { return }
            mark("speech")
            guard let old = await inserter.selection(), !old.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { show(.note("Select some text first"), for: 3); return }
            guard old.count <= Edits.longest else { show(.note("Select a bit less text"), for: 3); return }
            pill = .editing; mark("read")
            let how = settings.cleanUp ? await Self.cleaned(asked).text : asked, name = Inserter.front().name, styles = styles
            var model: (@Sendable (String, String) async throws -> String)?
            if AppleEditor.isAvailable { model = { i, t in try await AppleEditor.edit(i, t) } }
            mark("prepare")
            do {
                let new = try await Edits.run(how, old, style: { styles[$0] }, keep: keep, model: model)
                mark("edit")
                let placed = await inserter.replace(old, with: new)
                mark("type"); log.info("Edit, ms: \(marks.joined(separator: ", "), privacy: .public)")
                changedIn = NSWorkspace.shared.frontmostApplication?.processIdentifier
                history.add(Dictation(app: name, text: new, typed: placed, milliseconds: Int(Date().timeIntervalSince(released) * 1000), seconds: Double(samples.count) / Recorder.rate, spoken: old, edit: how))
                items = history.items
                if placed { show(.offer("Changed", "Undo", .undoEdit), for: 6) } else { show(.note("Can’t change it here. Copied instead."), for: 3) }
            } catch {
                log.info("Edit refused: \((error as? Edits.Problem)?.rawValue ?? "\(type(of: error))", privacy: .public)")
                show(.note(model == nil ? "Turn on Apple Intelligence to edit by voice" : error as? Edits.Problem == .same ? "Nothing changed. Try other words." : "That didn’t come out right. Text unchanged."), for: 4)
            }
        }
    }

    /// Turns the selected text, or else the last dictation, into a prompt for an AI.
    func makePrompt() {
        guard !busy, !recording else { return }
        guard ApplePrompter.isAvailable else { show(.note("Turn on Apple Intelligence to write prompts"), for: 4); return }
        busy = true; hide?.cancel(); pill = .hidden
        Task {
            defer { busy = false }
            let began = Date(); await keysUp()
            // An old dictation is not what anyone means.
            let last = history.last.flatMap { Date().timeIntervalSince($0.date) < Self.recent ? $0 : nil }
            let justSaid = last.map { inserter.select(before: $0.text, keep: false) } ?? false
            let picked = justSaid ? nil : await inserter.selection().flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
            guard let old = picked ?? last?.text else { show(.note("Select some text first"), for: 3); return }
            guard old.count <= Prompts.longest else { show(.note("Select a bit less text"), for: 3); return }
            pill = .prompting
            let app = NSWorkspace.shared.frontmostApplication?.processIdentifier, name = Inserter.front().name
            do {
                let new = try await Prompts.run(old) { try await ApplePrompter.write($0) }
                var placed = false
                if app == NSWorkspace.shared.frontmostApplication?.processIdentifier, picked != nil || inserter.select(before: old, keep: true) { placed = await inserter.replace(old, with: new) } else { inserter.copy(new) }
                changedIn = app
                log.info("Prompt, ms: \(Int(-began.timeIntervalSinceNow * 1000), privacy: .public)")
                history.add(Dictation(app: name, text: new, typed: placed, milliseconds: Int(-began.timeIntervalSinceNow * 1000), seconds: 0, spoken: old, edit: Self.promptLabel))
                items = history.items
                if placed { show(.offer("Prompt ready", "Undo", .undoEdit), for: 6) } else { show(.note("Prompt copied. Paste it with ⌘V."), for: 4) }
            } catch {
                log.info("Prompt refused: \((error as? Prompts.Problem)?.rawValue ?? "\(type(of: error))", privacy: .public)")
                show(.note(error as? Prompts.Problem == .same ? "Nothing to add. It’s already clear." : "That didn’t come out right. Text unchanged."), for: 4)
            }
        }
    }
    static let promptLabel = "AI prompt", recent: TimeInterval = 300

    static func cleaned(_ spoken: String) async -> Cleanup.Result {
        var ask: (@Sendable (String) async throws -> String)?
        if AppleRewriter.isAvailable { ask = { s in try await AppleRewriter.rewrite(s) } }
        let r: Cleanup.Result = await Cleanup.run(spoken, model: ask)
        // Reasons only, never what was said.
        for e in r.edits {
            let why = String((e.refused ?? "used").prefix { $0 != ":" })
            log.info("Clean-up: \(why, privacy: .public)")
        }
        return r
    }

    private func show(_ p: Pill, for seconds: Double) {
        hide?.cancel(); pill = p
        hide = Task { try? await Task.sleep(for: .seconds(seconds)); if !Task.isCancelled, pill == p { pill = .hidden; kept = [] } }
    }
    private func level(_ v: Float) { guard recording else { return }; levels.removeFirst(); levels.append(v) }

    // MARK: Testing without a microphone

    /// Plays a clip through the running app as if it had just been said.
    func hearForTest(_ s: [Float], edit: Bool) { guard !busy, !recording else { return }; forEdit = edit; if edit { change(s, released: Date()) } else { process(s, released: Date()) } }
    func stage(_ what: String, _ text: String, _ out: URL) async {
        if what == "undo" { take(.undoEdit); return }
        if what == "keys" { Inserter.promptKeys(right: text.contains("right")); return }
        Inserter.selectAll(); try? await Task.sleep(for: .milliseconds(150))
        if what == "read" { try? (await inserter.selection() ?? "").write(to: out, atomically: true, encoding: .utf8); return }
        _ = await inserter.insert(text); try? await Task.sleep(for: .milliseconds(250)); if !text.hasSuffix(" ") { Inserter.selectAll() }
    }
    func transcribeForTest(_ s: [Float]) async throws -> String { try await speech.transcribe(s) }
    func preview(pill p: Pill, levels l: [Float]? = nil, items i: [Dictation]? = nil, words w: [Word]? = nil, phrases s: [Snippet]? = nil, ready: Bool = false) {
        if let s { phrases = s }
        if let w { words = w }
        pill = p; if let l { levels = l }; if let i { items = i }
        if ready { model = .ready; micAllowed = true; accessAllowed = true }
    }
}
