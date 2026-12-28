import Foundation
import Testing
@testable import MurmurCore

/// What the milestone 8 test sentences turned up.
@Suite struct FaceoffTests {
    @Test(arguments: [
        ("My flight lands at 645 at gate B12.", "My flight lands at 6:45 at gate B12."), ("Can we move the call to 345?", "Can we move the call to 3:45?"), ("Pick me up at 515?", "Pick me up at 5:15?"), ("Be here by 730 tonight.", "Be here by 7:30 tonight."), ("It ends at 1015 pm.", "It ends at 10:15 pm."),
        ("Push dinner to seven-thirty.", "Push dinner to 7:30."), ("Meet at four thirty tomorrow.", "Meet at 4:30 tomorrow."), ("Move it to three forty-five.", "Move it to 3:45."),
        ("The website is example.com slash help.", "The website is example.com/help."), ("See example.com slash a slash b.", "See example.com/a/b."),
        ("Email me at sam.rivera at example.com.", "Email me at sam.rivera@example.com."), ("My email is sam at gmail.com.", "My email is sam@gmail.com."),
    ]) func written(_ c: (String, String)) { #expect(Spoken.format(c.0) == c.1) }

    /// "Six thirty", heard as 6.30.
    @Test(arguments: [
        ("I can pick you up at 6.30.", "I can pick you up at 6:30."), ("The movie starts at 7.15", "The movie starts at 7:15"), ("Can you be there by 5.30?", "Can you be there by 5:30?"), ("Dinner is at 7.30 tonight.", "Dinner is at 7:30 tonight."), ("We open at 11.30 and close at 2.45.", "We open at 11:30 and close at 2:45."),
        ("Wake me up at 6.05.", "Wake me up at 6:05."), ("The meeting starts at 9.00.", "The meeting starts at 9:00."), ("I'm free from 6.30 to 7.45.", "I'm free from 6:30 to 7:45."), ("How about 6.30?", "How about 6:30?"), ("It leaves at 6.42 pm.", "It leaves at 6:42 pm."), ("Practice got moved to 3.45.", "Practice got moved to 3:45."), ("Can we push it back to 4.15?", "Can we push it back to 4:15?"), ("Come over at about 6.30.", "Come over at about 6:30."),
        ("My GPA is at 3.45. Meet me at 3.45.", "My GPA is at 3.45. Meet me at 3:45."),
    ]) func dotted(_ c: (String, String)) { #expect(Spoken.format(c.0) == c.1) }

    @Test(arguments: [
        "My GPA is at 3.45.", "The stock closed at 6.30", "Interest rates are at 6.25%.", "Gas is at 4.25 a gallon.", "Update to version 6.30.", "Turn to section 4.15.", "The magnitude was 6.45.", "The average is around 3.15.", "He ran it in 9.50 seconds.", "It's at $6.30.", "He finished at 9.55 seconds.", "It sells for about 4.50 dollars.", "Install it from 6.30.1.", "Pi is about 3.14.", "It costs about 6.50.", "Set it to 1.25x.", "It went from 3.5 to 4.5.", "It went from 3.50 to 4.50.", "It's about 4.50.", "Set it to 1.25.",
    ]) func realDecimals(_ s: String) { #expect(Spoken.format(s) == s) }

    /// "Seven thirty", heard as 730 while making plans.
    @Test(arguments: [
        ("How about 730?", "How about 7:30?"), ("Let's push it to 130.", "Let's push it to 1:30."), ("Can we do 815 instead?", "Can we do 8:15 instead?"), ("Practice got moved to a 345", "Practice got moved to 3:45"), ("Does 1030 work for you?", "Does 10:30 work for you?"), ("Let's make it 645.", "Let's make it 6:45."),
        ("Is 5.30 okay?", "Is 5:30 okay?"), ("Is 530 okay?", "Is 5:30 okay?"), ("Maybe 745 would be better.", "Maybe 7:45 would be better."), ("Dinner at 7, actually, 7.30.", "Dinner at 7, actually, 7:30."), ("Take the 7.30 bus.", "Take the 7:30 bus."), ("Meet at 6? No. Wait. 630.", "Meet at 6? No. Wait. 6:30."), ("See you at 730!", "See you at 7:30!"),
        ("I'm busy from 215 to 330.", "I'm busy from 2:15 to 3:30."), ("Around 915 or 930 is fine.", "Around 9:15 or 9:30 is fine."), ("Let’s do 730, then eat.", "Let’s do 7:30, then eat."),
    ]) func plans(_ c: (String, String)) { #expect(Spoken.format(c.0) == c.1) }

    @Test(arguments: [
        "They want 500 for the couch. How about 430?", "How about $330?", "How about 250?", "I can bench 230 now.", "I can do 230.", "I got my squat to 315, let's do 330.", "He lives at 730 Oak Street.", "He lives at 730.", "Push the budget to 430.", "Meet me in room 215.", "My locker is number 830.", "Take the 730 bus.",
        "The total is 530.", "Is 530 enough?", "About 330 people came.", "Around 330 people came.", "We won by 230.", "How about 330 dollars?", "I weigh around 145.", "It went from 215 to 330.", "Turn to page 145, or maybe 230.", "Set the oven to 330.", "How many? Exactly 230.", "No, 230.", "The rate is at 5.15.", "How about 330 chairs?",
    ]) func notPlans(_ s: String) { #expect(Spoken.format(s) == s) }

    /// Numbers that are not times, and words that are not addresses.
    @Test(arguments: [
        "He paid 250 for those shoes.", "We're in room 214, not 240.", "Bidding starts at 250.", "Raise the budget to 345.", "Meet at 645 Main Street.", "I'll be there at 1200.", "Set the oven to 375.", "It holds at 450 degrees.", "I'm home at 645 Oak.", "It costs $645 pm-only.",
        "Give me ten-fifteen minutes.", "She turned thirty-five.", "I work at gmail.com now.", "Look at example.com.", "He's a singer slash actor.", "Go from two to three thirty times.", "Add one to five fifteen pages later.", "I sold 645 tonight.",
    ]) func leftAlone(_ s: String) { #expect(Spoken.format(s) == s) }

    @Test(arguments: [
        ("Send me the notes from, um, from history.", "Send me the notes from history."), ("We're waiting on, uh, on the photos.", "We're waiting on the photos."), ("Pick me up at uh at noon.", "Pick me up at noon."), ("I was, uh, I was late.", "I was late."),
        ("No, uh, no thanks.", "No, no thanks."), ("Come in, um, inside.", "Come in inside."), ("Log in in the morning.", "Log in in the morning."),
    ]) func saidAgain(_ c: (String, String)) { #expect(Fillers.remove(from: c.0) == c.1) }

    @Test func slang() { #expect(Slang.settle("I'm dead as going to fail.") == "I'm deadass going to fail."); #expect(Slang.settle("It's dead as a doornail.") == "It's dead as a doornail.") }

    @Test func asksAgainAboutTheClause() async {
        let said = "The slides are done, the budget is close, we can send it on Wednesday, no, sorry, Thursday morning."
        let r = await Cleanup.run(said) { $0.hasPrefix("The slides") ? "So the slides are done." : "We can send it on Thursday morning." }
        #expect(r.text == "The slides are done, the budget is close, we can send it on Thursday morning.")
    }
    @Test func asksAgainAsOneBreath() async {
        let r = await Cleanup.run("Can you ask Aiden? No. Ask Liam if he has my jersey.") { $0.contains("Aiden, no, ask") && $0.hasSuffix("?") ? "Can you ask Liam if he has my jersey?" : "Can you ask Aiden? Ask Liam if he has my jersey." }
        #expect(r.text == "Can you ask Liam if he has my jersey?")
    }
    @Test func keepsTheWordsIfBothAreRefused() async {
        let said = "The slides are done, we can send it all on Wednesday, no, sorry, Thursday."
        let r = await Cleanup.run(said) { _ in "Something else entirely." }
        #expect(r.text == said)
    }
}

@Suite struct MarkTests {
    @Test func markedOnesOutliveTheWeek() {
        let file = URL.temporaryDirectory.appending(path: "mark-\(UUID()).json"), old = Date(timeIntervalSinceNow: -9 * 86_400)
        defer { try? FileManager.default.removeItem(at: file) }
        let h = History(file: file, retention: .forever)
        let a = Dictation(date: old, app: "Notes", text: "a", typed: true, milliseconds: 1, seconds: 1), b = Dictation(date: old, app: "Notes", text: "b", typed: true, milliseconds: 1, seconds: 1)
        h.add(a); h.add(b); h.mark(a.id, wrong: " A ")
        #expect(History(file: file, retention: .week).items.map(\.wrong) == ["A"])
        h.retention = .week; h.mark(a.id, wrong: nil)
        #expect(h.items.isEmpty)
    }
    @Test func olderFilesStillOpen() throws {
        let json = #"[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","date":0,"app":"Notes","text":"hi","typed":true,"milliseconds":1,"seconds":1}]"#
        #expect(try JSONDecoder().decode([Dictation].self, from: Data(json.utf8)).first?.wrong == nil)
    }
}
