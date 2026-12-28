#if os(macOS)
import AppKit

/// Borrows the clipboard for a paste, then puts back what was there.
public final class ClipboardLoan {
    private let board: NSPasteboard
    private let saved: [[NSPasteboard.PasteboardType: Data]]
    private let changeCount: Int

    public init(_ text: String, on board: NSPasteboard = .general) {
        self.board = board
        saved = (board.pasteboardItems ?? []).map { item in
            var d: [NSPasteboard.PasteboardType: Data] = [:]
            for t in item.types { if let data = item.data(forType: t) { d[t] = data } }
            return d
        }
        board.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // Asks clipboard managers not to record this.
        item.setString("", forType: .init("org.nspasteboard.TransientType"))
        item.setString("", forType: .init("org.nspasteboard.ConcealedType"))
        board.writeObjects([item])
        changeCount = board.changeCount
    }

    /// What the front app copied since the loan began.
    public var copied: String? { board.changeCount == changeCount ? nil : board.string(forType: .string) }

    /// Does nothing if something else was copied in the meantime.
    @discardableResult public func restore(evenIfChanged: Bool = false) -> Bool {
        guard evenIfChanged || board.changeCount == changeCount else { return false }
        board.clearContents()
        let items = saved.filter { !$0.isEmpty }.map { d in
            let i = NSPasteboardItem()
            for (t, data) in d { i.setData(data, forType: t) }
            return i
        }
        if !items.isEmpty { board.writeObjects(items) }
        return true
    }
}
#endif
