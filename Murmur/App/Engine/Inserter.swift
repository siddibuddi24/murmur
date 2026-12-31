import AppKit
import ApplicationServices
import MurmurCore

/// Puts text at the cursor of whatever app is in front.
@MainActor final class Inserter {
    enum Place { case text(before: Character?), unsure, nowhere }
    private var loan: ClipboardLoan?

    /// Returns false when there was no text box; the text is on the clipboard then.
    func insert(_ text: String) async -> Bool {
        // Our own window (the "Try it" box) needs no permission.
        if NSApp.isActive, let window = NSApp.keyWindow {
            if let view = window.firstResponder as? NSTextView, view.isEditable {
                let at = view.selectedRange().location
                let before = at > 0 ? (view.string as NSString).substring(with: NSRange(location: at - 1, length: 1)).first : nil
                view.insertText(Spacing.fitted(text, after: before), replacementRange: view.selectedRange())
                return true
            }
            copy(text); return false
        }
        switch Self.place() {
        case .nowhere: copy(text); return false
        case .text(let before): await paste(Spacing.fitted(text, after: before))
        // Some apps don't describe their text boxes. Paste, and the text is in Home either way.
        case .unsure: await paste(text)
        }
        return true
    }

    func copy(_ text: String) {
        loan = nil
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string)
    }

    private func paste(_ text: String) async {
        loan?.restore()
        let mine = ClipboardLoan(text); loan = mine
        Self.press(9)
        // The app reads the clipboard a moment later; slow web apps need the wait.
        Task { try? await Task.sleep(for: .milliseconds(700)); if loan === mine { mine.restore(); loan = nil } }
    }

    /// The text selected in the front app, or nil.
    func selection() async -> String? {
        if NSApp.isActive {
            if let view = NSApp.keyWindow?.firstResponder as? NSTextView {
                let r = view.selectedRange(); return r.length > 0 ? (view.string as NSString).substring(with: r) : nil
            }
            return await copied { NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil) }
        }
        if let app = NSWorkspace.shared.frontmostApplication {
            let root = AXUIElementCreateApplication(app.processIdentifier); AXUIElementSetMessagingTimeout(root, 0.25)
            if let e: AXUIElement = Self.value(root, kAXFocusedUIElementAttribute) {
                AXUIElementSetMessagingTimeout(e, 0.25)
                if let sub: String = Self.value(e, kAXSubroleAttribute), sub == kAXSecureTextFieldSubrole { return nil }
                if let s: String = Self.value(e, kAXSelectedTextAttribute), !s.isEmpty { return s }
            }
        }
        // Apps that don't describe their text still answer ⌘C.
        return await copied { Self.press(8) }
    }
    private func copied(_ copy: () -> Void) async -> String? {
        loan?.restore(); loan = nil
        let l = ClipboardLoan(""); copy()
        for _ in 0..<16 { try? await Task.sleep(for: .milliseconds(25)); if l.copied != nil { break } }
        let s = l.copied; l.restore(evenIfChanged: true)
        return s?.isEmpty == false ? s : nil
    }
    private static func press(_ key: CGKeyCode) {
        let source = CGEventSource(stateID: .privateState)
        // ⌘ itself goes down and up too, or the system keeps thinking it is held.
        let steps: [(CGKeyCode, Bool, CGEventFlags)] = [(55, true, .maskCommand), (key, true, .maskCommand), (key, false, .maskCommand), (55, false, [])]
        for (k, down, flags) in steps { let e = CGEvent(keyboardEventSource: source, virtualKey: k, keyDown: down); e?.flags = flags; e?.post(tap: .cghidEventTap) }
    }
    /// Swaps `old` for `new`, only in a text box where exactly `old` is still selected.
    func replaceSelection(_ old: String, with new: String) async {
        if NSApp.isActive {
            guard let v = NSApp.keyWindow?.firstResponder as? NSTextView, v.isEditable, (v.string as NSString).substring(with: v.selectedRange()) == old else { return }
            v.insertText(new, replacementRange: v.selectedRange()); return
        }
        guard case .text = Self.place(), let app = NSWorkspace.shared.frontmostApplication else { return }
        let root = AXUIElementCreateApplication(app.processIdentifier); AXUIElementSetMessagingTimeout(root, 0.25)
        guard let e: AXUIElement = Self.value(root, kAXFocusedUIElementAttribute), let now: String = Self.value(e, kAXSelectedTextAttribute), now == old else { return }
        await paste(new)
    }

    /// Whether `text` sits right before the cursor, as it does after a dictation. `keep` leaves it selected.
    func select(before text: String, keep: Bool) -> Bool {
        let n = (text as NSString).length
        if NSApp.isActive {
            guard let v = NSApp.keyWindow?.firstResponder as? NSTextView, v.isEditable else { return false }
            let r = v.selectedRange(), s = NSRange(location: r.location - n, length: n)
            guard r.length == 0, s.location >= 0, (v.string as NSString).substring(with: s) == text else { return false }
            if keep { v.setSelectedRange(s) }; return true
        }
        guard let app = NSWorkspace.shared.frontmostApplication, !Self.terminals.contains(app.bundleIdentifier ?? "") else { return false }
        let root = AXUIElementCreateApplication(app.processIdentifier); AXUIElementSetMessagingTimeout(root, 0.25)
        guard let e: AXUIElement = Self.value(root, kAXFocusedUIElementAttribute), let v: AXValue = Self.value(e, kAXSelectedTextRangeAttribute) else { return false }
        AXUIElementSetMessagingTimeout(e, 0.25)
        var r = CFRange(); guard AXValueGetValue(v, .cfRange, &r), r.length == 0, r.location >= n else { return false }
        var s = CFRange(location: r.location - n, length: n)
        guard let range = AXValueCreate(.cfRange, &s) else { return false }
        AXUIElementSetAttributeValue(e, kAXSelectedTextRangeAttribute as CFString, range)
        let found = (Self.value(e, kAXSelectedTextAttribute) as String?) == text
        if found, keep { return true }
        // Left selected, it would vanish at the next key press.
        if let back = AXValueCreate(.cfRange, &r) { AXUIElementSetAttributeValue(e, kAXSelectedTextRangeAttribute as CFString, back) }
        return found
    }
    /// Text on screen there can be selected but not changed, and pasted lines could run as commands.
    private static let terminals: Set<String> = ["com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.mitchellh.ghostty", "net.kovidgoyal.kitty", "org.alacritty", "com.github.wez.wezterm"]

    /// Puts `new` where `old` is selected. False means it was copied instead.
    func replace(_ old: String, with new: String) async -> Bool {
        if NSApp.isActive {
            guard let v = NSApp.keyWindow?.firstResponder as? NSTextView, v.isEditable, (v.string as NSString).substring(with: v.selectedRange()) == old else { copy(new); return false }
            v.insertText(new, replacementRange: v.selectedRange()); return true
        }
        guard let app = NSWorkspace.shared.frontmostApplication, !Self.terminals.contains(app.bundleIdentifier ?? "") else { copy(new); return false }
        let root = AXUIElementCreateApplication(app.processIdentifier); AXUIElementSetMessagingTimeout(root, 0.25)
        if let e: AXUIElement = Self.value(root, kAXFocusedUIElementAttribute) {
            // Text on a web page can be selected but not changed.
            if let role: String = Self.value(e, kAXRoleAttribute), role == "AXWebArea" || role == kAXStaticTextRole { copy(new); return false }
            // The user moved on while the model was working.
            if let now: String = Self.value(e, kAXSelectedTextAttribute), !now.isEmpty || Self.isText(e), now != old { copy(new); return false }
        }
        if case .nowhere = Self.place() { copy(new); return false }
        await paste(new); return true
    }
    private static func isText(_ e: AXUIElement) -> Bool { (value(e, kAXRoleAttribute) as String?).map { [kAXTextFieldRole, kAXTextAreaRole].contains($0) } ?? false }
    /// For the rehearsal only.
    static func selectAll() { press(0) }
    static func promptKeys(right: Bool) {
        let source = CGEventSource(stateID: .hidSystemState), alt = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | (right ? 0x40 : 0x20)), k: CGKeyCode = right ? 61 : 58
        for (key, down, flags) in [(k, true, alt), (19, true, alt), (19, false, alt), (k, false, [])] as [(CGKeyCode, Bool, CGEventFlags)] { let e = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down); e?.flags = flags; e?.post(tap: .cghidEventTap) }
    }
    /// Undoes the last change, but only in the app it was made in.
    func undo(in app: pid_t?) -> Bool {
        guard let app, NSWorkspace.shared.frontmostApplication?.processIdentifier == app else { return false }
        Self.press(6); return true
    }

    /// The app in front, and the page when it is a browser. The address is used
    /// for the style and then forgotten.
    static func front() -> (id: String, name: String, url: URL?) {
        if NSApp.isActive { return (Bundle.main.bundleIdentifier ?? "", "Murmur", nil) }
        guard let app = NSWorkspace.shared.frontmostApplication, let id = app.bundleIdentifier else { return ("", "", nil) }
        guard AppStyles.browsers.contains(id) else { return (id, app.localizedName ?? "", nil) }
        let root = AXUIElementCreateApplication(app.processIdentifier); AXUIElementSetMessagingTimeout(root, 0.15)
        var url: URL?, e: AXUIElement? = value(root, kAXFocusedUIElementAttribute)
        let limit = Date(timeIntervalSinceNow: 0.2)
        for _ in 0..<60 {
            guard let now = e, Date() < limit else { break }
            AXUIElementSetMessagingTimeout(now, 0.1)
            // The outermost page wins: Gmail's message box is a page inside a page.
            if let role: String = value(now, kAXRoleAttribute), role == "AXWebArea", let u: URL = value(now, kAXURLAttribute), u.host() != nil { url = u }
            e = value(now, kAXParentAttribute)
        }
        if url == nil, let w: AXUIElement = value(root, kAXFocusedWindowAttribute), let s: String = value(w, kAXDocumentAttribute) { url = URL(string: s) }
        return (id, app.localizedName ?? "", url)
    }

    static func place() -> Place {
        guard let app = NSWorkspace.shared.frontmostApplication else { return .nowhere }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.25)
        guard let focused: AXUIElement = value(root, kAXFocusedUIElementAttribute) else {
            // Finder with nothing selected answers "none"; Electron apps don't answer at all.
            return app.bundleIdentifier == "com.apple.finder" ? .nowhere : .unsure
        }
        AXUIElementSetMessagingTimeout(focused, 0.25)
        if let sub: String = value(focused, kAXSubroleAttribute), sub == kAXSecureTextFieldSubrole { return .nowhere }
        let role: String = value(focused, kAXRoleAttribute) ?? ""
        var settable = DarwinBoolean(false)
        let textRoles = [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole]
        if textRoles.contains(role) { return .text(before: before(focused)) }
        AXUIElementIsAttributeSettable(focused, kAXSelectedTextRangeAttribute as CFString, &settable)
        if settable.boolValue, role != "AXWebArea" { return .text(before: before(focused)) }
        let never = [kAXButtonRole, kAXCheckBoxRole, kAXRadioButtonRole, kAXPopUpButtonRole, kAXSliderRole, kAXImageRole, kAXListRole, kAXTableRole, kAXOutlineRole, kAXBrowserRole, kAXMenuItemRole]
        return never.contains(role) ? .nowhere : .unsure
    }

    private static func before(_ e: AXUIElement) -> Character? {
        guard let v: AXValue = value(e, kAXSelectedTextRangeAttribute) else { return nil }
        var r = CFRange(); guard AXValueGetValue(v, .cfRange, &r), r.location > 0 else { return nil }
        var one = CFRange(location: r.location - 1, length: 1)
        guard let arg = AXValueCreate(.cfRange, &one) else { return nil }
        var out: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(e, kAXStringForRangeParameterizedAttribute as CFString, arg, &out) == .success else { return nil }
        return (out as? String)?.first
    }
    private static func value<T>(_ e: AXUIElement, _ name: String) -> T? {
        var out: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, name as CFString, &out) == .success, let out else { return nil }
        if T.self == AXUIElement.self { return CFGetTypeID(out) == AXUIElementGetTypeID() ? (out as! T) : nil }
        if T.self == AXValue.self { return CFGetTypeID(out) == AXValueGetTypeID() ? (out as! T) : nil }
        return out as? T
    }
}
