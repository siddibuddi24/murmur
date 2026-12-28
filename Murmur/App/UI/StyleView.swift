import MurmurCore
import SwiftUI

/// Choosing a style, teaching one, and the blind test.
struct StyleView: View {
    enum Screen { case list, teach(StyleKind, tour: Bool), test(BlindTest), result(BlindTest) }
    var dictator: Dictator
    @Bindable var settings: Settings
    @State var screen = Screen.list
    var body: some View {
        switch screen {
        case .list: list
        case .teach(let k, let tour):
            TeachView(kind: k, tour: tour, training: dictator.book[k] ?? Training(), keep: dictator.keep) { dictator.learn(k, $0); next(k, tour) } back: { screen = .list }.id(k)
        case .test(let t):
            BlindView(test: t) { t in if t.current == nil { dictator.finished(t); screen = .result(t) } else { screen = .test(t) } } stop: { screen = .list }
        case .result(let t): BlindResultView(test: t, edit: { screen = .teach($0, tour: false) }, done: { screen = .list })
        }
    }
    private func next(_ k: StyleKind, _ tour: Bool) {
        let left = StyleKind.allCases.drop { $0 != k }.dropFirst().first { dictator.styles[$0] == nil }
        screen = tour ? left.map { .teach($0, tour: true) } ?? .list : .list
    }
    private func startTest() {
        var g = SystemRandomNumberGenerator()
        screen = .test(BlindTest(dictator.styles, keep: dictator.keep, using: &g))
    }

    private var list: some View {
        let all = dictator.styles.count == StyleKind.allCases.count
        return ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Style").font(Theme.font(26, .semibold)).foregroundStyle(Theme.title)
                    Text(dictator.styles.isEmpty ? "Write one message three ways. Murmur then writes like you." : settings.styleByApp ? "Murmur picks the style that fits the app you’re in." : "Every dictation is written in the style you pick.").font(Theme.font(15)).foregroundStyle(Theme.muted)
                }
                if dictator.styles.isEmpty { Button("Teach Murmur your style") { screen = .teach(.casual, tour: true) }.buttonStyle(MainButton()) }
                Card {
                    HStack(spacing: 24) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Match the app I’m in").font(Theme.font(14))
                            Text("Casual in Messages, work in Slack, email in Mail.").font(Theme.font(13)).foregroundStyle(Theme.muted)
                        }
                        Spacer(); Toggle("Match the app I’m in", isOn: $settings.styleByApp).toggleStyle(AmberSwitch())
                    }.padding(.horizontal, 16).padding(.vertical, 8).frame(minHeight: 52)
                    if !settings.styleByApp { Line(); row(nil, "As spoken", "Your words, cleaned up") }
                    ForEach(StyleKind.allCases, id: \.self) { k in Line(); row(k, k.title, dictator.styles[k].map { $0.habits.joined(separator: ", ") } ?? "Not taught yet") }
                }
                if settings.styleByApp, !dictator.styles.isEmpty { AppStylesView(settings: settings) }
                if !dictator.styles.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Blind test").font(Theme.font(14, .semibold))
                        Card { HStack(spacing: 24) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(dictator.blindResult.map { "You spotted yourself \($0.right) of \($0.total) times" } ?? "Can you spot yourself?").font(Theme.font(14))
                                Text(!all ? "Teach all three styles first." : dictator.blindResult.map { $0.passed ? "Murmur writes like you." : "Aim for 8. Adding another example helps." } ?? "Ten messages, each written three ways. Pick the one that sounds like you.").font(Theme.font(13)).foregroundStyle(Theme.muted)
                            }
                            Spacer()
                            if all { if dictator.blindResult == nil { Button("Start", action: startTest).buttonStyle(MainButton()) } else { Button("Test again", action: startTest).buttonStyle(QuietButton(wide: true)) } }
                        }.padding(.horizontal, 16).padding(.vertical, 10).frame(minHeight: 56) }
                    }
                }
            }.padding(.horizontal, 48).padding(.vertical, 40)
        }
    }
    private func row(_ k: StyleKind?, _ title: String, _ detail: String) -> some View {
        let auto = settings.styleByApp, on = !auto && dictator.active == k, known = k.map { dictator.styles[$0] != nil } ?? true
        return HStack(spacing: 16) {
            Button { if known, !auto { settings.style = k } else if let k { screen = .teach(k, tour: false) } } label: {
                HStack(spacing: 14) {
                    if !auto { Circle().strokeBorder(on ? Theme.accent : Theme.input, lineWidth: on ? 6 : 1.5).background(Circle().fill(Theme.field)).frame(width: 18, height: 18) }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(Theme.font(14, .medium)).foregroundStyle(known ? Theme.title : Theme.muted)
                        Text(detail).font(Theme.font(13)).foregroundStyle(Theme.muted).lineLimit(2).multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                }.contentShape(.rect)
            }.buttonStyle(.plain).accessibilityLabel("\(title). \(detail)").accessibilityAddTraits(on ? .isSelected : [])
            if let k { Button(known ? "Edit" : "Teach") { screen = .teach(k, tour: false) }.buttonStyle(QuietButton()).accessibilityLabel("\(known ? "Edit" : "Teach") \(title)") }
        }.padding(.leading, 16).padding(.trailing, 14).padding(.vertical, 10).frame(minHeight: 56)
    }
}

/// The user writes the same message in one style. What was noticed shows live.
private struct TeachView: View {
    var kind: StyleKind, tour: Bool, keep: [String]
    var save: (Training) -> Void, back: () -> Void
    @State private var t: Training
    init(kind: StyleKind, tour: Bool, training: Training, keep: [String], save: @escaping (Training) -> Void, back: @escaping () -> Void) {
        self.kind = kind; self.tour = tour; self.keep = keep; self.save = save; self.back = back
        var t = training; if t.samples.isEmpty { t.samples = [""] }
        _t = State(initialValue: t)
    }
    private var words: Int { t.samples.joined(separator: " ").split(whereSeparator: \.isWhitespace).count }

    var body: some View {
        let style = t.style(kind)
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack { BackButton(action: back); Spacer(); if tour, let n = StyleKind.allCases.firstIndex(of: kind) { Text("\(n + 1) of 3").font(Theme.font(13)).foregroundStyle(Theme.muted) } }
                    Text(kind.heading).font(Theme.font(26, .semibold)).foregroundStyle(Theme.title)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Tell Alex these four things in your own words:").font(Theme.font(14, .medium))
                    ForEach(StyleKind.lesson, id: \.self) { s in
                        HStack(alignment: .firstTextBaseline, spacing: 8) { Circle().fill(Theme.accent).frame(width: 5, height: 5).offset(y: -3); Text(s).font(Theme.font(14)) }
                    }
                }.accessibilityElement(children: .combine)
                ForEach(t.samples.indices, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 6) {
                        if i > 0 { HStack { Text("Another one you really sent").font(Theme.font(13)).foregroundStyle(Theme.muted); Spacer(); Button("Remove") { t.samples.remove(at: i) }.buttonStyle(QuietButton()) } }
                        TypingBox(text: Binding(get: { i < t.samples.count ? t.samples[i] : "" }, set: { if i < t.samples.count { t.samples[i] = $0 } }), focus: i == 0 && t.samples[0].isEmpty, label: i == 0 ? kind.heading : "Another example")
                            .frame(height: kind == .email ? 190 : i == 0 ? 116 : 90)
                            .overlay(alignment: .topLeading) { if t.samples[i].isEmpty { Text(i == 0 ? "Type it how you really would, not how you should" : "Paste a message here").font(Theme.font(15)).foregroundStyle(Theme.muted).padding(.init(top: 12, leading: 15, bottom: 0, trailing: 0)).allowsHitTesting(false) } }
                            .background(Theme.field, in: .rect(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.input))
                    }
                }
                if t.isEnough {
                    if t.samples.count < 4 { Button("Add another example") { t.samples.append("") }.buttonStyle(QuietButton(wide: true)) }
                    if kind == .casual { short(style) }
                    Card { VStack(alignment: .leading, spacing: 14) {
                        part("Murmur noticed", style.habits.joined(separator: ", ")); part("If you say", kind.example); part("Murmur writes", style.apply(to: kind.example, keep: keep), strong: true)
                    }.padding(18).frame(maxWidth: .infinity, alignment: .leading) }
                }
                HStack(spacing: 14) {
                    Button(tour && kind != .email ? "Save and continue" : "Save") { t.samples.removeAll { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }; save(t) }
                        .buttonStyle(MainButton()).disabled(!t.isEnough).opacity(t.isEnough ? 1 : 0.45)
                    if !t.isEnough { Text(words == 0 ? "Stored only on this Mac." : "A little more, so there’s enough to learn from.").font(Theme.font(13)).foregroundStyle(Theme.muted) }
                }
            }.padding(.horizontal, 48).padding(.vertical, 40).frame(maxWidth: 780, alignment: .leading)
        }
    }
    private func part(_ title: String, _ text: String, strong: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 3) { Text(title).font(Theme.font(13)).foregroundStyle(Theme.muted); Text(text).font(Theme.font(15, strong ? .medium : .regular)).foregroundStyle(strong ? Theme.title : Theme.text).lineSpacing(3).fixedSize(horizontal: false, vertical: true) }
    }
    private func short(_ style: Style) -> some View {
        let used = t.used(kind), all = t.offered(kind), on = Set(style.short.values)
        return VStack(alignment: .leading, spacing: 8) {
            Text("Short words you use").font(Theme.font(14, .semibold))
            Flow { ForEach(all, id: \.self) { a in
                let lit = on.contains(a)
                Button { t.flip(a, on: lit, used: used.contains(a), kind) } label: {
                    Text(a).font(Theme.font(14, .medium)).foregroundStyle(lit ? .white : Theme.text).padding(.horizontal, 12).frame(height: 30)
                        .background(lit ? Theme.button : Theme.field, in: .rect(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(lit ? .clear : Theme.border)).contentShape(.rect(cornerRadius: 10))
                }.buttonStyle(.plain).help(Style.long(a)).accessibilityLabel("\(a), short for \(Style.long(a))").accessibilityAddTraits(lit ? .isSelected : [])
            } }
        }
    }
}

private struct BackButton: View {
    var title = "Style", action: () -> Void
    var body: some View {
        Button(action: action) { HStack(spacing: 5) { Image(systemName: "chevron.left").font(.system(size: 11, weight: .bold)); Text(title) }.font(Theme.font(14)).foregroundStyle(Theme.muted).contentShape(.rect) }
            .buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel("Back to \(title)")
    }
}

private struct BlindView: View {
    var test: BlindTest, change: (BlindTest) -> Void, stop: () -> Void
    var body: some View {
        if let r = test.current {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack { BackButton(action: stop); Spacer(); Text("\(test.picks.count + 1) of \(test.rounds.count)").font(Theme.font(13)).foregroundStyle(Theme.muted) }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Which one sounds like you?").font(Theme.font(26, .semibold)).foregroundStyle(Theme.title)
                        Text(r.kind.setting).font(Theme.font(15)).foregroundStyle(Theme.muted)
                    }
                    ForEach(r.options.indices, id: \.self) { i in
                        Button { pick(i) } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 14) {
                                KeyCap(name: "\(i + 1)", size: 13).frame(width: 28, alignment: .leading)
                                Text(r.options[i]).font(Theme.font(15)).lineSpacing(3).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 0)
                            }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                        }.buttonStyle(OptionButton()).keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: [])
                    }
                    Button("None of these") { pick(nil) }.buttonStyle(QuietButton(wide: true))
                }.padding(.horizontal, 48).padding(.vertical, 40).frame(maxWidth: 780, alignment: .leading)
            }.id(test.picks.count)
        }
    }
    private func pick(_ i: Int?) { var t = test; t.pick(i); change(t) }
}

private struct BlindResultView: View {
    var test: BlindTest, edit: (StyleKind) -> Void, done: () -> Void
    private var missed: [(BlindTest.Round, Int?)] { zip(test.rounds, test.picks).filter { $0.mine != $1 }.map { ($0, $1) } }
    var body: some View {
        let passed = test.right * 10 >= test.rounds.count * 8
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("You spotted yourself \(test.right) of \(test.rounds.count) times").font(Theme.font(26, .semibold)).foregroundStyle(Theme.title)
                    Text(passed ? "Murmur writes like you." : "Aim for 8. See what was off below, then add another example.").font(Theme.font(15)).foregroundStyle(Theme.muted)
                }
                Button("Done", action: done).buttonStyle(MainButton())
                ForEach(missed, id: \.0.said) { r, p in
                    Card { VStack(alignment: .leading, spacing: 14) {
                        HStack { Text(r.kind.setting).font(Theme.font(14, .semibold)); Spacer(); Button("Edit \(r.kind.title.lowercased())") { edit(r.kind) }.buttonStyle(QuietButton(wide: true)) }
                        part("You picked", p.map { r.options[$0] } ?? "None of these"); part("Murmur’s version of you", r.options[r.mine])
                    }.padding(18).frame(maxWidth: .infinity, alignment: .leading) }
                }
            }.padding(.horizontal, 48).padding(.vertical, 40).frame(maxWidth: 780, alignment: .leading)
        }
    }
    private func part(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) { Text(title).font(Theme.font(13)).foregroundStyle(Theme.muted); Text(text).font(Theme.font(15)).lineSpacing(3).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
    }
}
private struct OptionButton: ButtonStyle {
    @State private var over = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(Theme.text).background(configuration.isPressed || over ? Theme.selected : Theme.card, in: .rect(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.border)).contentShape(.rect(cornerRadius: 16)).onHover { over = $0 }
    }
}

/// A plain text box with every automatic fix turned off. Autocorrect and
/// automatic capitals would hide how someone really types.
struct TypingBox: NSViewRepresentable {
    @Binding var text: String
    var focus: Bool, label: String
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView(), v = scroll.documentView as! NSTextView
        scroll.drawsBackground = false; scroll.borderType = .noBorder; v.drawsBackground = false
        v.isRichText = false; v.allowsUndo = true; v.font = AppDelegate.font(15); v.textColor = NSColor(Theme.text); v.insertionPointColor = NSColor(Theme.accent)
        v.textContainerInset = .init(width: 10, height: 11)
        v.isAutomaticSpellingCorrectionEnabled = false; v.isAutomaticTextReplacementEnabled = false; v.isAutomaticQuoteSubstitutionEnabled = false; v.isAutomaticDashSubstitutionEnabled = false
        v.isAutomaticTextCompletionEnabled = false; v.inlinePredictionType = .no; v.isContinuousSpellCheckingEnabled = false; v.isGrammarCheckingEnabled = false
        v.string = text; v.delegate = context.coordinator; v.setAccessibilityLabel(label)
        if focus { DispatchQueue.main.async { v.window?.makeFirstResponder(v) } }
        return scroll
    }
    func updateNSView(_ s: NSScrollView, context: Context) {
        context.coordinator.box = self
        if let v = s.documentView as? NSTextView, v.string != text { v.string = text }
    }
    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        var box: TypingBox
        init(_ b: TypingBox) { box = b }
        func textDidChange(_ n: Notification) { if let v = n.object as? NSTextView { box.text = v.string } }
    }
}
