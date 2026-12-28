import Foundation
import HuggingFace
import MLXHuggingFace
import MLXLLM
import MLXLMCommon
import MurmurCore
import Scoring
import Tokenizers

setbuf(stdout, nil)
let args = CommandLine.arguments
switch args.dropFirst().first {
case "mlx":
    let dir = modelsDir.appending(path: args[2]); let t0 = Date()
    let model = try await loadModelContainer(from: dir, using: #huggingFaceTokenizerLoader())
    print("loaded in \(String(format: "%.1f", Date().timeIntervalSince(t0))) s")
    let history: [Chat.Message] = [.system(CleanupPrompt.instructions)] + CleanupPrompt.examples.flatMap { [.user($0.0), .assistant($0.1)] }
    func run(_ text: String) async throws -> String {
        let s = ChatSession(model, history: history, generateParameters: GenerateParameters(maxTokens: 300, temperature: 0), additionalContext: ["enable_thinking": false])
        return try await s.respond(to: text)
    }
    _ = try await run("Warm up.")
    await score(args[2], limit: nil, run: run)
case "cleanup": // cleanup <model folder> <cases.tsv> <out.json>: Murmur's own clean-up, with this model inside it.
    struct Row: Encodable { var input, final, rules, model, rejected: String; var usedModel: Bool; var ms: Double }
    let model = try await loadModelContainer(from: modelsDir.appending(path: args[2]), using: #huggingFaceTokenizerLoader())
    let history: [Chat.Message] = [.system(AppleRewriter.instructions)] + AppleRewriter.examples.flatMap { [.user("Transcript: " + $0.0), .assistant($0.1)] }
    let ask: @Sendable (String) async throws -> String = { s in
        let c = ChatSession(model, history: history, generateParameters: GenerateParameters(maxTokens: 300, temperature: 0), additionalContext: ["enable_thinking": false])
        return try await c.respond(to: "Transcript: " + s)
    }
    _ = try await ask("Hi, no, hello.")
    var rows: [Row] = []
    for l in try String(contentsOfFile: args[3], encoding: .utf8).split(separator: "\n") {
        let said = String(l.split(separator: "\t")[1]), t = Date()
        let r: Cleanup.Result = await Cleanup.run(said, model: ask)
        let ms = -t.timeIntervalSinceNow * 1000
        let rules: Cleanup.Result = await Cleanup.run(said, model: nil)
        rows.append(Row(input: said, final: r.text, rules: rules.text, model: r.edits.map { $0.wrote }.joined(separator: " | "), rejected: r.edits.compactMap { $0.refused }.joined(separator: "; "), usedModel: !r.edits.isEmpty, ms: ms))
    }
    try JSONEncoder().encode(rows).write(to: URL(filePath: args[4]))
default: print("usage: Bakeoff mlx <folder>")
}
