import Foundation

enum Console {
    static func printError(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }

    static var isTTY: Bool {
        isatty(STDIN_FILENO) != 0
    }

    static func confirm(_ prompt: String, defaultValue: Bool = false) throws -> Bool {
        guard isTTY else { throw RemsError.confirmationUnavailable }
        let suffix = defaultValue ? "[Y/n]" : "[y/N]"
        Swift.print("\(prompt) \(suffix)", terminator: " ")
        guard let input = Swift.readLine()?.trimmingCharacters(in: .whitespacesAndNewlines),
              !input.isEmpty
        else {
            return defaultValue
        }
        switch input.lowercased() {
        case "y", "yes":
            return true
        case "n", "no":
            return false
        default:
            return defaultValue
        }
    }
}
