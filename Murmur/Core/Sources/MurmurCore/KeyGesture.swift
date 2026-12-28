import Foundation

/// Turns presses of the talk key into dictation commands.
///
/// Hold and release: dictate. Double-tap: hands-free until the next tap.
/// Recording begins on every key-down, so the first word is never clipped;
/// a press that turns out to be a tap or a keyboard shortcut is discarded.
public struct KeyGesture {
    public enum Event: Equatable { case down, up, otherKey, escape }
    public enum Command: Equatable {
        case begin       // start recording
        case handsFree   // keep recording without the key
        case finish      // stop and type
        case discard     // throw away silently: it was a tap or a shortcut
        case cancel      // the user pressed Esc
    }
    private enum State: Equatable { case idle, holding(since: TimeInterval, second: Bool), tapped(at: TimeInterval), handsFree, finishing }

    /// A shorter press is a tap, not a dictation.
    public static let minimumHold: TimeInterval = 0.28
    /// The second tap must start this soon after the first ends.
    public static let doubleTapGap: TimeInterval = 0.4
    /// Another key this early means a shortcut or an accent (⌥E), not speech.
    public static let shortcutWindow: TimeInterval = 0.6

    public var allowsHandsFree: Bool
    /// Any other key, however late, means a shortcut. For ⌘, which is held for all kinds of things.
    public var strict = false
    private var state = State.idle

    public init(allowsHandsFree: Bool = true) { self.allowsHandsFree = allowsHandsFree }

    public var isRecording: Bool {
        switch state { case .holding, .handsFree, .finishing: true; case .idle, .tapped: false }
    }

    public mutating func handle(_ event: Event, at t: TimeInterval) -> Command? {
        switch (state, event) {
        case (.idle, .down):
            state = .holding(since: t, second: false); return .begin
        case (.tapped(let at), .down):
            state = .holding(since: t, second: t - at <= Self.doubleTapGap); return .begin
        case (.holding(let since, let second), .up):
            if t - since >= Self.minimumHold { state = .idle; return .finish }
            if second, allowsHandsFree { state = .handsFree; return .handsFree }
            state = .tapped(at: t); return .discard
        case (.holding(let since, _), .otherKey):
            // Later than this it is a brushed key; losing the speech would be worse.
            guard strict || t - since < Self.shortcutWindow else { return nil }
            state = .idle; return .discard
        case (.holding, .escape), (.handsFree, .escape), (.finishing, .escape):
            state = .idle; return .cancel
        case (.handsFree, .down):
            state = .finishing; return nil
        case (.finishing, .up):
            // On release, so the talk key can't mix with the paste shortcut.
            state = .idle; return .finish
        case (.tapped, .otherKey), (.tapped, .escape):
            state = .idle; return nil
        default: return nil
        }
    }

    /// Hands-free started from the menu.
    public mutating func startHandsFree() { state = .handsFree }
    /// The recording ended some other way: a pill button, an error, the time limit.
    public mutating func reset() { state = .idle }
}
