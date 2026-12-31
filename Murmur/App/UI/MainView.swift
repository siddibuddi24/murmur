import MurmurCore
import SwiftUI

@MainActor @Observable final class Navigation { enum Page { case home, style, dictionary, snippets, settings }; var page = Page.home }

struct MainView: View {
    var dictator: Dictator
    var sync: MacSync
    @Bindable var nav: Navigation
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                item("Home", "house", .home)
                item("Style", "textformat", .style)
                item("Dictionary", "character.book.closed", .dictionary)
                item("Snippets", "text.quote", .snippets)
                Spacer()
                item("Settings", "slider.horizontal.3", .settings)
            }
            .padding(.init(top: 54, leading: 12, bottom: 14, trailing: 12)).frame(width: 212)
            .background(Theme.sidebar).overlay(alignment: .trailing) { Theme.border.frame(width: 1) }
            Group { switch nav.page { case .home: HomeView(dictator: dictator); case .style: StyleView(dictator: dictator, settings: dictator.settings); case .dictionary: DictionaryView(dictator: dictator, settings: dictator.settings); case .snippets: SnippetsView(dictator: dictator); case .settings: SettingsView(dictator: dictator, sync: sync, settings: dictator.settings) } }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .foregroundStyle(Theme.text).background(Theme.background).ignoresSafeArea()
        .frame(minWidth: 820, minHeight: 520)
    }
    private func item(_ name: String, _ icon: String, _ page: Navigation.Page) -> some View {
        let on = nav.page == page
        return Button { nav.page = page } label: {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 14, weight: .medium)).foregroundStyle(on ? Theme.accent : Theme.muted).frame(width: 18)
                Text(name).font(Theme.font(14, .medium)).foregroundStyle(on ? Theme.title : Theme.text)
                Spacer()
            }.padding(.horizontal, 10).frame(height: 34).background(on ? Theme.selected : .clear, in: .rect(cornerRadius: 10)).contentShape(.rect)
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct HomeView: View {
    var dictator: Dictator
    @State private var query = ""
    @State private var copied: UUID?
    @State private var opened: UUID?
    @State private var marking: UUID?
    @State private var should = ""

    private var days: [(String, [Dictation])] {
        var out: [(String, [Dictation])] = []
        for d in dictator.items.matching(query) {
            let c = Calendar.current
            let name = c.isDateInToday(d.date) ? "Today" : c.isDateInYesterday(d.date) ? "Yesterday" : d.date.formatted(.dateTime.weekday(.wide).month().day())
            if out.last?.0 == name { out[out.count - 1].1.append(d) } else { out.append((name, [d])) }
        }
        return out
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 7) { Text("Hold"); KeyCap(name: dictator.settings.talkKey.short, size: 20); Text("and talk") }
                            .font(Theme.font(26, .semibold)).foregroundStyle(Theme.title).accessibilityElement(children: .combine)
                        if let k = dictator.settings.editKey, AppleEditor.isAvailable {
                            HStack(spacing: 5) { Text("Or select text, hold"); KeyCap(name: k.short, size: 13); Text("and say how to change it") }
                                .font(Theme.font(15)).foregroundStyle(Theme.muted).accessibilityElement(children: .combine)
                        }
                    }
                    Spacer()
                    TextField("Search", text: $query, prompt: Text("Search").foregroundStyle(Theme.muted)).textFieldStyle(.plain).font(Theme.font(14))
                        .padding(.horizontal, 12).frame(width: 200, height: 34).background(Theme.field, in: .rect(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.input))
                }
                problem
                if days.isEmpty {
                    Text(query.isEmpty ? "What you dictate shows up here. It’s stored only on this Mac." : "Nothing matches “\(query)”.")
                        .font(Theme.font(15)).foregroundStyle(Theme.muted)
                }
                ForEach(days, id: \.0) { name, list in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(name).font(Theme.font(13, .medium)).foregroundStyle(Theme.muted)
                        Card { ForEach(list) { d in if d.id != list.first?.id { Line() }; row(d) } }
                    }
                }
            }.padding(.horizontal, 48).padding(.vertical, 40)
        }
    }

    @ViewBuilder private var problem: some View {
        if !dictator.accessAllowed || !dictator.micAllowed {
            Card { HStack {
                Text(dictator.accessAllowed ? "Murmur can’t hear you: the microphone is off." : "Murmur can’t notice your key or type yet.").font(Theme.font(14))
                Spacer()
                Button("Finish setup") { NotificationCenter.default.post(name: .openSetup, object: nil) }.buttonStyle(MainButton())
            }.padding(.horizontal, 18).padding(.vertical, 12) }
        } else if case .failed(let why) = dictator.model {
            Card { HStack { Text("The speech model didn’t load. \(why)").font(Theme.font(14)); Spacer(); Button("Try again") { Task { await dictator.loadModel() } }.buttonStyle(QuietButton()) }.padding(.horizontal, 18).padding(.vertical, 12) }
        }
    }

    private func save(_ d: Dictation) { dictator.mark(d, wrong: should); marking = nil }
    private func row(_ d: Dictation) -> some View {
        let what = d.edit == nil ? "what you said" : "the original"
        return HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) { Text(d.date.formatted(date: .omitted, time: .shortened)); Text(d.typed ? d.app : "Copied").lineLimit(1); if let s = d.style { Text(s.title) } }
                .font(Theme.font(13)).foregroundStyle(Theme.muted).frame(width: 96, alignment: .leading)
            VStack(alignment: .leading, spacing: 5) {
                if let e = d.edit { Text(e == Dictator.promptLabel ? e : "You asked: “\(e)”").font(Theme.font(13)).foregroundStyle(Theme.muted) }
                Text(d.text).font(Theme.font(15)).lineSpacing(3).textSelection(.enabled)
                if let s = d.spoken {
                    let on = opened == d.id
                    Button((on ? "Hide " : "Show ") + what) { opened = on ? nil : d.id }.buttonStyle(.plain).font(Theme.font(13)).foregroundStyle(Theme.muted)
                    if on { Text(s).font(Theme.font(14)).foregroundStyle(Theme.muted).lineSpacing(3).textSelection(.enabled) }
                }
                if marking == d.id {
                    HStack(spacing: 8) {
                        TextField("What it should say", text: $should, prompt: Text("What it should say, if you want").foregroundStyle(Theme.muted), axis: .vertical).textFieldStyle(.plain).font(Theme.font(14)).lineLimit(1...6)
                            .padding(.horizontal, 12).padding(.vertical, 7).background(Theme.field, in: .rect(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.input))
                            .onSubmit { save(d) }
                        Button("Save") { save(d) }.buttonStyle(QuietButton())
                    }.padding(.top, 4)
                } else if let w = d.wrong {
                    Text(w.isEmpty ? "Marked as wrong" : "Marked as wrong. Should say: “\(w)”").font(Theme.font(13)).foregroundStyle(Theme.accent)
                }
                if !d.typed { Text(d.edit == nil ? "No text box was selected" : "This text couldn’t be changed there").font(Theme.font(13)).foregroundStyle(Theme.muted) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            Button {
                if d.wrong != nil { dictator.mark(d, wrong: nil); marking = nil } else { dictator.mark(d, wrong: ""); should = ""; marking = d.id }
            } label: {
                Image(systemName: d.wrong == nil ? "flag" : "flag.fill").font(.system(size: 13)).foregroundStyle(d.wrong == nil ? Theme.muted : Theme.accent).frame(width: 28, height: 28).contentShape(.rect)
            }.buttonStyle(.plain).help(d.wrong == nil ? "Mark as wrong" : "Remove the mark").accessibilityLabel(d.wrong == nil ? "Mark as wrong" : "Remove the mark")
            Button(copied == d.id ? "Copied" : "Copy") {
                dictator.copy(d); copied = d.id
                Task { try? await Task.sleep(for: .seconds(1.5)); if copied == d.id { copied = nil } }
            }.buttonStyle(QuietButton())
        }
        .padding(.init(top: 12, leading: 18, bottom: 12, trailing: 14))
        .contextMenu { Button("Copy") { dictator.copy(d) }; if d.spoken != nil { Button("Copy " + what) { dictator.copy(d, spoken: true) } }; Button("Delete", role: .destructive) { dictator.delete(d) } }
    }
}

struct SettingsView: View {
    var dictator: Dictator
    var sync: MacSync
    @Bindable var settings: Settings
    @State private var microphones = Recorder.microphones()
    @State private var asking = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Settings").font(Theme.font(26, .semibold)).foregroundStyle(Theme.title)
                group("Talking") {
                    row("Hold to talk", "If Wispr Flow is open too, pick a key it doesn’t use.") {
                        choice($settings.talkKey, TalkKey.allCases.map { ($0, $0.title) }).onChange(of: settings.talkKey) { dictator.talkKeyChanged() }
                    }
                    Line()
                    row("Hold to change selected text", AppleEditor.isAvailable ? "Select text, hold this and say “make it shorter”." : "Needs Apple Intelligence, which is off on this Mac.") {
                        choice($settings.editKey, TalkKey.allCases.filter { $0 != settings.talkKey }.map { ($0, $0.title) } + [(nil, "Off")]).onChange(of: settings.editKey) { dictator.talkKeyChanged() }
                    }
                    Line()
                    row("Turn text into an AI prompt with ⌥2", ApplePrompter.isAvailable ? "Works on selected text, or on what you just dictated." : "Needs Apple Intelligence, which is off on this Mac.") {
                        Toggle("Turn text into an AI prompt with ⌥2", isOn: $settings.promptKey).toggleStyle(AmberSwitch()).onChange(of: settings.promptKey) { dictator.talkKeyChanged() }
                    }
                    Line()
                    row("Hands-free", "Double-tap the same key to start. Tap it once to finish, or Esc to cancel.") { Toggle("Hands-free", isOn: $settings.handsFree).toggleStyle(AmberSwitch()) }
                    Line()
                    row("Microphone") { choice($settings.microphone, [("", "Same as Mac")] + microphones.map { ($0.id, $0.name) } + missing) }
                    Line()
                    row("Play a soft sound when listening starts") { Toggle("Play a soft sound when listening starts", isOn: $settings.sound).toggleStyle(AmberSwitch()) }
                }
                group("Writing") {
                    row("Clean up what I say", AppleRewriter.isAvailable ? "Removes “um” and repeats. “Thursday, no, Friday” becomes “Friday”." : "Removes “um” and repeats. Turn on Apple Intelligence to fix “Thursday, no, Friday” too.") { Toggle("Clean up what I say", isOn: $settings.cleanUp).toggleStyle(AmberSwitch()) }
                }
                group("Your iPhone") {
                    row("Sync with iPhone", sync.status(on: settings.sync)) { Toggle("Sync with iPhone", isOn: $settings.sync).toggleStyle(AmberSwitch()).onChange(of: settings.sync) { settings.sync ? sync.start() : sync.stop() } }
                    if let ends = sync.phoneEnds {
                        Line()
                        row(ends < Date() ? "The iPhone app has stopped working" : "iPhone app works until \(ends.formatted(.dateTime.weekday(.wide).month(.wide).day()))", "Run the renew command for 7 more days.") { EmptyView() }
                    }
                }
                group("Your Mac") {
                    row("Keep past dictations", "Stored only on this Mac.") {
                        choice($settings.retention, Retention.allCases.map { ($0, $0.title) }).onChange(of: settings.retention) { dictator.retentionChanged() }
                    }
                    if !dictator.items.isEmpty {
                        Line()
                        row("Delete all past dictations", dictator.items.count == 1 ? "1 dictation" : "\(dictator.items.count) dictations") { Button("Delete all") { asking = true }.buttonStyle(QuietButton(wide: true)) }
                    }
                    Line()
                    row("Open Murmur at login") { Toggle("Open Murmur at login", isOn: $settings.openAtLogin).toggleStyle(AmberSwitch()) }
                }
            }.padding(.horizontal, 48).padding(.vertical, 40)
        }.onAppear { microphones = Recorder.microphones() }
        .confirmationDialog("Delete all past dictations?", isPresented: $asking) { Button("Delete all", role: .destructive) { dictator.deleteAll() } } message: { Text("This can’t be undone.") }
    }
    private var missing: [(String, String)] {
        settings.microphone.isEmpty || microphones.contains { $0.id == settings.microphone } ? [] : [(settings.microphone, "Not connected")]
    }
    private func group(_ title: String, @ViewBuilder _ rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) { Text(title).font(Theme.font(14, .semibold)); Card(content: rows) }
    }
    private func row(_ title: String, _ detail: String? = nil, @ViewBuilder _ control: () -> some View) -> some View {
        HStack(spacing: 24) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Theme.font(14)); if let detail { Text(detail).font(Theme.font(13)).foregroundStyle(Theme.muted) }
            }
            Spacer(); control()
        }.padding(.horizontal, 16).padding(.vertical, 8).frame(minHeight: 52)
    }
    private func choice<T: Hashable>(_ value: Binding<T>, _ options: [(T, String)]) -> some View { Choice(value: value, options: options) }
}

/// A drop-down that shows what is picked.
struct Choice<T: Hashable>: View {
    @Binding var value: T
    var options: [(T, String)], width: CGFloat = 230
    var body: some View {
        let now = options.firstIndex { $0.0 == value }
        Button { PopUp.show(options.map(\.1), selected: now) { value = options[$0].0 } } label: {
            HStack { Text(now.map { options[$0].1 } ?? "").lineLimit(1); Spacer(); Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)) }
                .font(Theme.font(14)).foregroundStyle(Theme.text).padding(.horizontal, 12).frame(width: width, height: 32)
                .background(Theme.field, in: .rect(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.input)).contentShape(.rect)
        }.buttonStyle(.plain)
    }
}

/// A native menu opened from a button that is clickable all over.
@MainActor final class PopUp: NSObject {
    /// Menu items don't keep their target alive.
    private static var current: PopUp?
    private var pick: (Int) -> Void
    private init(_ pick: @escaping (Int) -> Void) { self.pick = pick }
    static func show(_ titles: [String], selected: Int?, _ pick: @escaping (Int) -> Void) {
        let me = PopUp(pick), menu = NSMenu()
        for (i, t) in titles.enumerated() {
            let item = NSMenuItem(title: t, action: #selector(chosen), keyEquivalent: "")
            item.target = me; item.tag = i; item.state = i == selected ? .on : .off
            item.attributedTitle = .init(string: t, attributes: [.font: AppDelegate.font(14)]); menu.addItem(item)
        }
        current = me
        menu.popUp(positioning: selected.flatMap { menu.item(at: $0) }, at: NSEvent.mouseLocation, in: nil)
    }
    @objc private func chosen(_ i: NSMenuItem) { pick(i.tag) }
}
extension Notification.Name { static let openSetup = Notification.Name("murmur.openSetup") }
