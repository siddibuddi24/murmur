import MurmurCore
import SwiftUI

/// Teaching a style: words and pieces used on both the Mac and the iPhone.
extension StyleKind {
    /// What to write about, the same for every style, so only the style differs.
    static let lesson = ["Something came up, so Thursday at 3 won’t work", "Ask if Friday is okay", "You’ll still bring the charger Alex left at your place", "You need an answer by tomorrow"]
    var setting: String { switch self { case .casual: "A text to a friend"; case .work: "A message at work"; case .email: "An email" } }
    var heading: String { switch self { case .casual: "How do you text a friend?"; case .work: "How do you message someone at work?"; case .email: "How do you write an email?" } }
    /// Shown as "you say" beside the box, so the effect is visible while typing.
    var example: String {
        switch self {
        case .casual: "Hey, I'm running late because of traffic. Can you just wait for me?"
        case .work: "Hey Priya, can you send me the slides? I'm gonna finish the report tomorrow."
        case .email: "Hi Dr. Chen, can we move my appointment? I'm gonna be away on Monday."
        }
    }
}

extension Training {
    /// Short words they typed themselves.
    func used(_ kind: StyleKind) -> [String] { Style.learn(kind, from: samples).short.values.sorted() }
    /// Those first, then ones they may also use.
    func offered(_ kind: StyleKind) -> [String] {
        let used = used(kind)
        return used + (added + Style.suggestions).filter { !used.contains($0) }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
    }
    mutating func flip(_ a: String, on: Bool, used: Bool, _ kind: StyleKind) {
        // Only one short form per word.
        if on { added.removeAll { $0 == a }; if used { removed.append(a) } }
        else { removed.removeAll { $0 == a }; added.removeAll { Style.long($0) == Style.long(a) }; if !used || style(kind).short[Style.long(a)] != a { added.append(a) } }
    }
}

/// Wraps its children onto as many lines as they need.
struct Flow: Layout {
    var gap: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { place(subviews, proposal.width ?? 600).1 }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, p) in zip(subviews, place(subviews, b.width).0) { v.place(at: .init(x: b.minX + p.x, y: b.minY + p.y), proposal: .unspecified) }
    }
    private func place(_ s: Subviews, _ width: CGFloat) -> ([CGPoint], CGSize) {
        var at: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, h: CGFloat = 0
        for v in s { let z = v.sizeThatFits(.unspecified); if x > 0, x + z.width > width { x = 0; y += h + gap; h = 0 }; at.append(.init(x: x, y: y)); x += z.width + gap; h = max(h, z.height) }
        return (at, .init(width: width, height: y + h))
    }
}

