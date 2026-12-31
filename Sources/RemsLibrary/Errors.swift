import Foundation

public enum RemsError: LocalizedError, Equatable {
    case accessDenied
    case writeOnlyAccess
    case listNotFound(String)
    case ambiguousList(String, matches: [String])
    case reminderNotFound(String)
    case reminderExcluded(String, isCompleted: Bool)
    case ambiguousIdentifier(String, matches: [String])
    case invalidIdentifier(String)
    case invalidDate(String)
    case fetchFailed
    case timedOut
    case noLists
    case cancelled
    case confirmationUnavailable
    case operationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .accessDenied:
            return "Reminders access denied. Run `rems auth request` to request access, then allow in System Settings > Privacy & Security > Reminders."
        case .writeOnlyAccess:
            return "Reminders access is write-only. Switch to Full Access in System Settings > Privacy & Security > Reminders."
        case .listNotFound(let name):
            return "List not found: \"\(name)\"."
        case .ambiguousList(let name, let matches):
            return "List name \"\(name)\" matches multiple lists:\n\(matches.map { "  \($0)" }.joined(separator: "\n"))"
        case .reminderExcluded(let title, let isCompleted):
            return isCompleted
                ? "Reminder \"\(title)\" is completed. Use --include-completed to select it."
                : "Reminder \"\(title)\" is not completed, so --only-completed excludes it."
        case .reminderNotFound(let id):
            return "Reminder not found: \"\(id)\"."
        case .ambiguousIdentifier(let input, let matches):
            return "Identifier \"\(input)\" matches multiple reminders:\n\(matches.map { "  \($0)" }.joined(separator: "\n"))"
        case .invalidIdentifier(let input):
            return "Invalid identifier: \"\(input)\"."
        case .invalidDate(let input):
            return "Invalid date: \"\(input)\"."
        case .fetchFailed:
            return "Failed to read reminders."
        case .timedOut:
            return "Reminders did not answer in time."
        case .noLists:
            return "No writable reminder lists found."
        case .cancelled:
            return "Cancelled."
        case .confirmationUnavailable:
            return "Cannot ask for confirmation without a terminal. Use --force to skip it."
        case .operationFailed(let message):
            return message
        }
    }
}
