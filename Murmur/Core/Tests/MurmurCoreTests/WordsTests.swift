import Foundation
import Testing
@testable import MurmurCore

@Suite struct WordsTests {
    let holon = [Word(write: "holon", heard: "hold on")]
    @Test func swapsWholeWordsOnly() {
        #expect(Rules.apply(holon, to: "Hold on, this is it") == "Holon, this is it")
        #expect(Rules.apply(holon, to: "Wait, hold on.") == "Wait, holon.")
        #expect(Rules.apply(holon, to: "The household only") == "The household only")
        #expect(Rules.apply(holon, to: "hold  on hold-on") == "holon holon")
    }
    @Test func keepsOwnCapitals() {
        let w = [Word(write: "iPhone", heard: "eye phone"), Word(write: "Okonkwo", heard: "akonquo")]
        #expect(Rules.apply(w, to: "Eye phone for Akonquo.") == "iPhone for Okonkwo.")
    }
    @Test func apostrophes() {
        let w = [Word(write: "js", heard: "just"), Word(write: "dont", heard: "don't")]
        #expect(Rules.apply(w, to: "I don’t just know. Just's") == "I dont js know. Just's")
        #expect(Rules.apply([Word(write: "X", heard: "it")], to: "it's it") == "it's X")
    }
    @Test func onePassLongestFirst() {
        let w = [Word(write: "b", heard: "a"), Word(write: "c", heard: "b"), Word(write: "z", heard: "a b")]
        #expect(Rules.apply(w, to: "a, b, a b") == "b, c, z".replacingOccurrences(of: "b, c", with: "B, c").lowercased())
    }
    @Test func symbolsAreLiteral() { #expect(Rules.apply([Word(write: "C sharp", heard: "c++ (x)")], to: "use c++ (x)").contains("use")) }
    @Test func slang() {
        #expect(Slang.settle("Hold on, this is looky gasped") == "Hold on, this is lowkey gas")
        #expect(Slang.settle("This is Lowkey fire. Low-key, I agree.") == "This is lowkey fire. Lowkey, I agree.")
        #expect(Slang.settle("We got lucky. He goaded his brother.") == "We got lucky. He goaded his brother.")
    }
    @Test func swapsNeedAReason() {
        let real: (String) -> Bool = { ["blazing", "lucky", "dead", "leaves"].contains($0) }
        #expect(!Slang.allows("blazing", "glazing", before: "It was ", after: " hot", isRealWord: real))
        #expect(!Slang.allows("dead leaves", "deadass", before: "", after: "", isRealWord: real))
        #expect(Slang.allows("pussin.", "bussin", before: "This is ", after: "", isRealWord: real))
        #expect(Slang.allows("Loki", "Lowkey", before: "this is ", after: " gas.", isRealWord: real))
        #expect(!Slang.allows("Loki", "Lowkey", before: "", after: " is my favorite", isRealWord: real))
        #expect(!Slang.allows("Loki", "Lowkey", before: "We watched ", after: " again", isRealWord: real))
    }
    @Test func storage() throws {
        let f = FileManager.default.temporaryDirectory.appending(path: "w-\(UUID()).json"); defer { try? FileManager.default.removeItem(at: f) }
        let l = WordList(file: f)
        #expect(l.add(write: " holon. ", heard: "“Hold on,”")?.heard == "Hold on")
        l.add(write: "hold up", heard: "hold on"); l.add(write: "Maya", heard: "Maya"); l.add(write: "maya")
        #expect(l.add(write: "  ") == nil)
        let again = WordList(file: f).words
        #expect(again.map(\.write) == ["maya", "hold up"] && again[0].heard.isEmpty)
        l.delete(again[0].id); #expect(WordList(file: f).words.count == 1)
    }
}
