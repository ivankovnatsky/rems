@testable import RemsLibrary
import Testing

private struct Item: ReminderIdentity, Equatable {
    let matchID: String
    let matchTitle: String
}

struct SelectorTests {
    private let milk = Item(matchID: "AAAA1111", matchTitle: "Milk")
    private let oatMilk = Item(matchID: "AAAA2222", matchTitle: "Oat milk")
    private let bread = Item(matchID: "BBBB3333", matchTitle: "Bread")
    private var items: [Item] { [milk, oatMilk, bread] }

    @Test func idMatchesOnlyExactly() throws {
        #expect(try ReminderSelector.id("BBBB3333").resolve(in: items) == bread)
        for text in ["BBBB", "bbbb3333", "Bread", "2", ""] {
            #expect(throws: RemsError.reminderNotFound(text)) {
                try ReminderSelector.id(text).resolve(in: items)
            }
        }
    }

    @Test func duplicateIDIsAmbiguous() {
        #expect(throws: RemsError.self) {
            try ReminderSelector.id("BBBB3333").resolve(in: [bread, bread])
        }
    }

    @Test func lookupKeepsIndexPrefixAndTitle() throws {
        #expect(try ReminderSelector.lookup("1").resolve(in: items) == oatMilk)
        #expect(try ReminderSelector.lookup("bbbb").resolve(in: items) == bread)
        #expect(try ReminderSelector.lookup("Milk").resolve(in: items) == milk)
        #expect(try ReminderSelector.lookup("brea").resolve(in: items) == bread)
    }

    @Test func ambiguousPrefixOrTitleListsCandidates() {
        let candidates = ["AAAA1111: Milk", "AAAA2222: Oat milk"]
        for text in ["AAAA", "milk"] {
            let error = RemsError.ambiguousIdentifier(text, matches: candidates)
            #expect(throws: error) { try ReminderSelector.lookup(text).resolve(in: items) }
            #expect(candidates.allSatisfy { error.localizedDescription.contains($0) })
        }
        #expect(throws: RemsError.self) {
            try ReminderSelector.lookup("Milk").resolve(in: [milk, milk])
        }
        let titled = Item(matchID: "CCCC4444", matchTitle: "bbbb")
        #expect(throws: RemsError.self) {
            try ReminderSelector.lookup("bbbb").resolve(in: [bread, titled])
        }
    }

    @Test func excludedExactMatchBeatsLooserCandidate() throws {
        func resolve(_ text: String) throws -> Item {
            try ReminderSelector.lookup(text).resolve(in: items, where: { $0 != milk })
        }
        #expect(try resolve("Milk") == milk)
        #expect(try resolve("AAAA1") == milk)
        #expect(try resolve("oat") == oatMilk)
        #expect(try resolve("0") == milk)
        #expect(throws: RemsError.ambiguousIdentifier("milk", matches: ["AAAA1111: Milk", "AAAA2222: Oat milk"])) {
            try resolve("milk")
        }
    }

    @Test func candidateWinsAmongSameTitles() throws {
        let done = Item(matchID: "CCCC4444", matchTitle: "Milk")
        #expect(try ReminderSelector.lookup("Milk").resolve(in: [done, milk], where: { $0 != done }) == milk)
    }

    @Test func missingLookupFails() {
        #expect(throws: RemsError.reminderNotFound("9")) { try ReminderSelector.lookup("9").resolve(in: items) }
        #expect(throws: RemsError.reminderNotFound("x")) { try ReminderSelector.lookup("x").resolve(in: items) }
        #expect(throws: RemsError.invalidIdentifier("")) { try ReminderSelector.lookup("").resolve(in: items) }
    }
}
