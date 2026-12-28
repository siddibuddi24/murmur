import AVFoundation
import SwiftUI

struct SetupView: View {
    var dictator: Dictator
    var done: () -> Void
    @State private var trial = ""
    @FocusState private var focused: Bool
    private var ready: Bool { dictator.model == .ready && dictator.micAllowed && dictator.accessAllowed }

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Talk instead of typing").font(Theme.font(30, .semibold)).foregroundStyle(Theme.title)
                Text("Your voice and your words stay on this Mac.").font(Theme.font(16)).foregroundStyle(Theme.muted)
            }
            VStack(spacing: 0) {
                step(dictator.model == .ready, "Speech model", modelText) {
                    if case .failed = dictator.model { Button("Try again") { Task { await dictator.loadModel() } }.buttonStyle(MainButton()) }
                }
                step(dictator.micAllowed, "Microphone", "Used only while you’re talking.") {
                    if !dictator.micAllowed { Button("Allow") { allowMicrophone() }.buttonStyle(MainButton()) }
                }
                step(dictator.accessAllowed, "Accessibility", "Lets Murmur notice your key and type into other apps.") {
                    if !dictator.accessAllowed { Button("Open Settings") { openAccessibility() }.buttonStyle(MainButton()) }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 5) { Text("Try it: hold"); KeyCap(name: dictator.settings.talkKey.short); Text("and say hello") }.font(Theme.font(15, .semibold))
                TextEditor(text: $trial).font(Theme.font(16)).scrollContentBackground(.hidden).scrollIndicators(.never).focused($focused)
                    .padding(.horizontal, 9).padding(.vertical, 12).frame(height: 92)
                    .background(Theme.field, in: .rect(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.input))
                    .overlay(alignment: .topLeading) { if trial.isEmpty { Text("Your words will appear here").font(Theme.font(16)).foregroundStyle(Theme.muted).padding(14).allowsHitTesting(false) } }
            }
            HStack { Spacer(); Button("Done", action: done).buttonStyle(MainButton()).opacity(ready ? 1 : 0).disabled(!ready) }
        }
        .padding(.init(top: 56, leading: 56, bottom: 28, trailing: 56)).frame(width: 640)
        .foregroundStyle(Theme.text).background(Theme.background).ignoresSafeArea()
        .onChange(of: ready) { if ready { focused = true } }.onAppear { focused = ready }
    }
    private var modelText: String {
        switch dictator.model {
        case .ready: "Already on this Mac."
        case .loading: "Getting ready…"
        case .missing: "Not on this Mac yet."
        case .downloading(let p): "Downloading \(Int(p * 100))% of 465 MB."
        case .failed(let why): "Didn’t load. \(why)"
        }
    }
    private func allowMicrophone() {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined { AVCaptureDevice.requestAccess(for: .audio) { _ in Task { @MainActor in dictator.refreshPermissions() } } }
        else { dictator.take(.fixMicrophone) }
    }
    private func openAccessibility() {
        // Adds Murmur to the list and lets macOS explain; the switch is the user's.
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
    private func step(_ ok: Bool, _ title: String, _ detail: String, @ViewBuilder _ action: () -> some View) -> some View {
        VStack(spacing: 0) {
            Line()
            HStack(spacing: 16) {
                ZStack {
                    if ok { Circle().fill(Theme.accent); Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white) }
                    else { Circle().strokeBorder(Theme.input, lineWidth: 2) }
                }.frame(width: 28, height: 28).accessibilityLabel(ok ? "Done" : "Not done")
                VStack(alignment: .leading, spacing: 3) { Text(title).font(Theme.font(15, .semibold)); Text(detail).font(Theme.font(14)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
                Spacer(); action()
            }.padding(.vertical, 17)
        }
    }
}
