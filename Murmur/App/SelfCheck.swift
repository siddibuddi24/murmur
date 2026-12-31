import AVFoundation
import MurmurCore
import Speech
import SwiftUI

/// Murmur --check <folder> [clip.wav …]: draws every screen to PNG and times
/// the speech model on clips. Uses no microphone, permission or saved history.
@MainActor enum SelfCheck {
    static func run() {
        let args = Array(CommandLine.arguments.drop { $0 != "--check" }.dropFirst())
        if args.first == "--words", args.count == 3 { Task { do { try await words(args[1], args[2]) } catch { print("FAILED \(error)"); exit(1) }; exit(0) }; return }
        if args.first == "--clean", args.count == 3 { Task { do { try await clean(args[1], args[2]) } catch { print("FAILED \(error)"); exit(1) }; exit(0) }; return }
        if args.first == "--edits", args.count == 2 { Task { do { try await edits(args[1]) } catch { print("FAILED \(error)"); exit(1) }; exit(0) }; return }
        if args.first == "--prompts", args.count == 2 { Task { do { try await prompts(args[1]) } catch { print("FAILED \(error)"); exit(1) }; exit(0) }; return }
        if args.first == "--sync", args.count == 2 { sync(in: URL(filePath: args[1], directoryHint: .isDirectory)); return }
        guard let first = args.first else { print("--check <folder> [clips]"); exit(2) }
        let out = URL(filePath: first, directoryHint: .isDirectory)
        Task {
            screens(out)
            let e = SpeechEngine(); var t = Date()
            do {
                try await e.load(); print(String(format: "model loaded in %.2f s", -t.timeIntervalSinceNow))
                for f in args.dropFirst() {
                    let s = try samples(URL(filePath: f)); t = Date()
                    let text = try await e.transcribe(s)
                    print(String(format: "%.0f ms for %.1f s | ", -t.timeIntervalSinceNow * 1000, Double(s.count) / Recorder.rate) + text)
                }
            } catch { print("FAILED \(error)"); exit(1) }
            exit(0)
        }
    }
    /// Only the syncing half of the app, with its own data and sync.key in a folder.
    /// Drop add.txt there to add a word, or delete.txt to delete one.
    private static func sync(in folder: URL) {
        func f(_ n: String) -> URL { folder.appending(path: n) }
        let d = Dictator(settings: Settings(), history: History(file: f("history.json"), retention: .none), list: WordList(file: f("dictionary.json")), book: StyleBook(file: f("styles.json")), snippets: SnippetList(file: f("snippets.json")))
        let s = MacSync(folder: folder) { d.absorb($0) }
        s.start()
        Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in MainActor.assumeIsolated {
            _ = s
            for n in ["add.txt", "delete.txt"] {
                guard let t = try? String(contentsOf: f(n), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines) else { continue }
                try? FileManager.default.removeItem(at: f(n))
                if n == "add.txt" { d.addWord(t, heard: "") } else if let w = d.words.first(where: { $0.write == t }) { d.deleteWord(w) }
            }
        } }
    }
    /// Compares plain hearing with slang and dictionary on. A list of clip paths in, JSON out.
    static func words(_ list: String, _ out: String) async throws {
        let e = SpeechEngine(); try await e.load()
        await e.listenFor([Word(write: "Okonkwo"), Word(write: "holon", heard: "hold on")], slang: true)
        var rows: [[String: Any]] = []
        for path in try String(contentsOfFile: list, encoding: .utf8).split(separator: "\n").map(String.init) {
            let s = try samples(URL(filePath: path)), plain = try await e.hear(s).text, t = Date(), fixed = try await e.transcribe(s)
            rows.append(["path": path, "plain": plain, "fixed": fixed, "fixed_ms": -t.timeIntervalSinceNow * 1000])
        }
        try JSONSerialization.data(withJSONObject: rows).write(to: URL(filePath: out)); print(rows.count, "clips")
    }
    /// Speech to finished text, the way a dictation runs. A list of clip paths in, JSON out.
    static func clean(_ list: String, _ out: String) async throws {
        let e = SpeechEngine(); try await e.load(); await e.listenFor([], slang: true); AppleRewriter.warmUp()
        _ = await Dictator.cleaned("Hi, no, hello.")
        var rows: [[String: Any]] = []
        for path in try String(contentsOfFile: list, encoding: .utf8).split(separator: "\n").map(String.init) {
            let s = try samples(URL(filePath: path)); AppleRewriter.warmUp(); let t = Date()
            let heard = try await e.transcribe(s), a = -t.timeIntervalSinceNow * 1000, r = await Dictator.cleaned(heard)
            let ms = -t.timeIntervalSinceNow * 1000, styles = StyleKind.allCases.map { Style.learn($0, from: [practice[$0]!]).apply(to: r.text) }
            rows.append(["path": path, "heard": heard, "final": r.text, "styles": styles, "style_ms": -t.timeIntervalSinceNow * 1000 - ms, "refused": r.edits.compactMap { $0.refused }, "speech_ms": a, "total_ms": ms, "seconds": Double(s.count) / Recorder.rate])
        }
        try JSONSerialization.data(withJSONObject: rows).write(to: URL(filePath: out)); print(rows.count, "clips")
    }
    /// Spoken requests. Each line: clip, tab, the selected text, or "snippet:phrase=text" to dictate a snippet.
    static func edits(_ list: String) async throws {
        let e = SpeechEngine(); try await e.load(); await e.listenFor([], slang: true)
        let styles = Dictionary(uniqueKeysWithValues: practice.map { ($0, Style.learn($0, from: [$1])) })
        for line in try String(contentsOfFile: list, encoding: .utf8).split(separator: "\n") {
            let p = line.split(separator: "\t").map(String.init), s = try samples(URL(filePath: p[0])); AppleEditor.warmUp(); AppleRewriter.warmUp()
            try await Task.sleep(for: .milliseconds(300)); let t = Date(), heard = try await e.transcribe(s), how = await Dictator.cleaned(heard).text
            var out: String
            if p[1].hasPrefix("snippet:") {
                let q = p[1].dropFirst(8).split(separator: "=").map(String.init)
                out = Snippets.apply([Snippet(say: q[0], text: q[1])], to: how) { styles[.casual]!.apply(to: $0) }
            } else { do { out = try await Edits.run(how, p[1], style: { styles[$0] }) { try await AppleEditor.edit($0, $1) } } catch { out = "LEFT ALONE (\(error))" } }
            print("\(Int(-t.timeIntervalSinceNow * 1000)) ms | heard: \(how) | \(p[1].prefix(70))\n    -> \(out.debugDescription)")
        }
    }
    /// Rambled requests, one per line, to finished prompts.
    static func prompts(_ list: String) async throws {
        for line in try String(contentsOfFile: list, encoding: .utf8).split(separator: "\n").map(String.init) {
            let t = Date(); var out: String
            do { out = try await Prompts.run(line.replacingOccurrences(of: "\\n", with: "\n")) { try await ApplePrompter.write($0) } } catch { out = "LEFT ALONE (\(error))" }
            print("### \(line)\n[\(Int(-t.timeIntervalSinceNow * 1000)) ms]\n\(out)\n")
        }
    }
    static func samples(_ url: URL) throws -> [Float] {
        let f = try AVAudioFile(forReading: url), to = AVAudioFormat(standardFormatWithSampleRate: Recorder.rate, channels: 1)!
        let from = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length))!; try f.read(into: from)
        let b = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: AVAudioFrameCount(Double(f.length) * Recorder.rate / f.processingFormat.sampleRate) + 64)!
        var used = false
        AVAudioConverter(from: f.processingFormat, to: to)!.convert(to: b, error: nil) { _, s in s.pointee = used ? .endOfStream : .haveData; used = true; return from }
        return Array(UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength)))
    }
    static func screens(_ out: URL) {
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let d = Dictator(settings: Settings(), history: History(file: out.appending(path: "none.json"), retention: .none), list: WordList(file: out.appending(path: "none-words.json")), book: StyleBook(file: out.appending(path: "none-styles.json")), snippets: SnippetList(file: out.appending(path: "none-snippets.json"))), nav = Navigation()
        let sync = MacSync(folder: out) { $0 }
        func at(_ day: Int, _ h: Int, _ m: Int) -> Date { Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: Date(timeIntervalSinceNow: Double(-day) * 86_400))! }
        var items: [Dictation] = [(0, 9, 41, "Messages", "Can we meet on Friday instead of Thursday?", true), (0, 9, 32, "Mail", "Thanks for sending the draft. The intro is a bit long, and the third chart doesn’t match the table.", true), (0, 9, 5, "Finder", "Tell Maya I’ll pick her up at 2:30.", false), (1, 18, 18, "Notes", "I need three things from the store: eggs, milk and bread.", true)]
            .map { .init(date: at($0.0, $0.1, $0.2), app: $0.3, text: $0.4, typed: $0.5, milliseconds: 200, seconds: 3, spoken: $0.4.hasPrefix("Can we") ? "Um, can we meet on Tuesday, no, Friday instead of, uh, Thursday?" : nil) }
        items.insert(.init(date: at(0, 9, 36), app: "Mail", text: "Could you please send me the invoice by Friday?", typed: true, milliseconds: 500, seconds: 2, spoken: "send me the invoice by friday", edit: "Make it more polite."), at: 1)
        let phrases = [Snippet(say: "my address", text: "Sam Rivera\n12 Example Street, Apt 4\nSpringfield, IL 62701"), Snippet(say: "my zoom link", text: "https://example.com/meet/sam")]
        d.preview(pill: .hidden, items: items, words: [Word(write: "holon", heard: "hold on"), Word(write: "Okonkwo"), Word(write: "js", heard: "just")], phrases: phrases, ready: true)
        for dark in [false, true] {
            var marked = items; marked[2].wrong = ""; marked[3].wrong = "Tell Maya I’ll pick her up at 2:13."
            d.preview(pill: .hidden, items: marked); nav.page = .home; draw(MainView(dictator: d, sync: sync, nav: nav), 1040, 700, dark, out, "home-marked"); d.preview(pill: .hidden, items: items)
            draw(MainView(dictator: d, sync: sync, nav: nav), 1040, 700, dark, out, "home")
            nav.page = .settings; draw(MainView(dictator: d, sync: sync, nav: nav), 1040, 700, dark, out, "settings")
            nav.page = .dictionary; draw(MainView(dictator: d, sync: sync, nav: nav), 1040, 700, dark, out, "dictionary")
            nav.page = .snippets; draw(MainView(dictator: d, sync: sync, nav: nav), 1040, 700, dark, out, "snippets")
            draw(SnippetForm(old: phrases[0], taken: [], save: { _, _ in }, cancel: {}).padding(24).foregroundStyle(Theme.text).background(Theme.background), 700, 320, dark, out, "snippet-form")
            draw(AddWordView(selection: "Hold on", save: { _, _ in }, cancel: {}), 400, 230, dark, out, "addword")
            draw(SetupView(dictator: d) {}, 640, 660, dark, out, "setup")
        }
        styleScreens(d, out)
        d.preview(pill: .hidden, items: []); nav.page = .home; draw(MainView(dictator: d, sync: sync, nav: nav), 1040, 700, false, out, "home-empty")
        let l: [Float] = [0.1, 0.4, 0.7, 0.5, 0.9, 0.3, 0.6, 1, 0.5, 0.8, 0.2, 0.6, 0.9, 0.35, 0.6, 0.1]
        let pills: [(String, Dictator.Pill)] = [("listening", .listening), ("asking", .asking), ("editing", .editing), ("changed", .offer("Changed", "Undo", .undoEdit)), ("prompting", .prompting), ("prompt", .offer("Prompt ready", "Undo", .undoEdit)), ("prompt-copied", .note("Prompt copied. Paste it with ⌘V.")), ("handsfree", .handsFree(Date(timeIntervalSinceNow: -12))), ("writing", .writing), ("copied", .note("No text box here. Copied instead.")), ("cancelled", .offer("Cancelled", "Undo", .undo)), ("micoff", .offer("Microphone is off", "Fix", .fixMicrophone))]
        for (n, p) in pills { d.preview(pill: p, levels: l); draw(PillView(dictator: d), 440, 120, false, out, "pill-" + n) }
    }
    /// Murmur --rehearse <folder>: drop dictate.wav or edit.wav in it and the running
    /// app acts as if that had just been said. Keeps its own data in the same folder.
    /// seed.txt replaces everything in the front text box, "undo" presses the pill's
    /// button, "keys" presses ⌥2 and "read" writes what the box holds now to got.txt.
    static var rehearsal: URL? {
        guard let i = CommandLine.arguments.firstIndex(of: "--rehearse"), i + 1 < CommandLine.arguments.count else { return nil }
        return URL(filePath: CommandLine.arguments[i + 1], directoryHint: .isDirectory)
    }
    static func rehearse(_ d: Dictator, in folder: URL) {
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in MainActor.assumeIsolated {
            for (name, edit) in [("dictate.wav", false), ("edit.wav", true)] {
                let f = folder.appending(path: name)
                guard d.model == .ready, FileManager.default.fileExists(atPath: f.path), let s = try? samples(f) else { continue }
                try? FileManager.default.removeItem(at: f); d.hearForTest(s, edit: edit)
            }
            for name in ["seed.txt", "undo", "keys", "read"] {
                let f = folder.appending(path: name)
                guard let s = try? String(contentsOf: f, encoding: .utf8) else { continue }
                try? FileManager.default.removeItem(at: f)
                Task { await d.stage(name, s, folder.appending(path: "got.txt")) }
            }
        } }
    }
    static let practice: [StyleKind: String] = [
        .casual: "yo smth came up so i cant make it thurs at 3. does fri work for u? ill still bring ur charger, js lmk by tmrw",
        .work: "Hey Alex, sorry, something came up and I can't make it Thursday at 3. Does Friday work for you? I'll still bring your charger. Just let me know by tomorrow.",
        .email: "Hi Alex,\n\nI am sorry, but something came up and I will not be able to make it on Thursday at 3 p.m. Would Friday work for you? I will still bring your charger. Could you please let me know by tomorrow?\n\nBest regards,\nSam"]
    private static func styleScreens(_ d: Dictator, _ out: URL) {
        try? FileManager.default.removeItem(at: out.appending(path: "none-styles.json"))
        func page(_ s: StyleView.Screen, _ name: String, _ h: CGFloat = 700) {
            for dark in [false, true] { draw(StyleView(dictator: d, settings: d.settings, screen: s).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).foregroundStyle(Theme.text).background(Theme.background), 828, h, dark, out, name) }
        }
        page(.list, "style-empty"); page(.teach(.casual, tour: true), "teach-empty")
        for (k, t) in practice { d.learn(k, Training(samples: [t])) }
        page(.list, "style", 1100); for k in StyleKind.allCases { page(.teach(k, tour: false), "teach-" + k.rawValue, 1000) }
        var g = SystemRandomNumberGenerator(), t = BlindTest(d.styles, using: &g)
        page(.test(t), "blind")
        for (i, r) in t.rounds.enumerated() { t.pick(i == 2 || i == 7 ? (r.mine + 1) % 3 : r.mine) }
        d.finished(t); page(.result(t), "blind-result", 1100); page(.list, "style-tested")
    }
    private static func draw(_ v: some View, _ w: CGFloat, _ h: CGFloat, _ dark: Bool, _ out: URL, _ name: String) {
        let win = NSWindow(contentRect: .init(x: -9000, y: -9000, width: w, height: h), styleMask: .borderless, backing: .buffered, defer: false)
        win.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); win.backgroundColor = name.hasPrefix("pill") ? NSColor(Color(hex: 0xded8c4)) : .clear
        let host = NSHostingView(rootView: v.frame(width: w, height: h)); win.contentView = host; win.orderFrontRegardless()
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25)); host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: out.appending(path: name + (dark ? "-dark" : "") + ".png")); win.orderOut(nil)
    }
}
