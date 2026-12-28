import Foundation
import MurmurCore
import UIKit

/// Times the clean-up on this phone: `-bench` as a launch argument. Uses made-up
/// sentences, so what comes out can be written down too. Add `-case 3` for only one of
/// them: iOS freezes the app within seconds when the screen is locked.
enum Bench {
    static let cases: [(String, String)] = [
        ("Um, can we meet on Tuesday? Wait, no, Thursday.", "Can we meet on Thursday?"),
        ("Send it to Mark, no, sorry, to Priya by Friday.", "Send it to Priya by Friday."),
        ("I'll be there at seven, I mean eight.", "I'll be there at eight."),
        ("The food was great, uh, and the music was even better.", "The food was great and the music was even better."),
        ("Can you bring the red jacket? Actually, the black one.", "Can you bring the black jacket?"),
        ("I think we should leave early because the traffic is bad on Fridays and I don't want to miss the start.", "I think we should leave early because the traffic is bad on Fridays and I don't want to miss the start."),
        ("Let's get pizza tonight. Never mind, let's get tacos.", "Let's get tacos."),
        ("Tell her the code is 4417, sorry, 4471.", "Tell her the code is 4471."),
    ]
    static func run() async {
        Timings.add("bench start", ["model": AppleRewriter.isAvailable])
        let state = await MainActor.run { UIApplication.shared.applicationState.rawValue }
        print("bench: app state \(state) (0 is in front)")
        let beat = Task { for n in 0..<60 { print("bench: alive \(n)"); try? await Task.sleep(for: .seconds(1)) } }
        defer { beat.cancel() }
        let only = UserDefaults.standard.object(forKey: "case") == nil ? nil : UserDefaults.standard.integer(forKey: "case")
        for (i, c) in cases.enumerated() where only == nil || only == i {
            print("bench: warm \(i)"); AppleRewriter.warmUp(); print("bench: warmed")
            // Someone would still be talking here.
            try? await Task.sleep(for: .seconds(2))
            let t = Date()
            let r: Cleanup.Result = await Cleanup.run(c.0, model: { try await AppleRewriter.rewrite($0, limit: .seconds(8)) })
            print("bench: done \(i) in \(Int(Date().timeIntervalSince(t) * 1000)) ms: \(r.text) \(r.edits.compactMap(\.refused))")
            Timings.add("bench", ["case": i, "ms": Int(Date().timeIntervalSince(t) * 1000), "asked": !r.edits.isEmpty, "right": r.text == c.1, "refused": r.edits.compactMap(\.refused), "out": r.text])
        }
        Timings.add("bench end")
    }
}
