// The keyboard: a bar with the style, the microphone and the dictionary, above normal typing keys.
// Recording and transcription happen in this process (KeyboardASR.swift).
import MurmurCore
import UIKit

final class KeyboardViewController: UIInputViewController {
    private let asr = KeyboardASR.shared
    private let keys = KeysView()
    private let status = UILabel()
    private let mic = UIButton(type: .custom)
    private let addButton = UIButton(type: .custom)
    private let cancelButton = UIButton(type: .custom)
    /// The style in use. Tapping it swaps the bar for the four choices.
    private let chip = UIButton(type: .custom)
    private var choices: [(kind: StyleKind?, button: UIButton)] = []
    private var choosing = false
    private let idleBar = UIStackView(), wordBar = UIStackView(), styleBar = UIStackView()
    private let wordLabel = UILabel(), wordField = UILabel()
    /// The word being added, while the keys type into the bar and not the app.
    private var adding: (selection: String, typed: String, untouched: Bool)?
    private var ticker: Timer?
    private var phase = KeyboardASR.Phase.idle
    private var phaseStartedAt = Date()
    private var announcedCapture: Date?
    private var holdUntil = Date.distantPast
    private var startedThisPress = false
    private var lastSpace = Date.distantPast
    private let tapHaptic = UIImpactFeedbackGenerator(style: .light)
    private let openHaptic = UIImpactFeedbackGenerator(style: .medium)
    private let resultHaptic = UINotificationFeedbackGenerator()

    override func viewDidLoad() {
        super.viewDidLoad()
        build()
        asr.readAgain(); showStyle()  // so the chip never opens on the wrong style
        render(asr.phase)
    }
    /// iOS can keep an old view controller alive beside a new one, so the one
    /// on screen takes over each time it appears.
    private func attach() {
        asr.showing = self
        asr.onPhase = { [weak self] in self?.render($0) }
        asr.onText = { [weak self] in self?.insert($0) }
        asr.onNote = { [weak self] in self?.say($0, for: 6) }
        asr.onMicUnavailable = { [weak self] in self?.resultHaptic.notificationOccurred(.error); self?.say("The mic didn’t start. Tap to try again.", for: 10) }
        asr.onSynced = { [weak self] in self?.showStyle() }
        asr.isPlainField = { [weak self] in self?.isPlainField ?? false }
        if hasFullAccess { Store.keyboardSeen = Date() }
        asr.readAgain(); asr.dropOldWaiting(); choosing = false; showStyle()
        if hasFullAccess { asr.syncWithMac() }
        if let d = Renewal.daysLeft, d <= 1 { say(d <= 0 ? "Murmur stops today. Renew it on your Mac." : "Murmur stops tomorrow. Renew it on your Mac.", for: 5) }
    }
    private var isPlainField: Bool {
        if [.URL, .emailAddress, .webSearch].contains(textDocumentProxy.keyboardType ?? .default) { return true }
        return [.search, .google, .yahoo, .go].contains(textDocumentProxy.returnKeyType ?? .default)
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        attach()
        render(asr.phase)
        // Load as soon as the keyboard shows, so the model is ready by the first tap.
        if hasFullAccess { asr.preload(host: view) }
        if ticker == nil { ticker = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in self?.tick() } }
        refresh()
    }
    override func viewWillDisappear(_ animated: Bool) {
        if asr.showing === self { asr.showing = nil }
        ticker?.invalidate(); ticker = nil; keys.stopRepeating(); if adding != nil { closeWord() }
        super.viewWillDisappear(animated)
    }
    override func viewWillLayoutSubviews() { keys.showsGlobe = needsInputModeSwitchKey; super.viewWillLayoutSubviews() }
    override func textDidChange(_ t: UITextInput?) { super.textDidChange(t); refresh() }
    override func selectionDidChange(_ t: UITextInput?) { super.selectionDidChange(t); refresh() }

    /// Follows the app: the return key's name, capitals, the selected word. Light or
    /// dark comes from iOS by itself; keyboardAppearance is sometimes wrong.
    private func refresh() {
        let enter = switch textDocumentProxy.returnKeyType { case .send: "send"; case .search, .google, .yahoo: "search"; case .go: "go"; case .done: "done"; case .next: "next"; case .join: "join"; default: "return" }
        keys.enterTitle = adding != nil ? "add" : enter
        updateCapitals(); updateBar()
    }

    // MARK: Typing

    private func type(_ s: String) {
        if var a = adding {
            a.typed = (a.untouched ? "" : a.typed) + s; a.untouched = false; adding = a; showWord(); return
        }
        // Two quick spaces end the sentence.
        if s == " ", Date().timeIntervalSince(lastSpace) < 0.6, let before = textDocumentProxy.documentContextBeforeInput, before.hasSuffix(" "), before.dropLast().last.map({ $0.isLetter || $0.isNumber }) == true {
            textDocumentProxy.deleteBackward(); textDocumentProxy.insertText(". "); lastSpace = .distantPast
        } else { textDocumentProxy.insertText(s); lastSpace = s == " " ? Date() : .distantPast }
        updateCapitals()
    }
    private func delete() {
        if var a = adding { a.typed = a.untouched ? "" : String(a.typed.dropLast()); a.untouched = false; adding = a; showWord(); return }
        textDocumentProxy.deleteBackward(); updateCapitals()
    }
    private func enter() { if adding != nil { saveWord() } else { textDocumentProxy.insertText("\n"); updateCapitals() } }
    private func updateCapitals() {
        guard keys.shift != .locked else { return }
        if adding != nil { keys.setShift(.off); return }
        let kind = textDocumentProxy.autocapitalizationType ?? .sentences, before = textDocumentProxy.documentContextBeforeInput ?? ""
        let up: Bool = switch kind {
        case .none: false
        case .allCharacters: true
        case .words: before.last?.isWhitespace ?? true
        default: { let t = before.trimmingCharacters(in: .whitespaces); return t.isEmpty || t.hasSuffix("\n") || (before.last?.isWhitespace == true && ".?!".contains(t.last!)) }()
        }
        keys.setShift(up ? .on : .off)
    }
    private func insert(_ text: String) {
        guard !text.isEmpty else { return }
        textDocumentProxy.insertText(Spacing.fitted(text, after: textDocumentProxy.documentContextBeforeInput?.last))
        updateCapitals()
        // Some apps report the new text a moment later.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.updateCapitals() }
    }

    // MARK: Style

    private func showStyle() {
        let now = asr.style
        chip.configuration?.title = now?.title ?? "As spoken"
        chip.accessibilityLabel = "Style: \(now?.title ?? "As spoken")"
        for (k, b) in choices {
            let on = k == now, taught = k.map(asr.isTaught) ?? true
            b.backgroundColor = on ? Look.button : Look.key
            b.configuration?.baseForegroundColor = on ? .white : taught ? Look.text : Look.muted
            b.accessibilityTraits = on ? [.button, .selected] : .button
            b.accessibilityHint = taught ? nil : "Not taught yet"
        }
    }
    private func openStyles() { tapHaptic.impactOccurred(); asr.readAgain(); showStyle(); choosing = true; updateBar() }
    private func choose(_ k: StyleKind?) {
        choosing = false; tapHaptic.impactOccurred()
        if let k, !asr.isTaught(k) { say("Teach \(k.title) in the Murmur app first", for: 5) }
        else { Store.style = k; showStyle() }
        updateBar()
    }

    // MARK: Add to dictionary

    private var selected: String? {
        guard let s = textDocumentProxy.selectedText else { return nil }
        // A word or a short name. iOS leaves the middle out of longer selections, so those can't be trusted.
        let t = WordList.tidy(s), words = t.split(whereSeparator: \.isWhitespace).count
        return t.isEmpty || t.count > 40 || words > 3 || s.contains(where: \.isNewline) ? nil : s
    }
    private func pressAdd() {
        guard selected == nil, let t = asr.takeWaiting() else { openWord(); return }
        tapHaptic.impactOccurred(); insert(t); updateBar()
    }
    private func openWord() {
        guard hasFullAccess else { say("Turn on Full Access in Settings first", for: 4); return }
        guard let s = selected else { return }
        tapHaptic.impactOccurred(); choosing = false; adding = (s, WordList.tidy(s), true); keys.setPage(.letters); refresh(); showWord()
    }
    private func closeWord() { adding = nil; refresh() }
    private func saveWord() {
        guard let a = adding, let w = asr.addWord(write: a.typed, heard: WordList.tidy(a.selection)) else { resultHaptic.notificationOccurred(.warning); return }
        adding = nil
        // Fix the word on screen too, if it is still selected.
        let fixed = Rules.apply([w], to: a.selection)
        if fixed != a.selection, textDocumentProxy.selectedText == a.selection { textDocumentProxy.insertText(fixed) }
        resultHaptic.notificationOccurred(.success); say("Added “\(w.write)”", for: 3); refresh()
    }
    private func showWord() {
        guard let a = adding else { return }
        wordLabel.text = WordList.tidy(a.selection) + " →"
        let t = NSMutableAttributedString(string: a.typed, attributes: [.font: Look.font(17), .foregroundColor: Look.text])
        if a.untouched { t.addAttribute(.backgroundColor, value: Look.accent.withAlphaComponent(0.35), range: NSRange(location: 0, length: t.length)) }
        else { t.append(.init(string: "|", attributes: [.font: Look.font(17), .foregroundColor: Look.accent])) }
        wordField.attributedText = t; wordField.accessibilityLabel = "New spelling: \(a.typed)"
    }
    private func updateBar() {
        wordBar.isHidden = adding == nil; mic.isHidden = adding != nil
        styleBar.isHidden = adding != nil || !choosing; idleBar.isHidden = adding != nil || choosing
        chip.isHidden = !hasFullAccess; cancelButton.isHidden = phase != .recording
        let word = phase == .idle ? selected.map(WordList.tidy) : nil, late = phase == .idle ? asr.waiting?.text : nil
        // A note comes first, for the few seconds it lasts.
        addButton.isHidden = (word == nil && late == nil) || Date() < holdUntil; status.isHidden = !addButton.isHidden
        if let word { addButton.configuration?.title = "Add “\(word)”"; addButton.accessibilityLabel = "Add \(word) to dictionary" }
        else if let late { addButton.configuration?.title = "Insert “\(late.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(40))”"; addButton.accessibilityLabel = "Insert the last dictation" }
    }

    // MARK: Dictation

    // Recording starts on touch-down, which saves the length of the press. That
    // press's touch-up is ignored; the next tap stops.
    private func pressDown() { guard !asr.isBusy else { return }; startedThisPress = true; toggle() }
    private func pressUp() { if startedThisPress { startedThisPress = false; return }; toggle() }
    private func toggle() {
        guard hasFullAccess else { resultHaptic.notificationOccurred(.warning); return }
        if asr.isRecording { tapHaptic.impactOccurred(); asr.stop() }
        else if asr.isBusy { resultHaptic.notificationOccurred(.warning) }
        else { tapHaptic.impactOccurred(); asr.start(host: view) }
    }
    private func render(_ p: KeyboardASR.Phase) {
        if p != phase {
            if phase == .transcribing, p == .idle { resultHaptic.notificationOccurred(asr.lastResult == nil ? .error : .success) }
            phase = p; phaseStartedAt = Date(); holdUntil = .distantPast
        }
        let busy = p == .loading || p == .transcribing
        mic.setImage(UIImage(systemName: p == .recording ? "checkmark" : "mic.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)), for: .normal)
        mic.backgroundColor = busy ? Look.quiet : Look.button; mic.tintColor = busy ? Look.muted : .white
        mic.accessibilityLabel = p == .recording ? "Finish dictation" : "Dictate"
        if p == .recording { choosing = false }
        updateBar(); tick()
    }
    private func say(_ m: String, for seconds: TimeInterval) { guard phase == .idle else { return }; status.text = m; holdUntil = Date().addingTimeInterval(seconds); updateBar() }
    private func tick() {
        let now = Date()
        switch phase {
        case .idle:
            guard now >= holdUntil else { return }
            if holdUntil != .distantPast { holdUntil = .distantPast; updateBar() }
            status.text = !hasFullAccess ? "Turn on Full Access in Settings to dictate" : asr.preloadStartedAt != nil ? "Getting ready. You can already talk." : "Tap the mic to talk"
        case .loading: status.text = "Getting ready…"
        case .recording:
            guard let open = asr.captureStartedAt else { status.text = asr.micAttempt > 1 ? "Retrying the mic…" : "Starting the mic…"; return }
            if announcedCapture != open { announcedCapture = open; openHaptic.impactOccurred() }
            let t = Int(now.timeIntervalSince(open)); status.text = String(format: "Listening  %d:%02d", t / 60, t % 60)
        case .transcribing: status.text = asr.preloadStartedAt != nil ? "Got it. Still getting ready…" : "Writing…"
        }
    }

    // MARK: Layout

    private func build() {
        let height = view.heightAnchor.constraint(equalToConstant: 270); height.priority = UILayoutPriority(999); height.isActive = true
        status.font = Look.font(15); status.textColor = Look.muted; status.adjustsFontSizeToFitWidth = true; status.minimumScaleFactor = 0.8
        style(addButton, "", filled: false)
        addButton.addAction(UIAction { [weak self] _ in self?.pressAdd() }, for: .touchUpInside)
        style(chip, "As spoken", filled: false); chip.setContentCompressionResistancePriority(.required, for: .horizontal); chip.setContentHuggingPriority(.required, for: .horizontal)
        chip.configuration?.image = UIImage(systemName: "chevron.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .bold))
        chip.configuration?.imagePlacement = .trailing; chip.configuration?.imagePadding = 5
        chip.addAction(UIAction { [weak self] _ in self?.openStyles() }, for: .touchUpInside)
        choices = ([nil] + StyleKind.allCases).map { k in
            let b = UIButton(type: .custom); style(b, k?.title ?? "As spoken", filled: false)
            b.configuration?.contentInsets = .init(top: 7, leading: 6, bottom: 7, trailing: 6)
            b.addAction(UIAction { [weak self] _ in self?.choose(k) }, for: .touchUpInside)
            styleBar.addArrangedSubview(b); return (k, b)
        }
        styleBar.distribution = .fillProportionally
        cancelButton.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)), for: .normal)
        cancelButton.tintColor = Look.text; cancelButton.backgroundColor = Look.quiet; cancelButton.layer.cornerRadius = 18; cancelButton.accessibilityLabel = "Cancel dictation"
        cancelButton.addAction(UIAction { [weak self] _ in self?.tapHaptic.impactOccurred(); self?.asr.cancel() }, for: .touchUpInside)
        mic.layer.cornerRadius = 18
        mic.addAction(UIAction { [weak self] _ in self?.pressDown() }, for: .touchDown)
        mic.addAction(UIAction { [weak self] _ in self?.pressUp() }, for: .touchUpInside)
        mic.addAction(UIAction { [weak self] _ in self?.startedThisPress = false }, for: [.touchUpOutside, .touchCancel])
        let space = UIView(); space.setContentHuggingPriority(.init(1), for: .horizontal)
        for v in [chip, status, addButton, space, cancelButton] { idleBar.addArrangedSubview(v) }
        mic.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(mic)

        let close = UIButton(type: .custom), save = UIButton(type: .custom), box = UIView()
        close.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)), for: .normal); close.tintColor = Look.text; close.accessibilityLabel = "Cancel"
        close.addAction(UIAction { [weak self] _ in self?.closeWord() }, for: .touchUpInside)
        style(save, "Add", filled: true); save.addAction(UIAction { [weak self] _ in self?.saveWord() }, for: .touchUpInside)
        wordLabel.font = Look.font(15); wordLabel.textColor = Look.muted; wordLabel.lineBreakMode = .byTruncatingMiddle; wordLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        wordField.isAccessibilityElement = true; wordField.lineBreakMode = .byTruncatingHead
        box.backgroundColor = Look.field; box.layer.cornerRadius = 10; box.layer.borderWidth = 1; box.layer.borderColor = Look.accent.cgColor
        box.setContentHuggingPriority(.init(1), for: .horizontal)
        wordField.translatesAutoresizingMaskIntoConstraints = false; box.addSubview(wordField)
        for v in [close, wordLabel, box, save] { wordBar.addArrangedSubview(v) }
        for b in [idleBar, wordBar, styleBar] { b.spacing = b === styleBar ? 6 : 8; b.alignment = .center; b.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(b) }

        keys.onText = { [weak self] in self?.type($0) }
        keys.onDelete = { [weak self] in self?.delete() }
        keys.onEnter = { [weak self] in self?.enter() }
        keys.onMove = { [weak self] n in guard let self, self.adding == nil else { return }; self.textDocumentProxy.adjustTextPosition(byCharacterOffset: n) }
        keys.globe.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        keys.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(keys)
        var c = [keys.leadingAnchor.constraint(equalTo: view.leadingAnchor), keys.trailingAnchor.constraint(equalTo: view.trailingAnchor), keys.topAnchor.constraint(equalTo: view.topAnchor, constant: 48), keys.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -2),
                 mic.widthAnchor.constraint(equalToConstant: 56), mic.heightAnchor.constraint(equalToConstant: 36), mic.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8), mic.centerYAnchor.constraint(equalTo: idleBar.centerYAnchor), cancelButton.widthAnchor.constraint(equalToConstant: 44), cancelButton.heightAnchor.constraint(equalToConstant: 36), box.heightAnchor.constraint(equalToConstant: 34), box.widthAnchor.constraint(greaterThanOrEqualToConstant: 110), close.widthAnchor.constraint(equalToConstant: 32), close.heightAnchor.constraint(equalToConstant: 36),
                 wordField.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 10), wordField.trailingAnchor.constraint(lessThanOrEqualTo: box.trailingAnchor, constant: -8), wordField.centerYAnchor.constraint(equalTo: box.centerYAnchor)]
        for b in [idleBar, wordBar, styleBar] { c += [b.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8), b === wordBar ? b.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8) : b.trailingAnchor.constraint(equalTo: mic.leadingAnchor, constant: -8), b.topAnchor.constraint(equalTo: view.topAnchor, constant: 6), b.heightAnchor.constraint(equalToConstant: 38)] }
        NSLayoutConstraint.activate(c)
    }
    private func style(_ b: UIButton, _ title: String, filled: Bool) {
        b.backgroundColor = filled ? Look.button : Look.key; b.layer.cornerRadius = 10
        var k = UIButton.Configuration.plain(); k.title = title; k.contentInsets = .init(top: 7, leading: 12, bottom: 7, trailing: 12); k.baseForegroundColor = filled ? .white : Look.text
        k.titleTextAttributesTransformer = .init { var a = $0; a.font = Look.font(15, .medium); return a }; k.titleLineBreakMode = .byTruncatingMiddle; b.configuration = k
        b.setContentCompressionResistancePriority(filled ? .required : .defaultLow, for: .horizontal)
    }
}
