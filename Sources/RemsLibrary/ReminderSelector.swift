import ArgumentParser
import EventKit

protocol ReminderIdentity {
    var matchID: String { get }
    var matchTitle: String { get }
}

extension EKReminder: ReminderIdentity {
    var matchID: String { self.calendarItemExternalIdentifier ?? "" }
    var matchTitle: String { self.title ?? "" }
}

enum ReminderSelector: Equatable {
    /// A full external ID, never matched as a prefix or title.
    case id(String)
    /// An index, external ID, ID prefix or title.
    case lookup(String)

    var isID: Bool {
        if case .id = self { return true }
        return false
    }

    var text: String {
        switch self {
        case .id(let text), .lookup(let text): return text
        }
    }

    /// Whether the text is the full ID of this reminder or a prefix of it. A number is always an index.
    func matchesID<R: ReminderIdentity>(of reminder: R) -> Bool {
        switch self {
        case .id(let id):
            return reminder.matchID == id
        case .lookup(let text):
            guard Int(text) == nil else { return false }
            return reminder.matchID == text
                || text.count >= 4 && reminder.matchID.lowercased().hasPrefix(text.lowercased())
        }
    }

    /// Indexes count every reminder. An index, ID or title that names a non-candidate returns it
    /// instead of a looser match, so the caller must check the state of the result.
    func resolve<R: ReminderIdentity>(
        in reminders: [R], where isCandidate: (R) -> Bool = { _ in true }) throws -> R
    {
        func preferCandidates(_ matches: [R]) -> [R] {
            let candidates = matches.filter(isCandidate)
            return candidates.isEmpty ? matches : candidates
        }

        switch self {
        case .id(let id):
            return try single(reminders.filter { $0.matchID == id })
        case .lookup(let text):
            guard !text.isEmpty else { throw RemsError.invalidIdentifier(text) }
            if let index = Int(text) {
                return try single(reminders[safe: index].map { [$0] } ?? [])
            }

            let exactID = reminders.filter { $0.matchID == text }
            if !exactID.isEmpty { return try single(exactID) }

            let exact = preferCandidates(reminders.filter { $0.matchTitle == text && !matchesID(of: $0) })
                + reminders.filter { matchesID(of: $0) }
            if !exact.isEmpty { return try single(exact) }

            let partial = reminders.filter { $0.matchTitle.localizedCaseInsensitiveContains(text) }
            let sameTitle = partial.filter { $0.matchTitle.lowercased() == text.lowercased() }
            if !sameTitle.isEmpty && !sameTitle.contains(where: isCandidate) {
                return try single(sameTitle + partial.filter(isCandidate))
            }
            return try single(preferCandidates(partial))
        }
    }

    private func single<R: ReminderIdentity>(_ matches: [R]) throws -> R {
        guard let match = matches.first else { throw RemsError.reminderNotFound(text) }
        guard matches.count == 1 else {
            throw RemsError.ambiguousIdentifier(
                text, matches: matches.map { "\($0.matchID): \($0.matchTitle)" })
        }
        return match
    }
}

/// The reminders a command acts on. A nil list means every list.
struct ReminderTarget: Equatable {
    let listName: String?
    let selectors: [ReminderSelector]

    init(ids: [String], listName: String?, indexes: [String]) throws {
        if ids.isEmpty {
            guard let listName = listName, !indexes.isEmpty else {
                throw ValidationError("Specify a list name and a reminder, or --id")
            }
            self.listName = listName
            self.selectors = indexes.map { .lookup($0) }
        } else {
            guard listName == nil && indexes.isEmpty else {
                throw ValidationError("Cannot combine --id with a list name or index")
            }
            guard !ids.contains("") else {
                throw ValidationError("--id cannot be empty")
            }
            self.listName = nil
            self.selectors = ids.map { .id($0) }
        }
    }

    static func one(ids: [String], listName: String?, index: String?) throws -> ReminderTarget {
        guard ids.count <= 1 else {
            throw ValidationError("--id can only be given once here")
        }
        return try ReminderTarget(ids: ids, listName: listName, indexes: index.map { [$0] } ?? [])
    }
}
