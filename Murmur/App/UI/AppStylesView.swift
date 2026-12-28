import MurmurCore
import SwiftUI
import UniformTypeIdentifiers

/// Which style each app gets. Only apps on this Mac are listed.
struct AppStylesView: View {
    struct Entry: Identifiable { var id: String, name: String, icon: NSImage }
    @Bindable var settings: Settings
    @State private var apps: [Entry]
    init(settings: Settings, apps: [Entry]? = nil) { self.settings = settings; _apps = State(initialValue: apps ?? Self.find(settings)) }

    private static let choices: [(String, String)] = StyleKind.allCases.map { ($0.rawValue, $0.title) } + [(AppStyles.asSpoken, "As spoken")]
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Style in each app").font(Theme.font(14, .semibold))
            Card {
                ForEach(apps) { a in
                    row(a.name, a.icon, Binding(get: { settings.appStyles[a.id] ?? AppStyles.apps[a.id]?.rawValue ?? AppStyles.asSpoken }, set: { settings.appStyles[a.id] = $0 }), remove: AppStyles.apps[a.id] == nil ? { settings.appStyles[a.id] = nil; apps = Self.find(settings) } : nil)
                    Line()
                }
                row("Everywhere else", nil, Binding(get: { settings.styleElsewhere?.rawValue ?? AppStyles.asSpoken }, set: { settings.styleElsewhere = StyleKind(rawValue: $0) }), remove: nil)
            }
            HStack(spacing: 14) {
                Button("Add an app", action: pick).buttonStyle(QuietButton(wide: true))
                Text("Websites work too: Gmail counts as email, WhatsApp as casual.").font(Theme.font(13)).foregroundStyle(Theme.muted)
            }.padding(.top, 4)
        }
    }
    private func row(_ name: String, _ icon: NSImage?, _ value: Binding<String>, remove: (() -> Void)?) -> some View {
        HStack(spacing: 12) {
            if let icon { Image(nsImage: icon).resizable().frame(width: 24, height: 24).accessibilityHidden(true) }
            Text(name).font(Theme.font(14)).lineLimit(1)
            Spacer()
            if let remove { Button("Remove", action: remove).buttonStyle(QuietButton()).accessibilityLabel("Remove \(name)") }
            Choice(value: value, options: Self.choices, width: 150).accessibilityLabel("Style in \(name)")
        }.padding(.leading, 16).padding(.trailing, 14).frame(minHeight: 48)
    }
    private func pick() {
        let p = NSOpenPanel(); p.directoryURL = URL(filePath: "/Applications"); p.allowedContentTypes = [.application]; p.prompt = "Add"; p.message = "Choose an app to give its own style."
        guard p.runModal() == .OK, let u = p.url, let id = Bundle(url: u)?.bundleIdentifier else { return }
        if settings.appStyles[id] == nil { settings.appStyles[id] = AppStyles.apps[id]?.rawValue ?? StyleKind.casual.rawValue }
        apps = Self.find(settings)
    }
    static func find(_ s: Settings) -> [Entry] {
        let order: [StyleKind?] = [.casual, .work, .email, nil]
        let known = Set(AppStyles.apps.keys).union(s.appStyles.keys)
        let all: [(Int, Entry)] = known.compactMap { id in
            guard let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
            let name = FileManager.default.displayName(atPath: u.path).replacingOccurrences(of: ".app", with: "")
            return (order.firstIndex(of: AppStyles.apps[id]) ?? 3, Entry(id: id, name: name, icon: NSWorkspace.shared.icon(forFile: u.path)))
        }
        return all.sorted { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1.name.localizedCompare($1.1.name) == .orderedAscending }.map(\.1)
    }
}
