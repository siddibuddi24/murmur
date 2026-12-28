// The typing keys: letters, numbers, symbols. Draws the keys and turns touches into key presses.
import UIKit

enum Look {
    private static func pair(_ l: UInt32, _ d: UInt32) -> UIColor { UIColor { $0.userInterfaceStyle == .dark ? hex(d) : hex(l) } }
    static func hex(_ v: UInt32) -> UIColor { UIColor(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
    static let key = pair(0xffffff, 0x4a4a47), quiet = pair(0xe3dfd3, 0x343432), pressed = pair(0xd6d1c2, 0x5c5b56)
    static let text = pair(0x3d3929, 0xf1f1ef), muted = pair(0x6e6d68, 0xb7b5a9), field = pair(0xffffff, 0x30302e), line = pair(0xb4b2a7, 0x52514a)
    static let button = hex(0xb4552d), accent = pair(0xc96442, 0xd97757)
    static func font(_ size: CGFloat, _ weight: UIFont.Weight = .regular) -> UIFont {
        let d = UIFontDescriptor(fontAttributes: [.family: "Outfit", .traits: [UIFontDescriptor.TraitKey.weight: weight]])
        return UIFont(descriptor: d, size: size)
    }
}

final class KeysView: UIView {
    enum Key: Equatable { case text(String), shift, delete, page(Page), space, enter, gap }
    enum Page { case letters, numbers, symbols }
    enum Shift { case off, on, locked }

    var onText: ((String) -> Void)?
    var onDelete: (() -> Void)?
    var onEnter: (() -> Void)?
    /// Sliding on the space bar moves the cursor by this many characters.
    var onMove: ((Int) -> Void)?
    var enterTitle = "return" { didSet { if oldValue != enterTitle { rebuild() } } }
    private(set) var shift = Shift.off
    private(set) var page = Page.letters
    /// A real button, because iOS wants the touches itself.
    let globe = UIButton(type: .system)
    var showsGlobe = false { didSet { if oldValue != showsGlobe { rebuild() } } }

    private struct Cell { let key: Key; let frame: CGRect; let view: KeyView }
    private var cells: [Cell] = []
    private var builtFor = CGSize.zero
    private var active: [UITouch: Int] = [:]
    private var lastShiftTap = 0.0
    private var repeatTimer: Timer?
    private var slide: (touch: UITouch, x: CGFloat, moved: Bool)?
    private let bubble = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        globe.setImage(UIImage(systemName: "globe", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18)), for: .normal)
        globe.tintColor = Look.text; globe.backgroundColor = Look.quiet; globe.layer.cornerRadius = 9; globe.accessibilityLabel = "Next keyboard"
        bubble.font = Look.font(30); bubble.textAlignment = .center; bubble.textColor = Look.text; bubble.backgroundColor = Look.key
        bubble.layer.cornerRadius = 11; bubble.layer.masksToBounds = true; bubble.isHidden = true; bubble.isAccessibilityElement = false
        addSubview(bubble)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() { super.layoutSubviews(); if bounds.size != builtFor { rebuild() } }

    func setShift(_ s: Shift) { if s != shift { shift = s; rebuild() } }
    func setPage(_ p: Page) { if p != page { page = p; rebuild() } }

    // MARK: Drawing

    private func rows() -> [[(Key, CGFloat)]] {
        func t(_ s: String) -> [(Key, CGFloat)] { s.map { (.text(String($0)), 1) } }
        let up = shift != .off, bottom: [(Key, CGFloat)] = [(.page(page == .letters ? .numbers : .letters), showsGlobe ? 1.25 : 2.3)] + (showsGlobe ? [(.gap, 1.15)] : []) + [(.space, 5.3), (.enter, 2.3)]
        switch page {
        case .letters:
            return [t(up ? "QWERTYUIOP" : "qwertyuiop"), [(.gap, 0.5)] + t(up ? "ASDFGHJKL" : "asdfghjkl"), [(.shift, 1.4), (.gap, 0.1)] + t(up ? "ZXCVBNM" : "zxcvbnm") + [(.gap, 0.1), (.delete, 1.4)], bottom]
        case .numbers, .symbols:
            let n = page == .numbers
            return [t(n ? "1234567890" : "[]{}#%^*+="), t(n ? "-/:;()$&@\"" : "_\\|~<>€£¥•"), [(.page(n ? .symbols : .numbers), 1.4), (.gap, 0.1)] + ".,?!'".map { (.text(String($0)), 1.4) } + [(.gap, 0.1), (.delete, 1.4)], bottom]
        }
    }
    private func rebuild() {
        guard bounds.width > 0 else { return }
        builtFor = bounds.size
        let unit = (bounds.width - 6) / 10, h = bounds.height / 4
        cells.forEach { $0.view.removeFromSuperview() }; cells = []
        globe.isHidden = !showsGlobe
        for (r, row) in rows().enumerated() {
            var x: CGFloat = 3
            for (key, w) in row {
                let f = CGRect(x: x, y: CGFloat(r) * h, width: w * unit, height: h); x += w * unit
                if key == .gap { if r == 3 { globe.frame = f.insetBy(dx: 3, dy: 5) }; continue }
                let v = KeyView(frame: f.insetBy(dx: 3, dy: 5)); style(v, key); addSubview(v)
                v.onActivate = { [weak self] in self?.press(key) }
                cells.append(Cell(key: key, frame: f, view: v))
            }
        }
        if showsGlobe, globe.superview == nil { addSubview(globe) }
        bringSubviewToFront(bubble)
        for i in active.values where i < cells.count { cells[i].view.isPressed = true }
    }
    private func style(_ v: KeyView, _ key: Key) {
        switch key {
        case .text(let s): v.set(title: s, size: page == .letters ? 23 : 21, quiet: false, name: s)
        case .space: v.set(title: "space", size: 16, quiet: false, name: "space")
        case .enter: v.set(title: enterTitle, size: 16, quiet: true, name: enterTitle)
        case .page(let p): v.set(title: p == .letters ? "ABC" : p == .numbers ? "123" : "#+=", size: 16, quiet: true, name: p == .letters ? "letters" : p == .numbers ? "numbers" : "symbols")
        case .shift: v.set(symbol: shift == .off ? "shift" : shift == .on ? "shift.fill" : "capslock.fill", name: shift == .locked ? "caps lock" : "shift")
        case .delete: v.set(symbol: "delete.left", name: "delete")
        case .gap: break
        }
    }

    // MARK: Touches

    /// The nearest key, so a tap between two keys still counts.
    private func index(at p: CGPoint) -> Int? {
        cells.indices.min { d(cells[$0].frame, p) < d(cells[$1].frame, p) }
    }
    private func d(_ r: CGRect, _ p: CGPoint) -> CGFloat { hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY)) }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        // Fast typing: the next finger lands before the last one lifts.
        for (t, i) in active where i < cells.count { if case .text = cells[i].key { finish(t, i) } }
        for t in touches {
            guard let i = index(at: t.location(in: self)) else { continue }
            active[t] = i; cells[i].view.isPressed = true; showBubble(i)
            switch cells[i].key {
            case .delete: press(.delete); startRepeating()
            case .shift, .page: press(cells[i].key)
            case .space: slide = (t, t.location(in: self).x, false)
            default: break
            }
        }
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            let p = t.location(in: self)
            if let s = slide, s.touch == t {
                let steps = Int((p.x - s.x) / 9)
                if s.moved ? steps != 0 : abs(p.x - s.x) > 18 { slide = (t, s.x + CGFloat(steps) * 9, true); onMove?(steps) }
                continue
            }
            guard let old = active[t], old < cells.count, case .text = cells[old].key, let i = index(at: p), i != old, case .text = cells[i].key else { continue }
            cells[old].view.isPressed = false; cells[i].view.isPressed = true; active[t] = i; showBubble(i)
        }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            guard let i = active[t] else { continue }
            if let s = slide, s.touch == t { slide = nil; active[t] = nil; cells[i].view.isPressed = false; if !s.moved { press(.space) }; continue }
            finish(t, i)
        }
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches { if let i = active.removeValue(forKey: t), i < cells.count { cells[i].view.isPressed = false } }
        slide = nil; stopRepeating(); bubble.isHidden = true
    }
    private func finish(_ t: UITouch, _ i: Int) {
        active[t] = nil; stopRepeating(); bubble.isHidden = true
        guard i < cells.count else { return }
        cells[i].view.isPressed = false
        switch cells[i].key { case .text, .enter: press(cells[i].key); default: break }
    }
    private func press(_ key: Key) {
        switch key {
        case .text(let s):
            onText?(s)
            if page == .letters, shift == .on { setShift(.off) }
            // Like Apple's keyboard, an apostrophe goes straight back to letters.
            if s == "'" { setPage(.letters) }
        case .space: onText?(" "); setPage(.letters)
        case .enter: onEnter?(); setPage(.letters)
        case .delete: onDelete?()
        case .page(let p): setPage(p)
        case .shift:
            let now = CACurrentMediaTime()
            setShift(now - lastShiftTap < 0.35 ? .locked : shift == .off ? .on : .off); lastShiftTap = now
        case .gap: break
        }
    }
    private func startRepeating() {
        stopRepeating()
        repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            self?.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.09, repeats: true) { [weak self] _ in self?.onDelete?() }
        }
    }
    func stopRepeating() { repeatTimer?.invalidate(); repeatTimer = nil }
    private func showBubble(_ i: Int) {
        guard case .text(let s) = cells[i].key else { bubble.isHidden = true; return }
        let f = cells[i].view.frame, w = max(f.width + 14, 44)
        bubble.text = s; bubble.frame = CGRect(x: min(max(f.midX - w / 2, 2), bounds.width - w - 2), y: f.minY - 50, width: w, height: 50); bubble.isHidden = false
    }
}

final class KeyView: UIView {
    var onActivate: (() -> Void)?
    var isPressed = false { didSet { backgroundColor = isPressed ? Look.pressed : base } }
    private var base = Look.key
    private let label = UILabel(), image = UIImageView()
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false; isAccessibilityElement = true; accessibilityTraits = .keyboardKey
        layer.cornerRadius = 9; layer.shadowColor = UIColor.black.cgColor; layer.shadowOpacity = 0.16; layer.shadowRadius = 0; layer.shadowOffset = .init(width: 0, height: 1)
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: 9).cgPath
        label.frame = bounds; label.textAlignment = .center; label.textColor = Look.text; label.adjustsFontSizeToFitWidth = true; label.minimumScaleFactor = 0.6
        image.frame = bounds; image.contentMode = .center; image.tintColor = Look.text
        addSubview(label); addSubview(image)
    }
    required init?(coder: NSCoder) { fatalError() }
    func set(title: String = "", symbol: String? = nil, size: CGFloat = 16, quiet: Bool = true, name: String) {
        label.text = title; label.font = Look.font(size, quiet ? .medium : .regular); accessibilityLabel = name
        image.image = symbol.flatMap { UIImage(systemName: $0, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18)) }
        base = quiet || symbol != nil ? Look.quiet : Look.key; backgroundColor = base
    }
    override func accessibilityActivate() -> Bool { onActivate?(); return onActivate != nil }
}
