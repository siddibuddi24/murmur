import AppKit
import MurmurCore
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    let settings = Settings(), nav = Navigation()
    private let folder = SelfCheck.rehearsal ?? .applicationSupportDirectory.appending(path: "Murmur", directoryHint: .isDirectory)
    lazy var dictator = Dictator(settings: settings, history: History(file: folder.appending(path: "history.json"), retention: settings.retention), list: WordList(file: folder.appending(path: "dictionary.json")), book: StyleBook(file: folder.appending(path: "styles.json")), snippets: SnippetList(file: folder.appending(path: "snippets.json")))
    private(set) lazy var sync = MacSync(folder: folder) { [dictator] in dictator.absorb($0) }
    private lazy var addWord = AddWordPanel(dictator)
    private var pill: PillWindow?, status: NSStatusItem?, window: NSWindow?, setup: NSWindow?

    func applicationDidFinishLaunching(_ n: Notification) {
        // Two copies would both type.
        if let id = Bundle.main.bundleIdentifier, let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0 != .current }) {
            other.activate(); NSApp.terminate(nil); return
        }
        NSApp.mainMenu = editMenu()
        pill = PillWindow(dictator)
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.menuIcon; item.button?.setAccessibilityLabel("Murmur")
        item.menu = NSMenu(); item.menu?.delegate = self; status = item
        NotificationCenter.default.addObserver(forName: .openSetup, object: nil, queue: .main) { _ in MainActor.assumeIsolated { self.openSetup() } }
        dictator.askAboutWord = { [weak self] in self?.addWord.open($0) }
        NSApp.servicesProvider = self
        dictator.start()
        if settings.sync { sync.start() }
        if let r = SelfCheck.rehearsal { SelfCheck.rehearse(dictator, in: r) }
        if !settings.finishedSetup || !dictator.accessAllowed || !dictator.micAllowed { openSetup() }
    }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows v: Bool) -> Bool { if !v { openMain(.home) }; return true }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }

    /// Right-click → Services → Add to Murmur Dictionary.
    @objc func addToDictionary(_ board: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        if let s = board.string(forType: .string), !WordList.tidy(s).isEmpty { addWord.open(s) }
    }

    // MARK: Windows

    func openMain(_ page: Navigation.Page) {
        nav.page = page
        if window == nil {
            window = makeWindow(MainView(dictator: dictator, sync: sync, nav: nav), size: .init(width: 1040, height: 700), resizable: true)
            window?.setFrameAutosaveName("Main")
        }
        present(window)
    }
    func openSetup() {
        if setup == nil {
            setup = makeWindow(SetupView(dictator: dictator) { [weak self] in
                self?.settings.finishedSetup = true; self?.setup?.close(); self?.openMain(.home)
            }, size: nil, resizable: false)
        }
        present(setup)
    }
    private func makeWindow(_ view: some View, size: NSSize?, resizable: Bool) -> NSWindow {
        let w = NSWindow(contentRect: .init(origin: .zero, size: size ?? .init(width: 640, height: 660)), styleMask: resizable ? [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView] : [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        let host = NSHostingView(rootView: view)
        host.sizingOptions = resizable ? .minSize : .preferredContentSize
        host.safeAreaRegions = []  // draw under the title bar, so there is no strip
        w.contentView = host; w.backgroundColor = NSColor(Theme.background); w.title = "Murmur"; w.titleVisibility = .hidden; w.titlebarAppearsTransparent = true
        w.isReleasedWhenClosed = false; w.delegate = self; w.center()
        return w
    }
    private func present(_ w: NSWindow?) { NSApp.setActivationPolicy(.regular); NSApp.activate(); w?.makeKeyAndOrderFront(nil) }
    func windowWillClose(_ n: Notification) {
        // Back to a menu bar app once no window is open.
        DispatchQueue.main.async { if self.window?.isVisible != true, self.setup?.isVisible != true { NSApp.setActivationPolicy(.accessory) } }
    }

    // MARK: Menu bar

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let state = dictator.isPaused ? ("Paused", "Your key does nothing for now") : !dictator.accessAllowed || !dictator.micAllowed ? ("Setup isn’t finished", "Open Murmur to finish it")
            : dictator.model != .ready ? ("Getting ready…", "You can already talk") : ("Ready", "Hold \(settings.talkKey.short) to talk")
        let head = NSMenuItem(); head.isEnabled = false
        let t = NSMutableAttributedString(string: state.0 + "\n", attributes: [.font: Self.font(14, bold: true), .foregroundColor: NSColor.labelColor])
        t.append(.init(string: state.1, attributes: [.font: Self.font(13), .foregroundColor: NSColor.secondaryLabelColor]))
        head.attributedTitle = t; menu.addItem(head); menu.addItem(.separator())
        if let d = sync.daysLeft, d <= 2 { add(menu, d < 0 ? "The iPhone app needs renewing" : d == 0 ? "Renew the iPhone app today" : d == 1 ? "Renew the iPhone app by tomorrow" : "Renew the iPhone app within 2 days", #selector(openSettings)); menu.addItem(.separator()) }
        add(menu, "Start hands-free", #selector(handsFree), on: !dictator.isPaused && dictator.micAllowed)
        add(menu, "Paste last dictation", #selector(pasteLast), "v", [.control, .command], on: dictator.history.last != nil && dictator.accessAllowed)
        add(menu, "Add selected word to dictionary", #selector(addSelection), "a", [.control, .command], on: dictator.accessAllowed)
        if ApplePrompter.isAvailable { add(menu, "Turn into an AI prompt", #selector(makePrompt), settings.promptKey ? "2" : "", .option, on: dictator.accessAllowed) }
        let style = add(menu, "Style", nil); style.submenu = NSMenu()
        let auto = add(style.submenu!, "Match the app", #selector(matchApp)); auto.state = settings.styleByApp ? .on : .off
        for k in [nil] + StyleKind.allCases.map(Optional.some) {
            let i = add(style.submenu!, k?.title ?? "As spoken", #selector(pickStyle), on: k.map { dictator.styles[$0] != nil } ?? true)
            i.representedObject = k?.rawValue; i.state = !settings.styleByApp && dictator.active == k ? .on : .off
        }
        style.submenu!.addItem(.separator()); add(style.submenu!, dictator.styles.isEmpty ? "Teach Murmur your style…" : "Edit styles…", #selector(openStyle))
        let mic = add(menu, "Microphone", nil); mic.submenu = NSMenu()
        for (id, name) in [("", "Same as Mac")] + Recorder.microphones() {
            let i = add(mic.submenu!, name, #selector(pickMicrophone)); i.representedObject = id; i.state = settings.microphone == id ? .on : .off
        }
        add(menu, dictator.isPaused ? "Resume Murmur" : "Pause Murmur", #selector(pause))
        menu.addItem(.separator())
        add(menu, "Open Murmur", #selector(openHome)); add(menu, "Settings…", #selector(openSettings), ",", .command)
        add(menu, "Quit Murmur", #selector(quit), "q", .command)
    }
    @discardableResult private func add(_ m: NSMenu, _ title: String, _ action: Selector?, _ key: String = "", _ mods: NSEvent.ModifierFlags = [], on: Bool = true) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: on ? action : nil, keyEquivalent: key)
        i.keyEquivalentModifierMask = mods; i.target = self
        i.attributedTitle = .init(string: title, attributes: [.font: Self.font(14)]); m.addItem(i); return i
    }
    @objc private func handsFree() { dictator.startHandsFree() }
    @objc private func addSelection() { dictator.addSelection() }
    @objc private func makePrompt() { dictator.makePrompt() }
    @objc private func pasteLast() { dictator.pasteLast() }
    @objc private func pickMicrophone(_ i: NSMenuItem) { settings.microphone = i.representedObject as? String ?? "" }
    @objc private func matchApp() { settings.styleByApp = true }
    @objc private func pickStyle(_ i: NSMenuItem) { settings.styleByApp = false; settings.style = (i.representedObject as? String).flatMap(StyleKind.init) }
    @objc private func openStyle() { openMain(.style) }
    @objc private func pause() { dictator.togglePause() }
    @objc private func openHome() { if dictator.accessAllowed && dictator.micAllowed { openMain(.home) } else { openSetup() } }
    @objc private func openSettings() { openMain(.settings) }
    @objc private func quit() { NSApp.terminate(nil) }

    static func font(_ size: CGFloat, bold: Bool = false) -> NSFont {
        let base = NSFont(name: "Outfit", size: size) ?? NSFont(name: "Outfit-Regular", size: size) ?? .systemFont(ofSize: size)
        return bold ? NSFontManager.shared.convert(base, toHaveTrait: .boldFontMask) : base
    }
    static let menuIcon: NSImage = {
        let i = NSImage(size: .init(width: 18, height: 18), flipped: false) { _ in
            let p = NSBezierPath(); p.lineWidth = 1.8; p.lineCapStyle = .round
            for (x, h) in [(2.0, 3.0), (5.5, 8), (9, 13), (12.5, 8), (16, 3)] { p.move(to: .init(x: x, y: 9 - h / 2)); p.line(to: .init(x: x, y: 9 + h / 2)) }
            NSColor.black.setStroke(); p.stroke(); return true
        }
        i.isTemplate = true; return i
    }()
    /// Text boxes need these for ⌘C, ⌘V and friends.
    private func editMenu() -> NSMenu {
        let bar = NSMenu(), app = NSMenuItem(), edit = NSMenuItem(), win = NSMenuItem(); bar.items = [app, edit, win]
        app.submenu = NSMenu(); add(app.submenu!, "Settings…", #selector(openSettings), ",", .command)
        app.submenu!.addItem(.init(title: "Hide Murmur", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"))
        app.submenu!.addItem(.init(title: "Quit Murmur", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        edit.submenu = NSMenu(title: "Edit")
        for (t, a, k) in [("Undo", "undo:", "z"), ("Redo", "redo:", "Z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] { edit.submenu!.addItem(.init(title: t, action: Selector((a)), keyEquivalent: k)) }
        win.submenu = NSMenu(title: "Window"); win.submenu!.addItem(.init(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        return bar
    }
}

let app = NSApplication.shared
if CommandLine.arguments.contains("--check") { MainActor.assumeIsolated { SelfCheck.run() }; app.setActivationPolicy(.prohibited); app.run() }
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
