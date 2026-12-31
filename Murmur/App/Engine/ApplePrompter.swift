import Foundation
import FoundationModels
import os

/// Sorts a rambled request into a prompt, on the device. `Prompts` checks the result.
enum ApplePrompter {
    static let instructions = """
    You rewrite a person's rough, spoken request as a clear prompt that they will paste into an AI assistant. You never answer the request or carry it out.
    First line: what the AI should do, as one full command or question with the main subject in it.
    Then, only when they said such things:
    Context: a list of facts about them and their situation, what they tried, what they think is wrong.
    Requirements: a list of what the result must or must not be, with any limit, tone, length or format.
    Keep every detail, name and number. Say each thing only once. Keep their point of view: "I", "my". Drop filler. Never add an idea, fact, tool, format or detail they did not say. If the request is short, return just the first line.
    """
    static let examples: [(String, String)] = [
        ("um so I need like a text to my landlord, Greg, the heater's been broken for 3 days and he keeps saying he'll come, I wanna be firm but not rude, keep it to like two sentences",
         "Write a text to my landlord, Greg, asking him to fix my broken heater.\n\nContext:\n- The heater has been broken for 3 days.\n- Greg keeps saying he'll come.\n\nRequirements:\n- Firm but not rude.\n- About two sentences."),
        ("how do planes stay in the air, like explain it for a 10 year old", "Explain how planes stay in the air to a 10-year-old."),
        ("my node server crashes whenever two people upload at once, it's fine with one, I think it's the temp file name or maybe the disk is full, figure out what's going on and fix it, but don't touch the database code",
         "Find out why my Node server crashes when two people upload at once, and fix it.\n\nContext:\n- It works fine when only one person uploads.\n- I think the cause is the temp file name, or maybe a full disk.\n\nRequirements:\n- Don't touch the database code."),
        ("should I rent or buy a car for a year in Denver, I drive maybe 40 miles a week and I've got 6000 saved, tell me which and why",
         "Should I rent or buy a car for one year in Denver? Tell me which one and why.\n\nContext:\n- I drive about 40 miles a week.\n- I have $6,000 saved."),
        ("clean up this paragraph", "Clean up this paragraph."),
        ("I gotta tell my coach I'm missing practice tomorrow cause of the dentist", "Write a message to my coach saying I'll miss practice tomorrow because of a dentist appointment."),
        ("so I'm opening a little bookstore and I want a logo for it, round, kind of hand drawn, with an owl, just black and white, no words in it, it has to still look good really small",
         "Design a logo for the little bookstore I'm opening.\n\nRequirements:\n- Round and hand-drawn.\n- Shows an owl.\n- Black and white only.\n- No words in it.\n- Still looks good at a very small size."),
        ("read my resume and tell me if it's any good, it's for an internship at a bank, be harsh, and don't fix the wording just tell me what to cut, oh and it has to stay on one page",
         "Read my resume and tell me if it's any good.\n\nContext:\n- It's for an internship at a bank.\n\nRequirements:\n- Be harsh.\n- Don't fix the wording. Just tell me what to cut.\n- It has to stay on one page."),
    ]
    static var isAvailable: Bool { AppleEditor.isAvailable }
    static func ask(_ s: String) -> String { "Rough request: " + s }
    private static func session() -> LanguageModelSession {
        var turns: [Transcript.Entry] = [.instructions(.init(segments: [.text(.init(content: instructions))], toolDefinitions: []))]
        for (a, b) in examples {
            turns.append(.prompt(.init(segments: [.text(.init(content: ask(a)))])))
            turns.append(.response(.init(assetIDs: [], segments: [.text(.init(content: b))])))
        }
        return LanguageModelSession(model: SystemLanguageModel(guardrails: .permissiveContentTransformations), transcript: Transcript(entries: turns))
    }
    static func write(_ said: String) async throws -> String { try await AppleEditor.answer(session(), ask(said)) }
}
