import ArgumentParser
@testable import RemsLibrary
import Testing

/// These only parse. Running a parsed command would reach the real store.
struct CommandLineTests {
    @Test func printsVersion() throws {
        let error = try #require(throws: (any Error).self) { try CLI.parseAsRoot(["--version"]) }
        #expect(CLI.exitCode(for: error) == .success)
        #expect(CLI.fullMessage(for: error) == "0.1.0")
    }

    @Test(arguments: [["--help"], ["help"], ["help", "show"], ["show", "--help"]])
    func helpNeedsNoAccess(_ arguments: [String]) throws {
        #expect(CLI.commandSkipsAccess(try CLI.parseAsRoot(arguments)))
        #expect(!CLI.commandSkipsAccess(try CLI.parseAsRoot(["show"])))
    }

    @Test func linesFitTheTerminal() {
        func fit(_ text: String, _ width: Int?) -> String {
            fitLine(prefix: "Home: ", text: text, suffix: " (in 1 day)", width: width)
        }
        #expect(fit("Milk", 40) == "Home: Milk (in 1 day)")
        #expect(fit("Buy a lot of milk (note)", 30) == "Home: Buy a lot of… (in 1 day)")
        #expect(fit("Milk (a\nb)", 40) == "Home: Milk (a b) (in 1 day)")
        #expect(fit("Milk (a\nb)", nil) == "Home: Milk (a\nb) (in 1 day)")
    }

    @Test(arguments: [[], ["--format", "json"]])
    func showIsTheDefault(_ arguments: [String]) throws {
        let show = try #require(try CLI.parseAsRoot(arguments) as? Show)
        #expect(show.sort == .dueDate)
    }

    @Test(arguments: [
        ["edit", "--id", "A", "New", "title"],
        ["edit", "--id", "A", "--notes", "Text"],
        ["edit", "Home", "0", "--clear-repeat"],
        ["edit", "Home", "0", "New", "title"],
        ["delete", "--id", "A", "--force"],
        ["delete", "Home", "0"],
        ["complete", "--id", "A", "--id", "B"],
        ["complete", "Home", "0", "1"],
        ["complete", "--id", "A", "--occurrence", "2030-01-02"],
        ["delete", "--id", "A", "--series"],
        ["uncomplete", "--id", "A"],
        ["edit", "Home", "0", "--notes", ""],
        ["move", "Home", "0", "Other", "--create"],
        ["lists", "new", "Home"],
        ["lists", "rename", "Home", "Flat"],
        ["add", "Home", "Buy", "milk"],
        ["add", "--default-list", "Milk", "--due-date", "2030-01-06", "--repeat", "every 2 weeks on sunday"],
    ])
    func accepts(_ arguments: [String]) throws {
        _ = try CLI.parseAsRoot(arguments)
    }

    @Test(arguments: [
        ["edit", "--id", "A"],
        ["edit", "Home", "0"],
        ["edit", "Home", "0", "--repeat", "daily", "--clear-repeat"],
        ["edit", "Home", "0", "--repeat", "every month on sunday"],
        ["edit", "Home", "0", "--repeat", "daily", "--clear-due-date"],
        ["edit", "Home", "0", "--due-date", "2030-02-30"],
        ["add", "Home", "Milk", "--repeat", "daily"],
        ["delete"],
        ["delete", "Home"],
        ["delete", "--id", ""],
        ["delete", "--id", "A", "--id", "B"],
        ["delete", "--id", "A", "Home", "0"],
        ["complete", "Home"],
        ["complete", "--id", "A", "--occurrence", "2030-1-2"],
        ["complete", "--id", "A", "--occurrence", "tomorrow"],
        ["complete", "--id", "A", "--occurrence", "2030-02-30"],
        ["complete", "--id", "A", "Home"],
        ["add", "Home"],
        ["add", "--default-list"],
        ["add", "--default-list", "--create", "Milk"],
        ["add", "Home", ""],
        ["add", "Home", " ", "\n"],
        ["add", "--default-list", " "],
        ["add", "--create", "", "Milk"],
        ["move", "Home", "0", " ", "--create"],
        ["lists", "new", " "],
        ["lists", "rename", "Home", ""],
        ["edit", "Home", "0", ""],
        ["edit", "Home", "0", " ", "--notes", "Text"],
        ["edit", "--id", "A", "", "--notes", "Text"],
    ])
    func rejects(_ arguments: [String]) {
        let error = #expect(throws: (any Error).self) { try CLI.parseAsRoot(arguments) }
        if let error {
            #expect(CLI.exitCode(for: error) == .validationFailure)
        }
    }

    @Test(arguments: [
        RemsError.accessDenied, .writeOnlyAccess, .fetchFailed, .timedOut, .noLists, .cancelled, .confirmationUnavailable,
        .reminderNotFound("A"), .ambiguousIdentifier("A", matches: []), .operationFailed("x"),
    ])
    func operationErrorsExitNonZero(_ error: RemsError) {
        #expect(CLI.exitCode(for: error) == .failure)
    }
}
