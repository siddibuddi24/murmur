import Foundation

public let modelsDir = URL.homeDirectory.appending(path: "Library/Application Support/Murmur/Models")

/// Run every case through a model and report.
public func score(_ name: String, limit: Int?, run: (String) async throws -> String) async {
    var pass = 0, caught = 0, slipped = 0, falseAlarm = 0; var times: [Double] = []; var byKind: [String: (Int, Int)] = [:]
    for c in cases.prefix(limit ?? cases.count) {
        let t0 = Date(); var out: String
        do { out = try await run(c.input) } catch { out = "<<error: \(error)>>" }
        times.append(Date().timeIntervalSince(t0))
        out = out.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "’", with: "'")
        let bad = c.must.filter { !has($0, out) } + c.mustNot.filter { has($0, out) }.map { "NOT " + $0 }
        let reject = validate(input: c.input, output: out)
        var k = byKind[c.kind] ?? (0, 0); k.1 += 1
        if bad.isEmpty { pass += 1; k.0 += 1; if let reject { falseAlarm += 1; print("  false alarm [\(reject)] \(out.debugDescription)") } }
        else { if reject != nil { caught += 1 } else { slipped += 1 }
            print("  \(reject == nil ? "SLIPPED" : "caught ") [\(c.kind)] \(c.input)\n           -> \(out.prefix(220).debugDescription)  failed: \(bad)") }
        byKind[c.kind] = k
    }
    let s = times.sorted()
    print("RESULT \(name): \(pass)/\(times.count) correct | wrong but caught \(caught) | wrong and slipped \(slipped) | false alarms \(falseAlarm) | median \(String(format: "%.2f", s[s.count/2])) s, slowest \(String(format: "%.2f", s.last!)) s")
    print("  by kind: " + byKind.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value.0)/\($0.value.1)" }.joined(separator: ", "))
}

