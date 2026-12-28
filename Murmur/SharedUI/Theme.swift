import SwiftUI

/// Claude Amber by @serafimcloud, light and dark.
enum Theme {
    static let background = pair(0xfaf9f5, 0x262624), sidebar = pair(0xf5f4ee, 0x1f1e1d), selected = pair(0xe9e6dc, 0x0f0f0e)
    static let card = pair(0xf5f4ef, 0x2c2c2b), field = pair(0xffffff, 0x30302e)
    static let border = pair(0xdad9d4, 0x3e3e38), input = pair(0xb4b2a7, 0x52514a)
    static let text = pair(0x3d3929, 0xf1f1ef), title = pair(0x141413, 0xfaf9f5), muted = pair(0x6e6d68, 0xb7b5a9)
    static let accent = pair(0xc96442, 0xd97757), button = pair(0xb4552d, 0xb4552d), off = pair(0xb4b2a7, 0x52514a)
    static let pill = Color(hex: 0x141413), pillButton = Color(hex: 0x30302e), pillText = Color(hex: 0xfaf9f5), pillAccent = Color(hex: 0xd97757)

    #if os(macOS)
    /// The least height of anything to press.
    static let press: CGFloat = 30
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .custom("Outfit", fixedSize: size).weight(weight) }
    #else
    static let press: CGFloat = 44
    /// Follows the text size chosen in Settings.
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .custom("Outfit", size: size, relativeTo: .body).weight(weight) }
    #endif

    private static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        #if os(macOS)
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(Color(hex: dark)) : NSColor(Color(hex: light)) })
        #else
        Color(uiColor: UIColor { UIColor(Color(hex: $0.userInterfaceStyle == .dark ? dark : light)) })
        #endif
    }
}
extension Color {
    init(hex: UInt32) { self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .background(Theme.card).clipShape(.rect(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.border))
            .shadow(color: .black.opacity(0.05), radius: 1.5, y: 1)
    }
}
struct Line: View { var body: some View { Theme.border.frame(height: 1) } }

struct QuietButton: ButtonStyle {
    /// For longer labels.
    var wide = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(Theme.font(13, .medium)).foregroundStyle(Theme.text)
            .padding(.horizontal, wide ? 14 : 2).frame(minWidth: 64, minHeight: Theme.press)
            .background(configuration.isPressed ? Theme.selected : Theme.field, in: .rect(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.border))
            .contentShape(.rect(cornerRadius: 10))
    }
}
struct MainButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(Theme.font(14, .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 16).frame(minHeight: max(36, Theme.press))
            .background(Theme.button.opacity(configuration.isPressed ? 0.85 : 1), in: .rect(cornerRadius: 12))
    }
}
struct AmberSwitch: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var still
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            Capsule().fill(configuration.isOn ? Theme.accent : Theme.off).frame(width: 40, height: 24)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) { Circle().fill(.white).padding(2) }
                .animation(still ? nil : .snappy(duration: 0.18), value: configuration.isOn)
        }.buttonStyle(.plain).accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}
struct KeyCap: View {
    var name: String, size: CGFloat = 14
    var body: some View {
        Text(name).font(Theme.font(size, .medium)).padding(.horizontal, 9).padding(.vertical, 3)
            .background(Theme.field, in: .rect(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.border))
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.border).offset(y: 1.5))
    }
}
