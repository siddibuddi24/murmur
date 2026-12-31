import AppKit
import os
import MurmurCore

let log = Logger(subsystem: "app.murmur.mac", category: "app")

/// Watches the talk key everywhere. Needs Accessibility permission.
/// Runs on its own thread so a busy app window can never slow down typing.
final class KeyListener: @unchecked Sendable {
    enum Role { case talk, edit }
    struct Shared {
        var talk = TalkKey.rightOption, edit: TalkKey?, down: Role?, recording = false, prompts = true
        func role(_ code: Int64) -> (Role, UInt64)? { code == talk.keyCode ? (.talk, talk.flag) : code == edit?.keyCode ? (.edit, edit!.flag) : nil }
    }
    private let shared = OSAllocatedUnfairLock(initialState: Shared())
    private var tap: CFMachPort?
    private var thread: Thread?
    /// Called on the main thread.
    var onEvent: (@MainActor (KeyGesture.Event, Role?, TimeInterval) -> Void)?
    var onPasteLast: (@MainActor () -> Void)?
    var onAddWord: (@MainActor () -> Void)?
    var onPrompt: (@MainActor () -> Void)?

    var isRunning: Bool { tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }
    func use(_ talk: TalkKey, edit: TalkKey?, prompts: Bool) { shared.withLock { $0.talk = talk; $0.edit = edit; $0.prompts = prompts; $0.down = nil } }
    /// While true, Esc cancels the dictation instead of reaching the app.
    func setRecording(_ on: Bool) { shared.withLock { $0.recording = on } }

    @discardableResult func start() -> Bool {
        if isRunning { return true }
        stop()
        let mask = CGEventMask(1 << CGEventType.flagsChanged.rawValue | 1 << CGEventType.keyDown.rawValue | 1 << CGEventType.leftMouseDown.rawValue)
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, info in
                let me = Unmanaged<KeyListener>.fromOpaque(info!).takeUnretainedValue()
                return me.handle(type, event) ? nil : Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        tap = port
        let t = Thread {
            let source = CFMachPortCreateRunLoopSource(nil, port, 0)
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            while !Thread.current.isCancelled { CFRunLoopRunInMode(.defaultMode, 1, false) }
        }
        t.name = "Murmur key listener"; t.qualityOfService = .userInteractive; t.start(); thread = t
        return true
    }
    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        thread?.cancel(); tap = nil; thread = nil
    }

    /// Returns true to swallow the event.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            // A release may have been missed while it was off.
            return false
        }
        let now = ProcessInfo.processInfo.systemUptime
        if type == .leftMouseDown {
            // ⌘-click is a shortcut, not a request to change text.
            if shared.withLock({ $0.down == .edit }) { send(.otherKey, now) }
            return false
        }
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        if type == .flagsChanged {
            let flags = event.flags.rawValue
            let change: (KeyGesture.Event, Role?)? = shared.withLock { s in
                guard let (role, flag) = s.role(code), s.down == nil || s.down == role else { return s.down == nil ? nil : (.otherKey, nil) }
                let down = flags & flag != 0
                guard down != (s.down == role) else { return nil }
                s.down = down ? role : nil
                return (down ? .down : .up, role)
            }
            if let change { send(change.0, now, change.1) }
            return false
        }
        // ⌃⌘V pastes the last dictation again; ⌃⌘A adds the selected word to the dictionary.
        let f = event.flags
        if code == 9 || code == 0, f.contains(.maskControl), f.contains(.maskCommand), !f.contains(.maskShift), !f.contains(.maskAlternate) {
            DispatchQueue.main.async { MainActor.assumeIsolated { (code == 9 ? self.onPasteLast : self.onAddWord)?() } }
            return true
        }
        let s = shared.withLock { $0 }
        // ⌥2 writes a prompt. With the right ⌥ it has started a recording, which has to go first.
        if code == 19, s.prompts, f.contains(.maskAlternate), f.isDisjoint(with: [.maskCommand, .maskControl, .maskShift]) {
            guard event.getIntegerValueField(.keyboardEventAutorepeat) == 0 else { return true }
            if s.recording || s.down != nil { send(.otherKey, now) }
            DispatchQueue.main.async { MainActor.assumeIsolated { self.onPrompt?() } }
            return true
        }
        guard s.recording || s.down != nil else { return false }
        if code == 53, s.recording { send(.escape, now); return true }
        send(.otherKey, now)
        return false
    }
    private func send(_ e: KeyGesture.Event, _ t: TimeInterval, _ role: Role? = nil) {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.onEvent?(e, role, t) } }
    }
}
