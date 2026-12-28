import MurmurCore
import SwiftUI

struct HomeView: View {
    @Environment(Phone.self) private var phone
    @Environment(\.scenePhase) private var scene
    @State private var text = ""
    @FocusState private var typing: Bool
    var body: some View {
        @Bindable var phone = phone
        NavigationStack {
            Page {
                Text("Murmur").font(Theme.font(32, .semibold)).foregroundStyle(Theme.title).accessibilityAddTraits(.isHeader)
                if !phone.isReady { SetupCard() }
                Section2("Try it") {
                    TextField("Try it", text: $text, prompt: hint("Tap here, switch to Murmur with the globe key, then tap the mic"), axis: .vertical)
                        .lineLimit(3...8).focused($typing).font(Theme.font(17)).padding(16)
                }
                Section2("Style", note: phone.styles.isEmpty ? "Write one message three ways. Murmur then writes like you." : "Tap the style on the keyboard to switch.") {
                    ForEach(StyleKind.allCases, id: \.self) { k in
                        if k != .casual { Line() }
                        NavigationLink { TeachView(kind: k, training: phone.training(k)) } label: {
                            Row(k.title, phone.styles[k].map { $0.habits.joined(separator: ", ") } ?? "Not taught yet", value: phone.styles[k] == nil ? "Teach" : nil)
                        }
                    }
                }
                Section2 {
                    NavigationLink { WordsView() } label: { Row("Dictionary", "Names and slang it should spell your way", value: phone.words.isEmpty ? nil : "\(phone.words.count)") }
                    Line()
                    NavigationLink { SnippetsView() } label: { Row("Snippets", "Say a short phrase, get the whole text", value: phone.snippets.isEmpty ? nil : "\(phone.snippets.count)") }
                    Line()
                    NavigationLink { RecentView() } label: { Row("Recent", "Your last dictations, to copy again") }
                    Line()
                    Toggle(isOn: $phone.cleanUp) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Clean up").font(Theme.font(17)).foregroundStyle(Theme.text)
                            Text("Drops “um” and fixes “Thursday, no, Friday”").font(Theme.font(15)).foregroundStyle(Theme.muted)
                        }
                    }.tint(Theme.accent).padding(16)
                }
                MacCard()
                if phone.isReady { Text("Everything stays on your iPhone and Mac.").font(Theme.font(15)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity) }
            }
            .toolbar { ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Done") { typing = false } } }
        }
        .onChange(of: scene, initial: true) { if scene == .active { phone.refresh(); Task { await phone.download() } } }
        .task(id: scene) { if scene == .active { await phone.followMac() } }
        // The keyboard has just been used here, so Full Access may be proven now.
        .onChange(of: text) { phone.refresh() }
        .onChange(of: typing) { phone.refresh() }
        .task { if ProcessInfo.processInfo.arguments.contains("-bench") { await Bench.run() } }
    }
}

/// What is left to do before the keyboard works, and nothing once it does.
private struct SetupCard: View {
    @Environment(Phone.self) private var phone
    @Environment(\.openURL) private var open
    var body: some View {
        Section2("Finish setup") {
            step(phone.model == .ready, "Speech model", download) { if case .failed = phone.model { Button("Try again") { Task { await phone.download() } }.buttonStyle(QuietButton(wide: true)) } }
            Line()
            step(phone.micAllowed, "Microphone", phone.micDenied ? "Turned off. Switch it on in Settings." : "Used only while you dictate.") {
                Button(phone.micDenied ? "Open Settings" : "Allow") { if phone.micDenied { settings() } else { Task { await phone.askForMic() } } }.buttonStyle(QuietButton(wide: true))
            }
            Line()
            step(phone.keyboardOn, "Murmur keyboard", "In Settings, tap Keyboards and turn on Murmur and Allow Full Access.") { Button("Open Settings", action: settings).buttonStyle(QuietButton(wide: true)) }
            if phone.keyboardOn, !phone.fullAccess {
                Line()
                step(false, "Full Access", "The keyboard needs it to hear you. If it’s on, open Murmur in the box below once.") { Button("Open Settings", action: settings).buttonStyle(QuietButton(wide: true)) }
            }
        }
    }
    private func settings() { if let u = URL(string: UIApplication.openSettingsURLString) { open(u) } }
    private var download: String {
        switch phone.model {
        case .checking, .ready: "Runs on this iPhone, without internet."
        case .downloading(let p): "Downloading, \(p)% of 570 MB. Keep Murmur open."
        case .failed(let why): why
        }
    }
    private func step(_ done: Bool, _ title: String, _ detail: String, @ViewBuilder action: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.system(size: 20)).foregroundStyle(done ? Theme.accent : Theme.input).accessibilityLabel(done ? "Done" : "To do")
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(Theme.font(17, .medium)).foregroundStyle(Theme.title)
                if !done { Text(detail).font(Theme.font(15)).foregroundStyle(Theme.muted); action() }
            }
            Spacer(minLength: 0)
        }.padding(16)
    }
}

/// Whether this iPhone and the Mac have the same words, and how long the app lasts.
private struct MacCard: View {
    @Environment(Phone.self) private var phone
    @Environment(\.openURL) private var open
    var body: some View {
        Section2("Your Mac") {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(Theme.font(17)).foregroundStyle(Theme.text)
                    Text(detail).font(Theme.font(15)).foregroundStyle(Theme.muted)
                }.accessibilityElement(children: .combine)
                if phone.link == .notAllowed { Button("Open Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { open(u) } }.buttonStyle(QuietButton(wide: true)) }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
            if let ends = Renewal.ends, let days = Renewal.daysLeft {
                Line()
                VStack(alignment: .leading, spacing: 3) {
                    Text("Works until \(ends.formatted(.dateTime.weekday(.wide).month(.wide).day()))").font(Theme.font(17)).foregroundStyle(days <= 2 ? Theme.accent : Theme.text)
                    Text("Run the renew command on your Mac for 7 more days.").font(Theme.font(15)).foregroundStyle(Theme.muted)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(16).accessibilityElement(children: .combine)
            }
        }
    }
    private var title: String {
        switch phone.link {
        case .notSetUp: "Not connected"
        case .looking: "Looking for your Mac…"
        case .synced: "In sync"
        case .notFound: "Mac not found"
        case .notAllowed: "Local Network is off"
        case .otherVersion: "Versions don’t match"
        }
    }
    private var detail: String {
        switch phone.link {
        case .notSetUp: "Run the renew command on your Mac once to connect it."
        case .looking, .synced: "Your words, snippets and styles are the same on both."
        case .notFound: "It needs to be awake with Murmur open, on the same Wi-Fi." + (Store.lastSync.map { " Last synced \($0.formatted(.relative(presentation: .named)))." } ?? "")
        case .notAllowed: "Murmur needs it to reach your Mac. Nothing goes to the internet."
        case .otherVersion: "Update Murmur on your Mac and iPhone."
        }
    }
}

// MARK: Shared pieces

/// The system's own hint colour is too faint on these cards.
func hint(_ s: String) -> Text { Text(s).foregroundStyle(Theme.muted) }

struct Page<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 24) { content }.padding(.horizontal, 20).padding(.vertical, 16).frame(maxWidth: 640, alignment: .leading).frame(maxWidth: .infinity) }
            .scrollDismissesKeyboard(.interactively).background(Theme.background.ignoresSafeArea())
            .toolbarBackground(Theme.background, for: .navigationBar)
    }
}
/// A titled box of rows.
struct Section2<Content: View>: View {
    var title: String?, note: String?
    @ViewBuilder var content: Content
    init(_ title: String? = nil, note: String? = nil, @ViewBuilder content: () -> Content) { self.title = title; self.note = note; self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title { Text(title).font(Theme.font(20, .semibold)).foregroundStyle(Theme.title).accessibilityAddTraits(.isHeader) }
            if let note { Text(note).font(Theme.font(15)).foregroundStyle(Theme.muted) }
            Card { content }
        }
    }
}
struct Row: View {
    var title: String, detail: String, value: String?
    init(_ title: String, _ detail: String, value: String? = nil) { self.title = title; self.detail = detail; self.value = value }
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Theme.font(17)).foregroundStyle(Theme.text)
                Text(detail).font(Theme.font(15)).foregroundStyle(Theme.muted).lineLimit(2).multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
            if let value { Text(value).font(Theme.font(15)).foregroundStyle(Theme.muted) }
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.input)
        }.padding(16).contentShape(.rect)
    }
}
