import Foundation
import Testing
@testable import MurmurCore

struct StyleTests {
    static let texty = "yo my bad smth came up so i cant make it thurs at 3pm. does fri work for u, i shld be free then. js lmk by tmrw pls and dont worry abt the tickets ill bring them"
    static let formal = "Hi Alex,\n\nI am sorry, but something came up and I will not be able to meet on Thursday at 3 p.m. Would Friday work for you? Could you please let me know by tomorrow?\n\nBest regards,\nSam"

    @Test func casualHabits() {
        let s = Style.learn(.casual, from: [Self.texty])
        #expect(s.lowercase && s.lowercaseNames && s.lowercaseI && !s.finalPeriod && !s.apostrophes)
        #expect(s.short["you"] == "u" && s.short["just"] == "js" && s.short["should"] == "shld" && s.short["because"] == nil)
        #expect(s.apply(to: "Hey Priya, I'm going to be late. Can you just wait by 7:30 p.m.?") == "hey priya, im going to be late. can u js wait by 7:30pm?")
    }
    @Test func emailHabits() {
        let s = Style.learn(.email, from: [Self.formal])
        #expect(s.greeting == "Hi" && s.greetingLines && s.signOff == "Best regards,\nSam" && s.fullForms && s.polite)
        #expect(s.apply(to: "Hey Dr. Chen, can you call me? I'm gonna be late because it's raining. Thanks.") == "Hi Dr. Chen,\n\nCould you call me? I am going to be late because it is raining. Thanks.\n\nBest regards,\nSam")
        // No spoken greeting: a reply or half an email, so nothing is added.
        #expect(s.apply(to: "Yeah, that works.") == "Yes, that works.")
    }
    @Test(arguments: [
        ("Alex - can't do Thursday, something came up. Can you do Friday?", StyleKind.work, "Hey Priya, can you call?", "Priya - can you call?"),
        ("Alex,\n\nI can't make Thursday. Can you do Friday?\n\nThanks,\nJ", .email, "Hey Priya, can you call?", "Priya,\n\nCan you call?\n\nThanks,\nJ"),
        ("Hey Alex! Sorry, something came up. Any chance Friday works?", .work, "Hi Priya, can you call?", "Hey Priya! Can you call?"),
        ("Hey Alex, sorry, something came up. Can you do Friday?", .work, "Hey Priya. Can you call?", "Hey Priya, can you call?"),
    ] as [(String, StyleKind, String, String)]) func greetings(_ sample: String, _ k: StyleKind, _ said: String, _ want: String) { #expect(Style.learn(k, from: [sample]).apply(to: said) == want) }

    @Test(arguments: [
        ("Hey, are you still coming? I made food.", "Hi,\n\nAre you still coming? I made food.\n\nBest regards,\nSam"), ("Yo, that game was insane.", "Hi,\n\nThat game was insane.\n\nBest regards,\nSam"),
        ("Hey Mary Ann, call me.", "Hi Mary Ann,\n\nCall me.\n\nBest regards,\nSam"), ("Hi there, I called.", "Hi there,\n\nI called.\n\nBest regards,\nSam"), ("Hey everyone, lunch is here.", "Hi everyone,\n\nLunch is here.\n\nBest regards,\nSam"),
        ("Hey can you call me?", "Hey could you call me?"), ("Hey, Tom is here.", "Hi,\n\nTom is here.\n\nBest regards,\nSam"), ("Hey Tom is here.", "Hey Tom is here."), ("Hey Tom can you call me?", "Hi Tom,\n\nCould you call me?\n\nBest regards,\nSam"), ("Hey, I was thinking.", "Hi,\n\nI was thinking.\n\nBest regards,\nSam"), ("Hey, Friday works.", "Hi,\n\nFriday works.\n\nBest regards,\nSam"), ("Hello is a nice word.", "Hello is a nice word."), ("High five to the team.", "High five to the team."),
        ("Hey Tom and Ana, call me.", "Hi Tom and Ana,\n\nCall me.\n\nBest regards,\nSam"), ("Thanks. Best, Sam.", "Thanks. Best, Sam."),
    ]) func onlyRealGreetingsChange(_ said: String, _ want: String) { #expect(Style.learn(.email, from: [Self.formal]).apply(to: said) == want) }

    @Test(arguments: [
        ("I'm going to the store.", "I'm going to the store."), ("I'm going to leave.", "I'm gonna leave."), ("What kind of dog is it?", "What kind of dog is it?"), ("It's kind of cold.", "It's kinda cold."),
        ("I'd have to ask.", "I'd have to ask."), ("I have to go.", "I gotta go."), ("I want to thank you for coming.", "I want to thank you for coming."), ("Thank you for coming.", "Ty for coming."),
    ]) func shortFormsOnlyWhereTheyFit(_ said: String, _ want: String) {
        var s = Style(); s.short = ["going to": "gonna", "kind of": "kinda", "have to": "gotta", "thank you": "ty"]
        #expect(s.apply(to: said) == want)
    }
    @Test(arguments: [("Don't you want it?", "Don't you want it?"), ("I don't want it.", "I do not want it."), ("It's been great.", "It's been great."), ("It's due today.", "It is due today."), ("I think you're right.", "I think you are right."), ("Let's go.", "Let's go."), ("I'm sure that's what they're.", "I am sure that is what they're.")])
    func fullForms(_ said: String, _ want: String) { var s = Style(); s.fullForms = true; #expect(s.apply(to: said) == want) }

    @Test func greetingFitsTheMoment() {
        var s = Style(); s.greeting = "Dear"
        #expect(s.apply(to: "Hey, call me.") == "Hello, call me." && s.apply(to: "Hey Ana, call me.") == "Dear Ana, call me.")
        s.greeting = "Good afternoon"
        #expect(s.apply(to: "Hey Ana, call me.", hour: 9) == "Good morning Ana, call me." && s.apply(to: "Hey Ana, call me.", hour: 15) == "Good afternoon Ana, call me." && s.apply(to: "Good evening Ana, call me.", hour: 9) == "Good evening Ana, call me.")
    }
    @Test func dictionaryAndSpecialCapitalsStay() {
        var s = Style(); s.lowercase = true; s.lowercaseNames = true; s.lowercaseI = true
        #expect(s.apply(to: "Okonkwo has an iPhone. NASA called. I'm out.", keep: ["Okonkwo", "holon"]) == "Okonkwo has an iPhone. NASA called. i'm out.")
        #expect(Style().apply(to: "Holon, wait.", keep: ["holon"]) == "Holon, wait.")
    }
    @Test func listsAndTimesSurvive() {
        var s = Style(); s.between = .nothing; s.finalPeriod = false; s.commas = false
        #expect(s.apply(to: "Two things:\n1. Eggs\n2. Milk") == "Two things:\n1. Eggs\n2. Milk")
        #expect(s.apply(to: "Come at 5 p.m. because it's due. We need eggs, milk and bread.") == "Come at 5 p.m. because it's due We need eggs, milk and bread")
    }
    @Test func joinedSentencesKeepTheirCapitalsRight() {
        var s = Style(); s.between = .comma; s.finalPeriod = false
        #expect(s.apply(to: "I can't come. Something came up. I'm sorry. Maria knows.") == "I can't come, something came up, I'm sorry, Maria knows")
        s = Style(); s.between = .nothing; s.finalPeriod = false; s.lowercase = true
        #expect(s.apply(to: "I left it. Did you find it? Tell Maria.") == "I left it did you find it? tell Maria")
    }
    @Test func workKeepsGonna() {
        let s = Style.learn(.work, from: ["Hey Alex, sorry, something came up. Does Friday work? Just let me know by tomorrow, because I need to plan."])
        #expect(s.apply(to: "I'm gonna be late.") == "I'm gonna be late.")
    }
    @Test func bookSavesAndForgetsOldScore() throws {
        let f = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".json"); defer { try? FileManager.default.removeItem(at: f) }
        let b = StyleBook(file: f); b[.casual] = Training(samples: [Self.texty], added: ["bc"], removed: ["js"]); b.test = .init(date: Date(), right: 8, total: 10)
        let c = StyleBook(file: f); #expect(c[.casual] == b[.casual] && c.test?.passed == true)
        let s = c[.casual]!.style(.casual); #expect(s.short["because"] == "bc" && s.short["just"] == nil && s.short["you"] == "u")
        c[.casual]?.removed = []; #expect(c.test == nil)
    }
    @Test func blindTestIsFair() {
        let mine: [StyleKind: Style] = [.casual: .learn(.casual, from: [Self.texty]), .work: .learn(.work, from: ["Hey Alex, sorry, something came up. Can you do Friday? I'll bring the tickets."]), .email: .learn(.email, from: [Self.formal])]
        var g = SystemRandomNumberGenerator(), places = [0, 0, 0]
        for _ in 0..<20 {
            var t = BlindTest(mine, using: &g); #expect(t.rounds.count == 10)
            for r in t.rounds {
                #expect(Set(r.options).count == 3 && r.options[r.mine] == mine[r.kind]!.apply(to: r.said)); places[r.mine] += 1
                if r.kind == .email { #expect(r.options.allSatisfy { $0.hasSuffix("\nSam") }) }
            }
            while let r = t.current { t.pick(r.mine) }
            #expect(t.right == 10)
        }
        #expect(places.allSatisfy { $0 > 40 })
    }
}
