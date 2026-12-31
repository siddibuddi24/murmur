import AppKit
import MurmurCore
import ServiceManagement

enum TalkKey: String, CaseIterable {
    case rightOption, fn, rightCommand
    var title: String { switch self { case .rightOption: "Right ⌥ Option"; case .fn: "Fn"; case .rightCommand: "Right ⌘ Command" } }
    var short: String { switch self { case .rightOption: "right ⌥"; case .fn: "fn"; case .rightCommand: "right ⌘" } }
    var keyCode: Int64 { switch self { case .rightOption: 61; case .fn: 63; case .rightCommand: 54 } }
    /// The bit for this exact key, so the left-hand twin doesn't count.
    var flag: UInt64 { switch self { case .rightOption: 0x40; case .fn: CGEventFlags.maskSecondaryFn.rawValue; case .rightCommand: 0x10 } }
}

@MainActor @Observable final class Settings {
    private let d = UserDefaults.standard
    var talkKey: TalkKey {
        didSet {
            d.set(talkKey.rawValue, forKey: "talkKey")
            // One key can't do both.
            if editKey == talkKey { editKey = TalkKey.allCases.reversed().first { $0 != talkKey } }
        }
    }
    var handsFree: Bool { didSet { d.set(handsFree, forKey: "handsFree") } }
    /// Held to change selected text. Nil turns that off.
    var editKey: TalkKey? { didSet { d.set(editKey?.rawValue ?? "off", forKey: "editKey") } }
    /// ⌥2 turns selected text, or the last dictation, into an AI prompt.
    var promptKey: Bool { didSet { d.set(promptKey, forKey: "promptKey") } }
    /// Core Audio's ID for the chosen microphone; empty follows the Mac.
    var microphone: String { didSet { d.set(microphone, forKey: "microphone") } }
    var sound: Bool { didSet { d.set(sound, forKey: "sound") } }
    var slang: Bool { didSet { d.set(slang, forKey: "slang") } }
    /// Removes "um" and applies corrections like "Thursday, no, Friday".
    var cleanUp: Bool { didSet { d.set(cleanUp, forKey: "cleanUp") } }
    /// Lets the app in front decide the style. `style` counts only when this is off.
    var styleByApp: Bool { didSet { d.set(styleByApp, forKey: "styleByApp") } }
    /// The user's own picks by app: a style's name or "none".
    var appStyles: [String: String] { didSet { d.set(appStyles, forKey: "appStyles") } }
    var styleElsewhere: StyleKind? { didSet { d.set(styleElsewhere?.rawValue, forKey: "styleElsewhere") } }
    /// Nil writes what was said, only cleaned up.
    var style: StyleKind? { didSet { d.set(style?.rawValue, forKey: "style") } }
    var retention: Retention { didSet { d.set(retention.rawValue, forKey: "retention") } }
    var sync: Bool { didSet { d.set(sync, forKey: "sync") } }
    var finishedSetup: Bool { didSet { d.set(finishedSetup, forKey: "finishedSetup") } }
    var openAtLogin: Bool {
        didSet {
            guard openAtLogin != oldValue else { return }
            do { if openAtLogin { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
            catch { log.error("Login item: \(error)"); let real = SMAppService.mainApp.status == .enabled; if real != openAtLogin { openAtLogin = real } }
        }
    }
    init() {
        talkKey = TalkKey(rawValue: d.string(forKey: "talkKey") ?? "") ?? .rightOption
        let key = TalkKey(rawValue: d.string(forKey: "talkKey") ?? "") ?? .rightOption
        editKey = d.string(forKey: "editKey").map { TalkKey(rawValue: $0) } ?? (key == .rightCommand ? .rightOption : .rightCommand)
        promptKey = d.object(forKey: "promptKey") as? Bool ?? true
        styleByApp = d.object(forKey: "styleByApp") as? Bool ?? true
        appStyles = d.dictionary(forKey: "appStyles") as? [String: String] ?? [:]
        styleElsewhere = StyleKind(rawValue: d.string(forKey: "styleElsewhere") ?? "")
        handsFree = d.object(forKey: "handsFree") as? Bool ?? true
        microphone = d.string(forKey: "microphone") ?? ""
        sound = d.bool(forKey: "sound")
        slang = d.object(forKey: "slang") as? Bool ?? true
        cleanUp = d.object(forKey: "cleanUp") as? Bool ?? true
        style = StyleKind(rawValue: d.string(forKey: "style") ?? "")
        retention = Retention(rawValue: d.string(forKey: "retention") ?? "") ?? .week
        sync = d.object(forKey: "sync") as? Bool ?? true
        finishedSetup = d.bool(forKey: "finishedSetup")
        openAtLogin = SMAppService.mainApp.status == .enabled
    }
}
