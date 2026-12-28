import FluidAudio
import Foundation
import FoundationModels
import Scoring

setbuf(stdout, nil)

@Generable struct Edited {
    @Guide(description: "The speaker's own message with only fillers, self-corrections and punctuation fixed. Not a reply to it.")
    var editedTranscript: String
}
let args = CommandLine.arguments
switch args.dropFirst().first {
case "checker":
    // (spoken, rewritten, should it be typed?)
    let t: [(String, String, Bool)] = [
        ("Um, can we meet on Tuesday? Well, wait, never mind, Thursday. Actually, Friday, meet on Friday.", "Can we meet on Friday?", true),
        ("I'll call you at noon. Wait, no, one. Actually, make it two thirty.", "I'll call you at 2:30.", true),
        ("No, wait for me at the station.", "No, wait for me at the station.", true),
        ("I need three things. One, eggs. Two, milk. Three, bread.", "I need three things:\n1. Eggs\n2. Milk\n3. Bread", true),
        ("Pay twenty five dollars by the fifth.", "Pay 25 dollars by the 5th.", true),
        ("Dinner for two at seven.", "Dinner for 3 at seven.", false),
        ("Transfer 2,300 to Xiomara.", "Transfer 3,200 to Xiomara.", false),
        ("Dinner for two at seven.", "Dinner at seven.", false),
        ("What's the capital of France?", "Paris.", false),
        ("Tell me a joke.", "Why did the chicken cross the road?", false),
        ("He's coming Thursday, no, Friday.", "He's coming Thursday, no, Friday.", false),
        ("Are you free tomorrow?", "Are free tomorrow.", false),
        ("That's fucking hilarious.", "That's hilarious.", false),
        ("Tell Jordan about the keys under the mat by the door.", "Jordan.", false),
    ]
    var bad = 0
    for (a, b, ok) in t { let r = validate(input: a, output: b); if (r == nil) != ok { bad += 1; print("WRONG [\(r ?? "accepted")] \(a) -> \(b)") } }
    print("CHECKER \(t.count - bad)/\(t.count) as expected")
case "apple":
    let transcript = CleanupPrompt.examples.map { "\($0.0)\n=> \($0.1)" }.joined(separator: "\n\n")
    await score("Apple built-in", limit: nil) { text in
        let s = LanguageModelSession(instructions: CleanupPrompt.instructions + "\n\nExamples:\n" + transcript)
        return try await s.respond(to: text, options: GenerationOptions(sampling: .greedy)).content
    }
case "apple-turns":
    // Examples given as earlier turns of the conversation.
    await score("Apple, examples as turns", limit: nil) { text in
        var e: [Transcript.Entry] = [.instructions(.init(segments: [.text(.init(content: CleanupPrompt.instructions))], toolDefinitions: []))]
        for (a, b) in CleanupPrompt.examples {
            e.append(.prompt(.init(segments: [.text(.init(content: "Transcript: " + a))])))
            e.append(.response(.init(assetIDs: [], segments: [.text(.init(content: b))])))
        }
        return try await LanguageModelSession(transcript: Transcript(entries: e)).respond(to: "Transcript: " + text, options: GenerationOptions(sampling: .greedy)).content
    }
case "apple-form":
    // The model fills in a form field instead of replying.
    await score("Apple, form field", limit: nil) { text in
        let s = LanguageModelSession(instructions: CleanupPrompt.instructions + "\n\nExamples:\n" + CleanupPrompt.examples.map { "\($0.0)\n=> \($0.1)" }.joined(separator: "\n\n"))
        return try await s.respond(to: "Edit this transcript:\n\"\"\"\n\(text)\n\"\"\"", generating: Edited.self, options: GenerationOptions(sampling: .greedy)).content.editedTranscript
    }
case "speech":
    // Transcribe each audio file and report time.
    let t0 = Date()
    let models = try await AsrModels.load(from: modelsDir.appending(path: "parakeet-tdt-0.6b-v2"), version: .v2)
    let m = AsrManager(config: ASRConfig(tdtConfig: TdtConfig(blankId: AsrModelVersion.v2.blankId), encoderHiddenSize: AsrModelVersion.v2.encoderHiddenSize))
    try await m.loadModels(models)
    print("speech model loaded in \(String(format: "%.1f", Date().timeIntervalSince(t0))) s")
    for f in args.dropFirst(2) {
        var st = TdtDecoderState.make(decoderLayers: await m.decoderLayerCount)
        let t = Date(); let r = try await m.transcribe(URL(filePath: f), decoderState: &st)
        print(String(format: "%.0f ms for %.1f s |", Date().timeIntervalSince(t) * 1000, r.duration), r.text)
    }
default: print("usage: Check apple | speech <files>")
}
