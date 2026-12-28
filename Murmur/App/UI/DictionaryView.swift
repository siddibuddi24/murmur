import MurmurCore
import SwiftUI

struct DictionaryView: View {
    var dictator: Dictator
    @Bindable var settings: Settings
    @State private var adding = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    Text("Dictionary").font(Theme.font(26, .semibold)).foregroundStyle(Theme.title)
                    Spacer()
                    if !adding { Button("Add word") { adding = true }.buttonStyle(MainButton()) }
                }
                if adding {
                    Card { WordForm(selection: "") { w, h in dictator.addWord(w, heard: h); adding = false } cancel: { adding = false }.padding(18) }
                }
                Card {
                    HStack(spacing: 24) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Understand slang").font(Theme.font(14))
                            Text("Listens twice for words like lowkey, rizz and bussin.").font(Theme.font(13)).foregroundStyle(Theme.muted)
                        }
                        Spacer()
                        Toggle("Understand slang", isOn: $settings.slang).toggleStyle(AmberSwitch()).onChange(of: settings.slang) { dictator.wordsChanged() }
                    }.padding(.horizontal, 16).padding(.vertical, 8).frame(minHeight: 52)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Your words").font(Theme.font(14, .semibold))
                    if !dictator.words.isEmpty {
                        Card { ForEach(dictator.words) { w in if w.id != dictator.words.first?.id { Line() }; row(w) } }
                    }
                    HStack(spacing: 6) { Text("Select a word in any app and press"); KeyCap(name: "⌃⌘A", size: 13); Text("to add it.") }
                        .font(Theme.font(14)).foregroundStyle(Theme.muted).padding(.top, 4).accessibilityElement(children: .combine)
                }
            }.padding(.horizontal, 48).padding(.vertical, 40)
        }
    }
    private func row(_ w: Word) -> some View {
        HStack(spacing: 16) {
            Text(w.write).font(Theme.font(15, .medium))
            if !w.heard.isEmpty { Text("instead of “\(w.heard)”").font(Theme.font(14)).foregroundStyle(Theme.muted) }
            Spacer()
            Button("Remove") { dictator.deleteWord(w) }.buttonStyle(QuietButton()).accessibilityLabel("Remove \(w.write)")
        }.padding(.leading, 18).padding(.trailing, 14).frame(minHeight: 50)
    }
}

/// Two boxes: what Murmur writes now, and what it should write.
struct WordForm: View {
    @State private var heard: String
    @State private var write: String
    @FocusState private var focus: Bool
    var save: (String, String) -> Void, cancel: () -> Void
    init(selection: String, save: @escaping (String, String) -> Void, cancel: @escaping () -> Void) {
        let s = WordList.tidy(selection); _heard = State(initialValue: s); _write = State(initialValue: s); self.save = save; self.cancel = cancel
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .bottom, spacing: 12) {
                box("When Murmur writes", $heard)
                Image(systemName: "arrow.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.muted).frame(height: 34)
                box("Change it to", $write).focused($focus)
            }
            Text("Spelled right already? Leave both the same and Murmur will listen for it.").font(Theme.font(13)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            HStack { Spacer(); Button("Cancel", action: cancel).buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                Button("Add", action: add).buttonStyle(MainButton()).keyboardShortcut(.defaultAction).disabled(WordList.tidy(write).isEmpty) }
        }
        // Focusing selects the text, so typing replaces it.
        .onAppear { DispatchQueue.main.async { focus = true } }
    }
    private func add() { save(write, heard) }
    private func box(_ title: String, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(Theme.font(13, .medium)).foregroundStyle(Theme.muted)
            TextField(title, text: text, prompt: Text("")).textFieldStyle(.plain).font(Theme.font(15)).padding(.horizontal, 12).frame(height: 34)
                .background(Theme.field, in: .rect(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.input))
        }.frame(maxWidth: .infinity)
    }
}

struct AddWordView: View {
    var selection: String, save: (String, String) -> Void, cancel: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add to dictionary").font(Theme.font(18, .semibold)).foregroundStyle(Theme.title)
            WordForm(selection: selection, save: save, cancel: cancel)
        }.padding(22).frame(width: 400).foregroundStyle(Theme.text).background(Theme.background).ignoresSafeArea()
    }
}

/// Floats over the app without taking it out of front, so its selection stays put.
@MainActor final class AddWordPanel: NSPanel {
    private let dictator: Dictator
    init(_ d: Dictator) {
        dictator = d
        super.init(contentRect: .init(x: 0, y: 0, width: 400, height: 230), styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: true)
        titleVisibility = .hidden; titlebarAppearsTransparent = true; level = .floating; isReleasedWhenClosed = false; hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; backgroundColor = NSColor(Theme.background); isMovableByWindowBackground = true
        for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { standardWindowButton(b)?.isHidden = true }
        title = "Add to dictionary"
    }
    override var canBecomeKey: Bool { true }
    func open(_ selection: String) {
        let host = NSHostingView(rootView: AddWordView(selection: selection, save: { [weak self] w, h in
            self?.orderOut(nil); self?.dictator.addWord(w, heard: h, selection: selection)
        }, cancel: { [weak self] in self?.orderOut(nil) }))
        host.safeAreaRegions = []; contentView = host; setContentSize(host.fittingSize)
        // Beside the pointer, which is usually on the word, and always on screen.
        let p = NSEvent.mouseLocation, area = (NSScreen.screens.first { $0.frame.contains(p) } ?? NSScreen.main)?.visibleFrame ?? .zero
        setFrameOrigin(.init(x: min(max(p.x - frame.width / 2, area.minX + 12), area.maxX - frame.width - 12), y: min(max(p.y - frame.height - 24, area.minY + 12), area.maxY - frame.height - 12)))
        makeKeyAndOrderFront(nil)
    }
}
