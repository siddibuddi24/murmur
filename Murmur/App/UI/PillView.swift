import SwiftUI

struct PillView: View {
    var dictator: Dictator
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        ZStack(alignment: .bottom) {
            if dictator.pill != .hidden {
                content.frame(height: 48).background(Theme.pill, in: .capsule)
                    .shadow(color: .black.opacity(0.28), radius: 12, y: 8)
                    .transition(still ? .opacity : .scale(scale: 0.8, anchor: .bottom).combined(with: .offset(y: 18)).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.bottom, 24)
        .animation(still ? .linear(duration: 0.1) : .spring(duration: 0.34, bounce: 0.38), value: dictator.pill)
    }

    @ViewBuilder private var content: some View {
        switch dictator.pill {
        case .hidden: EmptyView()
        case .listening: Waveform(levels: dictator.levels).padding(.horizontal, 22).accessibilityLabel("Listening")
        case .asking:
            HStack(spacing: 14) { Waveform(levels: dictator.levels); words("What should change?") }.padding(.horizontal, 22).accessibilityElement(children: .ignore).accessibilityLabel("Listening. What should change?")
        case .handsFree(let since):
            HStack(spacing: 14) {
                round("xmark", "Cancel", Theme.pillButton, Theme.pillText) { dictator.cancelFromPill() }
                Waveform(levels: dictator.levels)
                TimelineView(.periodic(from: since, by: 1)) { t in
                    let s = max(0, Int(t.date.timeIntervalSince(since)))
                    Text(String(format: "%d:%02d", s / 60, s % 60)).font(Theme.font(13)).monospacedDigit().foregroundStyle(Theme.pillText)
                }
                round("checkmark", "Stop and type", Theme.pillAccent, Theme.pill) { dictator.finishFromPill() }
            }.padding(.horizontal, 6)
        case .writing: words("Writing…").padding(.horizontal, 22)
        case .editing: words("Changing…").padding(.horizontal, 22)
        case .prompting: words("Writing your prompt…").padding(.horizontal, 22)
        case .note(let s): words(s).padding(.horizontal, 22)
        case .offer(let s, let action, let offer):
            HStack(spacing: 14) {
                words(s)
                Button { dictator.take(offer) } label: {
                    Text(action).font(Theme.font(14, .semibold)).foregroundStyle(Theme.pillAccent)
                        .padding(.horizontal, 14).frame(height: 36).background(Theme.pillButton, in: .capsule).contentShape(.capsule)
                }.buttonStyle(.plain)
            }.padding(.leading, 22).padding(.trailing, 6)
        }
    }
    private func words(_ s: String) -> some View { Text(s).font(Theme.font(15)).foregroundStyle(Theme.pillText).fixedSize() }
    private func round(_ icon: String, _ label: String, _ fill: Color, _ ink: Color, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: icon).font(.system(size: 12, weight: .bold)).foregroundStyle(ink).frame(width: 36, height: 36).background(fill, in: .circle).contentShape(.circle) }
            .buttonStyle(.plain).accessibilityLabel(label)
    }
}

struct Waveform: View {
    var levels: [Float]
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        HStack(spacing: 4) {
            ForEach(levels.indices, id: \.self) { i in
                Capsule().fill(Theme.pillAccent).frame(width: 3, height: 5 + 23 * CGFloat(levels[i]))
            }
        }.frame(height: 28).animation(still ? nil : .linear(duration: 0.06), value: levels)
    }
}

/// Floats over every app and Space, and never takes focus from the text box.
@MainActor final class PillWindow {
    private let panel: NSPanel
    private let dictator: Dictator
    init(_ dictator: Dictator) {
        self.dictator = dictator
        panel = NSPanel(contentRect: .init(x: 0, y: 0, width: 440, height: 120), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar; panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false; panel.ignoresMouseEvents = true
        panel.contentView = NSHostingView(rootView: PillView(dictator: dictator))
        follow()
    }
    private func follow() {
        withObservationTracking { _ = dictator.pill } onChange: { [weak self] in
            Task { @MainActor in self?.update(); self?.follow() }
        }
    }
    private func update() {
        switch dictator.pill { case .handsFree, .offer: panel.ignoresMouseEvents = false; default: panel.ignoresMouseEvents = true }
        if dictator.pill == .hidden {
            // Leave time for the closing spring.
            Task { try? await Task.sleep(for: .milliseconds(400)); if dictator.pill == .hidden { panel.orderOut(nil) } }
            return
        }
        guard !panel.isVisible, let area = NSScreen.main?.visibleFrame else { return }
        panel.setFrameOrigin(.init(x: area.midX - panel.frame.width / 2, y: area.minY))
        panel.orderFrontRegardless()
    }
}
