import MurmurCore
import SwiftUI

struct SnippetsView: View {
    var dictator: Dictator
    @State private var adding = false
    @State private var editing: UUID?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Snippets").font(Theme.font(26, .semibold)).foregroundStyle(Theme.title)
                        Text("Say a short phrase and Murmur types the whole thing.").font(Theme.font(15)).foregroundStyle(Theme.muted)
                    }
                    Spacer()
                    if !adding { Button("Add snippet") { adding = true; editing = nil }.buttonStyle(MainButton()) }
                }
                if adding { Card { SnippetForm(old: nil, taken: taken(nil)) { dictator.saveSnippet($0, $1); adding = false } cancel: { adding = false }.padding(18) } }
                if !dictator.phrases.isEmpty {
                    Card { ForEach(dictator.phrases) { s in
                        if s.id != dictator.phrases.first?.id { Line() }
                        if editing == s.id { SnippetForm(old: s, taken: taken(s.id)) { dictator.saveSnippet($0, $1, id: s.id); editing = nil } cancel: { editing = nil }.padding(18) } else { row(s) }
                    } }
                } else if !adding {
                    Text("Try one for your address, your email or a link you share a lot.").font(Theme.font(15)).foregroundStyle(Theme.muted)
                }
            }.padding(.horizontal, 48).padding(.vertical, 40)
        }
    }
    private func taken(_ id: UUID?) -> [String] { dictator.phrases.filter { $0.id != id }.map { $0.say.lowercased() } }
    private func row(_ s: Snippet) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("“\(s.say)”").font(Theme.font(15, .medium)).foregroundStyle(Theme.title)
                Text(s.text).font(Theme.font(14)).foregroundStyle(Theme.muted).lineSpacing(2).lineLimit(3)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Button("Edit") { editing = s.id; adding = false }.buttonStyle(QuietButton()).accessibilityLabel("Edit \(s.say)")
            Button("Remove") { dictator.deleteSnippet(s) }.buttonStyle(QuietButton()).accessibilityLabel("Remove \(s.say)")
        }.padding(.init(top: 12, leading: 18, bottom: 12, trailing: 14))
    }
}

struct SnippetForm: View {
    @State private var say: String
    @State private var text: String
    @FocusState private var focus: Bool
    private let old: Snippet?, taken: [String]
    var save: (String, String) -> Void, cancel: () -> Void
    init(old: Snippet?, taken: [String], save: @escaping (String, String) -> Void, cancel: @escaping () -> Void) {
        self.old = old; self.taken = taken; self.save = save; self.cancel = cancel; _say = State(initialValue: old?.say ?? ""); _text = State(initialValue: old?.text ?? "")
    }
    private var phrase: String { WordList.tidy(say) }
    private var hint: String {
        if taken.contains(phrase.lowercased()) { return "You already use this phrase. Saving replaces it." }
        if !phrase.isEmpty, !phrase.contains(" ") { return "One word is easy to say by accident. Two or three work better." }
        return "Typed exactly as it is here."
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("When I say").font(Theme.font(13, .medium)).foregroundStyle(Theme.muted)
                TextField("When I say", text: $say, prompt: Text("my address").foregroundStyle(Theme.muted)).textFieldStyle(.plain).font(Theme.font(15)).focused($focus).padding(.horizontal, 12).frame(height: 34)
                    .background(Theme.field, in: .rect(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.input))
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Type this").font(Theme.font(13, .medium)).foregroundStyle(Theme.muted)
                TypingBox(text: $text, focus: false, label: "Type this").frame(height: 96)
                    .background(Theme.field, in: .rect(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.input))
            }
            HStack {
                Text(hint).font(Theme.font(13)).foregroundStyle(Theme.muted)
                Spacer()
                Button("Cancel", action: cancel).buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                Button(old == nil ? "Add" : "Save") { save(phrase, text) }.buttonStyle(MainButton()).keyboardShortcut(.return, modifiers: .command)
                    .disabled(!ready).opacity(ready ? 1 : 0.45)
            }
        }.onAppear { DispatchQueue.main.async { focus = true } }
    }
    private var ready: Bool { phrase.contains { $0.isLetter || $0.isNumber } && phrase.count <= 60 && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}
