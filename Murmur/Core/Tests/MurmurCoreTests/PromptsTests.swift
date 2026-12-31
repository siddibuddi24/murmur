import Testing
@testable import MurmurCore

/// The model's part is played by fixed answers, so these check only the code around it.
@Suite struct PromptsTests {
    func run(_ said: String, _ answers: String...) async throws -> String {
        let left = Answers(answers); return try await Prompts.run(said) { _ in await left.next() }
    }
    actor Answers { var a: [String]; init(_ a: [String]) { self.a = a }; func next() -> String { a.count > 1 ? a.removeFirst() : a[0] } }

    @Test func putsBackWhatWasLost() async throws {
        let t = try await run("write a python script that renames my photos by date, if two have the same date add a number at the end, and don't delete anything", "Write a Python script that renames my photos by date.")
        #expect(t.contains("same date add a number at the end")); #expect(t.contains("Don't delete anything.") || t.contains("don't delete anything"))
    }
    @Test func dropsWhatWasMadeUp() async throws {
        let t = try await run("make a workout split for me, 4 days a week, I only have dumbbells", "Make a workout split for me, 4 days a week.\n\nContext:\n- I only have dumbbells.\n- I am on Node version 20.\n\nRequirements:\n- Include warmup stretching videos.")
        #expect(t == "Make a workout split for me, 4 days a week.\n\nContext:\n- I only have dumbbells.")
    }
    @Test func refusesAnAnswer() async {
        let poem = "The waves roll in beneath the silver moon, and gulls cry out above the drifting foam, while sailors hum a half forgotten tune and dream of lanterns burning bright at home, as tides return the stories they have known to every shore where weary travelers roam tonight."
        await #expect(throws: Prompts.Problem.answered) { try await run("write a poem about the ocean", poem) }
    }
    @Test func keepsANo() async throws {
        let t = try await run("look at this essay and tell me what's weak, don't rewrite the essay", "Look at this essay and tell me what's weak.\n\nRequirements:\n- Rewrite the essay.")
        #expect(t.contains("Don't rewrite the essay.")); #expect(!t.contains("- Rewrite"))
    }
    @Test func speaksAsTheUser() async throws {
        let t = try await run("make me a study plan, I have six weeks", "Make me a study plan.\n\nContext:\n- You have six weeks.")
        #expect(t == "Make me a study plan.\n\nContext:\n- I have six weeks.")
        let q = try await run("can you quiz me on the French Revolution, my test is tomorrow", "Quiz me on the French Revolution.\n\nContext:\n- My test is tomorrow.")
        #expect(q.hasPrefix("Quiz me on the French Revolution."))
    }
    @Test func sortsFactsAndWishes() async throws {
        let t = try await run("write a toast for my sister's wedding, I'm the younger brother, her husband's name is Marcus, nothing about exes", "Write a toast for my sister's wedding.\n\nContext:\n- Nothing about exes.\n\nRequirements:\n- I'm the younger brother.\n- Her husband's name is Marcus.")
        #expect(t == "Write a toast for my sister's wedding.\n\nContext:\n- I'm the younger brother.\n- Her husband's name is Marcus.\n\nRequirements:\n- Nothing about exes.")
    }
    @Test func keepsNumbersInFacts() async throws {
        let t = try await run("make a slide about the quarter, revenue was 4.2 million up 12 percent", "Make a slide about the quarter.\n\nRequirements:\n- Explain the revenue increase of 4.2 million.")
        #expect(t.contains("Revenue was 4.2 million up 12 percent.")); #expect(!t.contains("increase of"))
    }
    @Test func keepsDoubt() async throws {
        let t = try await run("make this function faster, I think it's the nested loop", "Make this function faster.\n\nContext:\n- It's the nested loop.")
        #expect(t.contains("I think it's the nested loop."))
    }
    @Test func codeAndFileNamesSurvive() async throws {
        let t = try await run("fix this, it's in export_csv.py\n```js\nlet a = 1;  // um\n```", "Fix this.")
        #expect(t.contains("export_csv.py")); #expect(t.hasSuffix("```js\nlet a = 1;  // um\n```"))
        #expect(try await run("the login button does nothing when I click it but works on desktop, find out why", "Find out why the login button does nothing when I click it.").contains("Ton does") == false)
    }
    @Test func asksAgainForAName() async throws {
        let t = try await run("in my React app the login button does nothing on mobile, find out why", "Find out why the login button does nothing on mobile.", "Find out why the login button does nothing on mobile in my React app.")
        #expect(t.contains("React"))
    }
    @Test func hintIsNeverCopied() async throws {
        let t = try await run("in my React app the login button does nothing on mobile, find out why", "Find out why the login button does nothing on mobile.\n\nRequirements:\n- Mention React.")
        #expect(!t.contains("Mention"))
    }
    @Test func adviceStaysAQuestion() async throws {
        let t = try await run("how do I tell my roommate his cooking smells bad, I actually like him a lot", "Tell my roommate that his cooking smells bad.\n\nContext:\n- I actually like him a lot.")
        #expect(t.hasPrefix("How do I tell my roommate that his cooking smells bad?"))
    }
    @Test func titlesDontEndASentence() async throws {
        let t = try await run("write a message to my professor, her name's Dr. Alvarez, keep it short", "Write a message to my professor, Dr. Alvarez.\n\nRequirements:\n- Keep it short.")
        #expect(!t.contains("Dr.\n"))
    }
    @Test func smallWordsStillCount() async throws {
        let t = try await run("write a breakup text, don't say it's not you it's me, make it a pun", "Write a breakup text.")
        #expect(t.contains("Don't say it's not you it's me.")); #expect(t.contains("Make it a pun."))
        #expect(try await run("make a chore chart, Dev is gone on weekends so don't give him anything then", "Make a chore chart.\n\nContext:\n- Dev is gone on weekends.").contains("so don't give him anything then"))
        #expect(try await run("write a toast for Jordan, we met in 6th grade", "Write a toast for Jordan.\n\nContext:\n- You met in 6th grade.").contains("We met in 6th grade."))
    }
    @Test func similarNamesAreDifferent() async throws {
        let t = try await run("my app is slow, it's in SwiftUI, look at ChartsView.swift", "Look at ChartsView.swift.\n\nContext:\n- My app is slow.")
        #expect(t.contains("It's in SwiftUI."))
    }
    @Test func nothingToDo() async {
        await #expect(throws: Prompts.Problem.same) { try await run("fix the bug", "Fix the bug.") }
        await #expect(throws: Prompts.Problem.empty) { try await run("  ", "Write it.") }
    }
}
