import MurmurCore
import SwiftUI

struct WordsView: View {
    @Environment(Phone.self) private var phone
    @State private var write = ""
    @State private var heard = ""
    private var empty: Bool { write.trimmingCharacters(in: .whitespaces).isEmpty }
    var body: some View {
        Page {
            Text("Dictionary").font(Theme.font(28, .semibold)).foregroundStyle(Theme.title).accessibilityAddTraits(.isHeader)
            Section2("Add a word") {
                TextField("Spell it like this", text: $write, prompt: hint("Spell it like this")).padding(16)
                Line()
                TextField("When you hear this (optional)", text: $heard, prompt: hint("When you hear this (optional)")).padding(16)
                Line()
                Button { if phone.addWord(write, heard: heard) { write = ""; heard = "" } } label: { Text("Add").frame(maxWidth: .infinity) }.buttonStyle(MainButton()).disabled(empty).opacity(empty ? 0.45 : 1).padding(12)
            }.font(Theme.font(17)).textInputAutocapitalization(.never).autocorrectionDisabled()
            if phone.words.isEmpty { Text("You can also select a word in any app and tap Add on the Murmur keyboard.").font(Theme.font(15)).foregroundStyle(Theme.muted) }
            else { Section2("Your words") { ForEach(phone.words) { w in
                if w.id != phone.words.first?.id { Line() }
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(w.write).font(Theme.font(17)).foregroundStyle(Theme.text)
                        if !w.heard.isEmpty { Text("instead of “\(w.heard)”").font(Theme.font(15)).foregroundStyle(Theme.muted) }
                    }
                    Spacer()
                    Button { phone.deleteWord(w) } label: { Image(systemName: "trash").font(.system(size: 16)).foregroundStyle(Theme.muted).frame(width: 44, height: 44) }.accessibilityLabel("Delete \(w.write)")
                }.padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 8)
            } } }
        }.navigationBarTitleDisplayMode(.inline)
    }
}

struct SnippetsView: View {
    @Environment(Phone.self) private var phone
    @State private var say = ""
    @State private var text = ""
    @State private var editing: UUID?
    @FocusState private var typing: Bool
    private var empty: Bool { WordList.tidy(say).isEmpty || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var body: some View {
        Page {
            Text("Snippets").font(Theme.font(28, .semibold)).foregroundStyle(Theme.title).accessibilityAddTraits(.isHeader)
            Section2(editing == nil ? "Add a snippet" : "Edit snippet") {
                TextField("When I say", text: $say, prompt: hint("When I say, like “my address”")).focused($typing).padding(16)
                Line()
                TextField("Type this", text: $text, prompt: hint("Type this"), axis: .vertical).lineLimit(2...8).focused($typing).padding(16)
                Line()
                HStack(spacing: 12) {
                    if editing != nil { Button("Cancel", action: clear).buttonStyle(QuietButton(wide: true)) }
                    Button { if phone.saveSnippet(say, text, id: editing) { clear() } } label: { Text(editing == nil ? "Add" : "Save").frame(maxWidth: .infinity) }.buttonStyle(MainButton()).disabled(empty).opacity(empty ? 0.45 : 1)
                }.padding(12)
            }.font(Theme.font(17)).textInputAutocapitalization(.never).autocorrectionDisabled()
            if !phone.snippets.isEmpty { Section2("Your snippets") { ForEach(phone.snippets) { s in
                if s.id != phone.snippets.first?.id { Line() }
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("“\(s.say)”").font(Theme.font(17)).foregroundStyle(Theme.text)
                        Text(s.text).font(Theme.font(15)).foregroundStyle(Theme.muted).lineLimit(3)
                    }
                    Spacer()
                    Button { say = s.say; text = s.text; editing = s.id } label: { Image(systemName: "pencil").font(.system(size: 16)).foregroundStyle(Theme.muted).frame(width: 44, height: 44) }.accessibilityLabel("Edit \(s.say)")
                    Button { if editing == s.id { clear() }; phone.deleteSnippet(s) } label: { Image(systemName: "trash").font(.system(size: 16)).foregroundStyle(Theme.muted).frame(width: 44, height: 44) }.accessibilityLabel("Delete \(s.say)")
                }.padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 8)
            } } }
        }.navigationBarTitleDisplayMode(.inline)
    }
    private func clear() { say = ""; text = ""; editing = nil; typing = false }
}

struct RecentView: View {
    @Environment(Phone.self) private var phone
    @State private var copied: UUID?
    @State private var asking = false
    var body: some View {
        @Bindable var phone = phone
        Page {
            Text("Recent").font(Theme.font(28, .semibold)).foregroundStyle(Theme.title).accessibilityAddTraits(.isHeader)
            Card { HStack { Text("Keep for").font(Theme.font(17)).foregroundStyle(Theme.text); Spacer()
                Picker("Keep for", selection: $phone.retention) { ForEach(Retention.allCases, id: \.self) { Text($0.title) } }
            }.padding(.leading, 16).padding(.trailing, 4).padding(.vertical, 6) }
            if phone.items.isEmpty { Text(phone.retention == .none ? "Dictations aren’t kept." : "Nothing dictated yet.").font(Theme.font(17)).foregroundStyle(Theme.muted) }
            LazyVStack(spacing: 12) { ForEach(phone.items) { d in
                Card { VStack(alignment: .leading, spacing: 10) {
                    Text(d.text).font(Theme.font(17)).foregroundStyle(Theme.text).lineSpacing(3).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    if d.wrong != nil { Text("Marked as wrong").font(Theme.font(15)).foregroundStyle(Theme.accent) }
                    HStack(spacing: 8) {
                        Text([when(d.date), d.style?.title].compactMap { $0 }.joined(separator: ", ")).font(Theme.font(15)).foregroundStyle(Theme.muted)
                        Spacer()
                        Menu { if let s = d.spoken { Button("Copy exact words") { copy(s, d.id) } }; Button(d.wrong == nil ? "Mark as wrong" : "Remove the mark") { phone.mark(d, wrong: d.wrong == nil ? "" : nil) }; Button("Delete", role: .destructive) { phone.delete(d) } } label: { Image(systemName: "ellipsis").foregroundStyle(Theme.muted).frame(width: 44, height: 44) }.accessibilityLabel("More")
                        Button(copied == d.id ? "Copied" : "Copy") { copy(d.text, d.id) }.buttonStyle(QuietButton(wide: true))
                    }
                }.padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 8) }
            } }
            if !phone.items.isEmpty { Button("Delete all") { asking = true }.buttonStyle(QuietButton(wide: true))
                .confirmationDialog("Delete every dictation on this iPhone?", isPresented: $asking, titleVisibility: .visible) { Button("Delete all", role: .destructive) { phone.deleteAll() } } }
        }.navigationBarTitleDisplayMode(.inline)
    }
    private func when(_ d: Date) -> String { Calendar.current.isDateInToday(d) ? d.formatted(date: .omitted, time: .shortened) : d.formatted(.dateTime.month(.abbreviated).day().hour().minute()) }
    private func copy(_ s: String, _ id: UUID) { UIPasteboard.general.string = s; copied = id; Task { try? await Task.sleep(for: .seconds(2)); if copied == id { copied = nil } } }
}
