import MurmurCore
import SwiftUI

/// The user writes the same message in one style. What was noticed shows live.
struct TeachView: View {
    @Environment(Phone.self) private var phone
    @Environment(\.dismiss) private var dismiss
    var kind: StyleKind
    @State private var t: Training
    @State private var original: Training
    init(kind: StyleKind, training: Training) {
        self.kind = kind
        var t = training; if t.samples.isEmpty { t.samples = [""] }
        _t = State(initialValue: t); _original = State(initialValue: t)
    }
    private var words: Int { t.samples.joined(separator: " ").split(whereSeparator: \.isWhitespace).count }
    var body: some View {
        let style = t.style(kind)
        Page {
            Text(kind.heading).font(Theme.font(28, .semibold)).foregroundStyle(Theme.title).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 8) {
                Text("Tell Alex these four things in your own words:").font(Theme.font(17, .medium))
                ForEach(StyleKind.lesson, id: \.self) { s in
                    HStack(alignment: .firstTextBaseline, spacing: 10) { Circle().fill(Theme.accent).frame(width: 6, height: 6).offset(y: -3); Text(s).font(Theme.font(17)) }
                }
            }.foregroundStyle(Theme.text).accessibilityElement(children: .combine)
            ForEach(t.samples.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: 8) {
                    if i > 0 { HStack { Text("Another one you really sent").font(Theme.font(15)).foregroundStyle(Theme.muted); Spacer(); Button("Remove") { t.samples.remove(at: i) }.buttonStyle(QuietButton(wide: true)) } }
                    TypingBox(text: Binding(get: { i < t.samples.count ? t.samples[i] : "" }, set: { if i < t.samples.count { t.samples[i] = $0 } }), label: i == 0 ? kind.heading : "Another example")
                        .frame(height: kind == .email ? 200 : 130)
                        .overlay(alignment: .topLeading) { if t.samples[i].isEmpty { Text(i == 0 ? "Type it how you really would, not how you should" : "Paste a message here").font(Theme.font(17)).foregroundStyle(Theme.muted).padding(14).allowsHitTesting(false).accessibilityHidden(true) } }
                        .background(Theme.field, in: .rect(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.input))
                }
            }
            if t.isEnough {
                if t.samples.count < 4 { Button("Add another example") { t.samples.append("") }.buttonStyle(QuietButton(wide: true)) }
                if kind == .casual { short(style) }
                Card { VStack(alignment: .leading, spacing: 16) {
                    part("Murmur noticed", style.habits.joined(separator: ", ")); part("If you say", kind.example); part("Murmur writes", style.apply(to: kind.example, keep: phone.words.map(\.write)), strong: true)
                }.padding(18).frame(maxWidth: .infinity, alignment: .leading) }
            } else { Text(words == 0 ? "Stored only on this iPhone." : "A little more, so there’s enough to learn from.").font(Theme.font(15)).foregroundStyle(Theme.muted) }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) {
            Button("Save") { t.samples.removeAll { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }; phone.learn(kind, t); dismiss() }.disabled(!t.isEnough || t == original)
        } }
    }
    private func part(_ title: String, _ text: String, strong: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) { Text(title).font(Theme.font(15)).foregroundStyle(Theme.muted); Text(text).font(Theme.font(17, strong ? .medium : .regular)).foregroundStyle(strong ? Theme.title : Theme.text).lineSpacing(3) }
    }
    private func short(_ style: Style) -> some View {
        let used = t.used(kind), all = t.offered(kind), on = Set(style.short.values)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Short words you use").font(Theme.font(17, .semibold)).foregroundStyle(Theme.title)
            Flow { ForEach(all, id: \.self) { a in
                let lit = on.contains(a)
                Button { t.flip(a, on: lit, used: used.contains(a), kind) } label: {
                    Text(a).font(Theme.font(16, .medium)).foregroundStyle(lit ? .white : Theme.text).padding(.horizontal, 14).frame(minWidth: 44, minHeight: 40)
                        .background(lit ? Theme.button : Theme.field, in: .rect(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(lit ? .clear : Theme.border)).contentShape(.rect(cornerRadius: 10))
                }.buttonStyle(.plain).accessibilityLabel("\(a), short for \(Style.long(a))").accessibilityAddTraits(lit ? .isSelected : [])
            } }
        }
    }
}

/// A plain text box with every automatic fix turned off. Autocorrect and
/// automatic capitals would hide how someone really types.
private struct TypingBox: UIViewRepresentable {
    @Binding var text: String
    var label: String
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> UITextView {
        let v = UITextView()
        v.backgroundColor = .clear; v.textColor = UIColor(Theme.text); v.tintColor = UIColor(Theme.accent)
        v.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: UIFont(name: "Outfit", size: 17) ?? .systemFont(ofSize: 17)); v.adjustsFontForContentSizeCategory = true
        v.textContainerInset = .init(top: 14, left: 9, bottom: 14, right: 9)
        v.autocorrectionType = .no; v.autocapitalizationType = .none; v.spellCheckingType = .no; v.smartQuotesType = .no; v.smartDashesType = .no; v.inlinePredictionType = .no
        v.text = text; v.delegate = context.coordinator; v.accessibilityLabel = label
        return v
    }
    func updateUIView(_ v: UITextView, context: Context) { context.coordinator.box = self; if v.text != text { v.text = text } }
    func sizeThatFits(_ p: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? { CGSize(width: p.width ?? 300, height: p.height ?? 130) }
    @MainActor final class Coordinator: NSObject, UITextViewDelegate {
        var box: TypingBox
        init(_ b: TypingBox) { box = b }
        func textViewDidChange(_ v: UITextView) { box.text = v.text }
    }
}
