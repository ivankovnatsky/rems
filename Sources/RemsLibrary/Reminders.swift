import ArgumentParser
import EventKit
import Foundation

private let Store = EKEventStore()
private let dateFormatter = RelativeDateTimeFormatter()
func formattedDueDate(from reminder: EKReminder) -> String? {
    return reminder.dueDateComponents?.date.map {
        dateFormatter.localizedString(for: $0, relativeTo: Date())
    }
}

extension EKReminder {
    var mappedPriority: EKReminderPriority {
        UInt(exactly: self.priority).flatMap(EKReminderPriority.init) ?? EKReminderPriority.none
    }

    var isRepeating: Bool { self.recurrenceRules?.isEmpty == false }
}

private func format(_ reminder: EKReminder, at index: Int?, listName: String? = nil) -> String {
    let dateString = formattedDueDate(from: reminder).map { " (\($0))" } ?? ""
    let priorityString = Priority(reminder.mappedPriority).map { " (priority: \($0))" } ?? ""
    let listString = listName.map { "\($0): " } ?? ""
    let notesString = reminder.notes.map { " (\($0))" } ?? ""
    let indexString = index.map { "\($0): " } ?? ""
    return fitLine(
        prefix: listString + indexString, text: (reminder.title ?? "<unknown>") + notesString,
        suffix: dateString + priorityString, width: terminalWidth())
}

private func formatTSV(_ reminder: EKReminder, at index: Int?, listName: String? = nil) -> String {
    let id = reminder.calendarItemExternalIdentifier ?? ""
    let list = listName ?? reminder.calendar?.title ?? ""
    let completed = reminder.isCompleted ? "1" : "0"
    let priority = Priority(reminder.mappedPriority)?.rawValue ?? "none"
    let dueDate = formattedDueDate(from: reminder) ?? ""
    let title = reminder.title ?? "<unknown>"
    return "\(id)\t\(list)\t\(completed)\t\(priority)\t\(dueDate)\t\(title)"
}

public enum OutputFormat: String, ExpressibleByArgument {
    case json, plain, table, tsv, quiet
}

public enum DisplayOptions: String, Decodable {
    case all
    case incomplete
    case complete
}

public enum Priority: String, ExpressibleByArgument {
    case none
    case low
    case medium
    case high

    var value: EKReminderPriority {
        switch self {
            case .none: return .none
            case .low: return .low
            case .medium: return .medium
            case .high: return .high
        }
    }

    init?(_ priority: EKReminderPriority) {
        switch priority {
            case .none: return nil
            case .low: self = .low
            case .medium: self = .medium
            case .high: self = .high
        @unknown default:
            return nil
        }
    }
}

public final class Reminders {
    private let store: ReminderStore
    private let confirm: (String) throws -> Bool
    private let warn: (String) -> Void
    private let output: (String) -> Void

    init(
        store: ReminderStore = Store,
        confirm: @escaping (String) throws -> Bool = { try Console.confirm($0) },
        warn: @escaping (String) -> Void = Console.printError,
        output: @escaping (String) -> Void = { print($0) }
    ) {
        self.store = store
        self.confirm = confirm
        self.warn = warn
        self.output = output
    }

    public static func ensureAccess() throws {
        let (granted, error) = self.requestAccess()
        if granted { return }
        if let error = error {
            Console.printError("Error: \(error.localizedDescription)")
        }
        if #available(macOS 14.0, *), EKEventStore.authorizationStatus(for: .reminder) == .writeOnly {
            throw RemsError.writeOnlyAccess
        }
        throw RemsError.accessDenied
    }

    public static func requestAccess() -> (Bool, Error?) {
        let semaphore = DispatchSemaphore(value: 0)
        var grantedAccess = false
        var returnError: Error? = nil
        if #available(macOS 14.0, *) {
            Store.requestFullAccessToReminders { granted, error in
                grantedAccess = granted
                returnError = error
                semaphore.signal()
            }
        } else {
            Store.requestAccess(to: .reminder) { granted, error in
                grantedAccess = granted
                returnError = error
                semaphore.signal()
            }
        }

        semaphore.wait()
        return (grantedAccess, returnError)
    }

    func getListNames() throws -> [String] {
        return try self.getCalendars().map { $0.title }
    }

    func showLists(outputFormat: OutputFormat) throws {
        let names = try self.getListNames()
        switch outputFormat {
        case .json:
            print(try encodeToJson(data: names))
        case .quiet:
            print(names.count)
        case .plain, .table, .tsv:
            for name in names {
                print(name)
            }
        }
    }

    func showAllReminders(dueOn dueDate: DateComponents?, includeOverdue: Bool,
        displayOptions: DisplayOptions, outputFormat: OutputFormat,
        filter: ReminderFilter? = nil,
        sort: Sort = .none, sortOrder: CustomSortOrder = .ascending
    ) throws {
        let calendar = Calendar.current
        let now = Date()

        let reminders = try self.fetch(on: self.getCalendars(), displayOptions: displayOptions)
        var filtered = reminders
        if let filter = filter {
            filtered = filter.apply(to: filtered)
        }

        var matchingReminders = [(EKReminder, Int?, String?)]()
        for reminder in filtered {
            let listName = reminder.calendar?.title
            guard let dueDate = dueDate?.date else {
                matchingReminders.append((reminder, nil, listName))
                continue
            }

            guard let reminderDueDate = reminder.dueDateComponents?.date else {
                continue
            }

            let sameDay = calendar.compare(
                reminderDueDate, to: dueDate, toGranularity: .day) == .orderedSame
            let earlierDay = calendar.compare(
                reminderDueDate, to: dueDate, toGranularity: .day) == .orderedAscending

            if sameDay || (includeOverdue && earlierDay) {
                matchingReminders.append((reminder, nil, listName))
            }
        }

        if sort != .none {
            matchingReminders = self.sortedReminderTuples(
                matchingReminders,
                reminder: { $0.0 },
                sort: sort,
                order: sortOrder,
                now: now
            ).map { ($0.0, nil, $0.2) }
        }

        switch outputFormat {
        case .json:
            let items = matchingReminders.map { $0.0 }
            ReminderURLLookup.prefetch(
                externalIDs: items.map { $0.matchID })
            print(try encodeToJson(data: items))
            ReminderURLLookup.clearCache()
        case .tsv:
            for (reminder, i, listName) in matchingReminders {
                print(formatTSV(reminder, at: i, listName: listName))
            }
        case .table:
            let tableEntries: [(reminder: EKReminder, index: Int?, listName: String?)] =
                matchingReminders.map { ($0.0, $0.1, $0.2) }
            print(makeTable(reminders: tableEntries, includeList: true, now: now))
        case .quiet:
            print(matchingReminders.count)
        case .plain:
            for (reminder, i, listName) in matchingReminders {
                print(format(reminder, at: i, listName: listName))
            }
        }
    }

    /// Indexes count every reminder on the list, so they don't depend on the display options.
    func indexedReminders(onListNamed name: String, displayOptions: DisplayOptions) throws -> [(EKReminder, Int)] {
        try self.fetch(on: [self.calendar(withName: name)], displayOptions: .all).enumerated()
            .filter { self.shouldDisplay(reminder: $0.element, displayOptions: displayOptions) }
            .map { ($0.element, $0.offset) }
    }

    func showListItems(withName name: String, dueOn dueDate: DateComponents?, includeOverdue: Bool,
        displayOptions: DisplayOptions, outputFormat: OutputFormat,
        sort: Sort, sortOrder: CustomSortOrder) throws
    {
        let calendar = Calendar.current
        let now = Date()

        let reminders = try self.indexedReminders(onListNamed: name, displayOptions: displayOptions)
        var matchingReminders = [(EKReminder, Int?)]()
        for (reminder, i) in reminders {
            guard let dueDate = dueDate?.date else {
                matchingReminders.append((reminder, i))
                continue
            }

            guard let reminderDueDate = reminder.dueDateComponents?.date else {
                continue
            }

            let sameDay = calendar.compare(
                reminderDueDate, to: dueDate, toGranularity: .day) == .orderedSame
            let earlierDay = calendar.compare(
                reminderDueDate, to: dueDate, toGranularity: .day) == .orderedAscending

            if sameDay || (includeOverdue && earlierDay) {
                matchingReminders.append((reminder, i))
            }
        }

        if sort != .none {
            matchingReminders = self.sortedReminderTuples(
                matchingReminders,
                reminder: { $0.0 },
                sort: sort,
                order: sortOrder,
                now: now
            ).map { ($0.0, nil) }
        }

        switch outputFormat {
        case .json:
            let items = matchingReminders.map { $0.0 }
            ReminderURLLookup.prefetch(
                externalIDs: items.map { $0.matchID })
            print(try encodeToJson(data: items))
            ReminderURLLookup.clearCache()
        case .tsv:
            for (reminder, i) in matchingReminders {
                print(formatTSV(reminder, at: i))
            }
        case .table:
            let tableEntries: [(reminder: EKReminder, index: Int?, listName: String?)] =
                matchingReminders.map { ($0.0, $0.1, nil) }
            print(makeTable(reminders: tableEntries, includeList: false, now: now))
        case .quiet:
            print(matchingReminders.count)
        case .plain:
            for (reminder, i) in matchingReminders {
                print(format(reminder, at: i))
            }
        }
    }

    func deleteList(withName name: String, force: Bool = false, deleteItems: Bool = false) throws {
        let calendar = try self.calendar(withName: name)

        if let defaultCal = store.defaultList,
           calendar.calendarIdentifier == defaultCal.calendarIdentifier {
            throw RemsError.operationFailed("Cannot delete the default Reminders list '\(calendar.title)'")
        }

        let reminders = try self.fetch(on: [calendar], displayOptions: .all)
        if !reminders.isEmpty && !deleteItems {
            let completed = reminders.filter { $0.isCompleted }.count
            let incomplete = reminders.count - completed
            throw RemsError.operationFailed(
                "List '\(name)' is not empty: \(incomplete) incomplete, \(completed) completed\n"
                    + "Use --delete-items to delete the list and all its reminders")
        }

        if !force {
            try self.requireConfirmation("Delete list '\(name)'?")
        }

        try self.perform("delete list") { try store.removeList(calendar) }
        print("Deleted list '\(name)'")
    }

    func newList(with name: String, source requestedSourceName: String?) throws {
        let store = EKEventStore()
        let sources = store.sources
        guard var source = sources.first else {
            throw RemsError.operationFailed("No existing list sources were found, please create a list in Reminders.app")
        }

        if let requestedSourceName = requestedSourceName {
            guard let requestedSource = sources.first(where: { $0.title == requestedSourceName }) else
            {
                throw RemsError.operationFailed("No source named '\(requestedSourceName)'")
            }

            source = requestedSource
        } else {
            let uniqueSources = Set(sources.map { $0.title })
            if uniqueSources.count > 1 {
                throw RemsError.operationFailed(
                    "Multiple sources were found, please specify one with --source:\n"
                        + uniqueSources.sorted().map { "  \($0)" }.joined(separator: "\n"))
            }
        }

        let newList = EKCalendar(for: .reminder, eventStore: store)
        newList.title = name
        newList.source = source

        do {
            try store.saveCalendar(newList, commit: true)
            print("Created new list '\(newList.title)'!")
        } catch let error {
            throw RemsError.operationFailed("Failed create new list with error: \(error)")
        }
    }

    func purgeLists(force: Bool = false, dryRun: Bool = false) throws {
        let calendars = try self.getCalendars()
        let reminders = try self.fetch(on: calendars, displayOptions: .all)
        guard reminders.allSatisfy({ $0.calendar != nil }) else {
            throw RemsError.operationFailed("A reminder has no list, so it is unclear which lists are empty.")
        }
        let remindersByCalendar = Dictionary(grouping: reminders) { $0.calendar.calendarIdentifier }
        let defaultCalID = store.defaultList?.calendarIdentifier
        let emptyCalendars = calendars.filter {
            remindersByCalendar[$0.calendarIdentifier] == nil
                && $0.calendarIdentifier != defaultCalID
        }

        if emptyCalendars.isEmpty {
            print("No empty lists found")
            return
        }

        print("\(dryRun ? "Would delete" : "Found") \(emptyCalendars.count) empty list(s):")
        for calendar in emptyCalendars {
            print("  \(calendar.title)")
        }
        if dryRun { return }

        if !force {
            try self.requireConfirmation("Delete all empty lists?")
        }

        var deleted = 0
        for calendar in emptyCalendars {
            let title = calendar.title
            do {
                try store.removeList(calendar)
                print("Deleted '\(title)'")
                deleted += 1
            } catch let error {
                Console.printError("Error: Failed to delete '\(title)': \(error.localizedDescription)")
            }
        }

        print("Deleted \(deleted) empty list(s)")
        if deleted != emptyCalendars.count {
            throw ExitCode.failure
        }
    }

    func renameList(oldName: String, newName: String) throws {
        let calendar = try self.calendar(withName: oldName)
        calendar.title = newName
        try self.perform("rename list") { try store.saveList(calendar) }
        print("Renamed list '\(oldName)' to '\(newName)'")
    }

    func edit(_ target: ReminderTarget, changes: ReminderChanges, displayOptions: DisplayOptions = .incomplete, dryRun: Bool = false) throws {
        let reminder = try self.findOne(target, displayOptions: displayOptions)
        // Setting a completion date completes the reminder.
        if changes.completionDate != nil && reminder.isRepeating && !reminder.isCompleted
            && target.selectors[0].matchesID(of: reminder) {
            throw RemsError.operationFailed(
                "'\(reminder.title ?? "<untitled>")' repeats, so a completion date would complete the current occurrence. "
                    + "Use: rems complete --id \(reminder.matchID) --occurrence YYYY-MM-DD --completion-date DATE")
        }
        try changes.validate(for: reminder)
        let warnings = changes.warnings(for: reminder)

        if dryRun {
            print("Would update reminder '\(reminder.title ?? "<untitled>")'")
        } else {
            changes.apply(to: reminder)
            try self.perform("update reminder") { try store.save(reminder) }
            print("Updated reminder '\(reminder.title ?? "<untitled>")'")
        }
        warnings.forEach(self.warn)
    }

    func move(itemAtIndex index: String, fromListNamed sourceName: String, toListNamed targetName: String, createList: Bool = false, displayOptions: DisplayOptions = .incomplete, dryRun: Bool = false) throws {
        let sourceCalendar = try self.calendar(withName: sourceName)
        let existingTarget = try self.findCalendar(withName: targetName)
        if existingTarget == nil && !createList {
            throw RemsError.listNotFound(targetName)
        }
        let reminder = try self.findOne(.lookup(index), on: [sourceCalendar], displayOptions: displayOptions)

        if dryRun {
            if existingTarget == nil {
                print("Would create list '\(targetName)'")
            }
            print("Would move '\(reminder.title ?? "<untitled>")' from '\(sourceName)' to '\(existingTarget?.title ?? targetName)'")
            return
        }

        let targetCalendar: EKCalendar
        if let existingTarget = existingTarget {
            targetCalendar = existingTarget
        } else {
            targetCalendar = try self.createCalendar(withName: targetName, source: sourceCalendar.source)
            print("Created list '\(targetName)'")
        }
        reminder.calendar = targetCalendar
        try self.perform("move reminder") { try store.save(reminder) }
        print("Moved '\(reminder.title ?? "<untitled>")' from '\(sourceName)' to '\(targetCalendar.title)'")
    }

    /// `occurrence` is the due day (YYYY-MM-DD) that the selected reminders must have.
    func setComplete(
        _ complete: Bool, target: ReminderTarget, occurrence: String? = nil,
        completionDate: Date? = nil, dryRun: Bool = false) throws
    {
        let allReminders = try self.fetch(on: self.calendars(for: target), displayOptions: .all)
        // Taken before any change, so a batch doesn't depend on its own effects.
        let candidates = Set(allReminders.filter { $0.isCompleted != complete }.map { $0.calendarItemIdentifier })
        let verb = complete ? "complete" : "uncomplete"
        var hadError = false
        var handled = Set<String>()

        for selector in target.selectors {
            do {
                let reminder = try selector.resolve(
                    in: allReminders, where: { candidates.contains($0.calendarItemIdentifier) })

                // Completing a repeating reminder twice would skip an occurrence.
                guard handled.insert(reminder.calendarItemIdentifier).inserted else { continue }

                guard candidates.contains(reminder.calendarItemIdentifier) else {
                    self.output("Reminder '\(reminder.title ?? selector.text)' is already \(verb)d")
                    continue
                }

                let isRepeating = complete && reminder.isRepeating
                if occurrence != nil || (isRepeating && selector.matchesID(of: reminder)) {
                    try self.checkOccurrence(occurrence, of: reminder)
                }

                if dryRun {
                    self.output("Would \(verb) '\(reminder.title ?? "<untitled>")'")
                    continue
                }

                let mayEnd = reminder.recurrenceRules?.contains { $0.recurrenceEnd != nil } == true
                reminder.isCompleted = complete
                if let completionDate = completionDate {
                    reminder.completionDate = completionDate
                }
                try self.perform("save reminder") { try store.save(reminder) }
                let moved = isRepeating ? ", the series moved to its next date\(mayEnd ? " if it has one left" : "")" : ""
                self.output("\(verb.capitalized)d '\(reminder.title ?? "<untitled>")'\(moved)")
            } catch let error {
                self.warn("Error: \(error.localizedDescription)")
                hadError = true
            }
        }

        if hadError {
            throw ExitCode.failure
        }
    }

    /// The ID stays with the open series, so a retry without this check completes the next occurrence.
    private func checkOccurrence(_ occurrence: String?, of reminder: EKReminder) throws {
        let title = reminder.title ?? "<untitled>"
        let dueDay = LocalDue(reminder.dueDateComponents)?.day
        guard let occurrence = occurrence else {
            throw RemsError.operationFailed(
                "'\(title)' repeats and is now due on \(dueDay ?? "no date"). "
                    + "Use --occurrence YYYY-MM-DD with the due day to complete.")
        }
        guard occurrence == dueDay else {
            throw RemsError.operationFailed(
                "'\(title)' is now due on \(dueDay ?? "no date"), not \(occurrence), so it was not completed.")
        }
    }

    func delete(
        _ target: ReminderTarget, displayOptions: DisplayOptions = .incomplete, series: Bool = false,
        dryRun: Bool = false, force: Bool = false) throws
    {
        let reminder = try self.findOne(target, displayOptions: displayOptions)
        let title = reminder.title ?? "<untitled>"

        if target.selectors[0].matchesID(of: reminder) && reminder.isRepeating && !reminder.isCompleted && !series {
            throw RemsError.operationFailed(
                "'\(title)' repeats, so this would delete the whole series. Use --series to do that.")
        }

        if dryRun {
            print("Would delete '\(title)'")
            return
        }

        if !force {
            try self.requireConfirmation("Delete '\(title)'?")
        }

        try self.perform("delete reminder") { try store.remove(reminder) }
        print("Deleted '\(title)'")
    }

    /// A nil list name means the default list.
    func addReminder(
        string: String,
        notes: String?,
        toListNamed name: String?,
        dueDateComponents: DateComponents?,
        priority: Priority,
        recurrence: Recurrence?,
        createList: Bool,
        outputFormat: OutputFormat) throws
    {
        let calendar: EKCalendar
        if let name = name {
            if let existing = try self.findCalendar(withName: name) {
                calendar = existing
            } else if createList, let source = try self.getCalendars().first?.source {
                calendar = try self.createCalendar(withName: name, source: source)
                if outputFormat == .json {
                    Console.printError("Created list '\(name)'")
                } else {
                    print("Created list '\(name)'")
                }
            } else {
                throw RemsError.listNotFound(name)
            }
        } else if let defaultList = store.defaultList {
            calendar = defaultList
        } else {
            throw RemsError.operationFailed("No default Reminders list is set.")
        }

        let reminder = EKReminder(eventStore: store.eventStore)
        reminder.calendar = calendar
        reminder.title = string
        reminder.notes = notes
        reminder.dueDateComponents = dueDateComponents
        reminder.priority = Int(priority.value.rawValue)
        if let dueDate = dueDateComponents?.date, dueDateComponents?.hour != nil {
            reminder.addAlarm(EKAlarm(absoluteDate: dueDate))
        }

        if let recurrence = recurrence {
            reminder.addRecurrenceRule(recurrence.recurrenceRule)
        }

        try self.perform("save reminder") { try store.save(reminder) }
        switch outputFormat {
        case .json:
            ReminderURLLookup.prefetch(externalIDs: [reminder.matchID])
            print(try encodeToJson(data: reminder))
            ReminderURLLookup.clearCache()
        case .quiet:
            break
        default:
            print("Added '\(reminder.title ?? "<untitled>")' to '\(calendar.title)'")
        }
    }

    // MARK: - Private functions

    private func fetch(on calendars: [EKCalendar], displayOptions: DisplayOptions) throws -> [EKReminder] {
        guard let reminders = try store.fetchReminders(in: calendars) else {
            throw RemsError.fetchFailed
        }
        return reminders.filter { self.shouldDisplay(reminder: $0, displayOptions: displayOptions) }
    }

    private func calendars(for target: ReminderTarget) throws -> [EKCalendar] {
        guard let name = target.listName else { return try self.getCalendars() }
        return [try self.calendar(withName: name)]
    }

    private func findOne(_ target: ReminderTarget, displayOptions: DisplayOptions) throws -> EKReminder {
        return try self.findOne(
            target.selectors[0], on: self.calendars(for: target), displayOptions: displayOptions)
    }

    private func findOne(
        _ selector: ReminderSelector, on calendars: [EKCalendar], displayOptions: DisplayOptions) throws -> EKReminder
    {
        let isCandidate = { self.shouldDisplay(reminder: $0, displayOptions: displayOptions) }
        let reminder = try selector.resolve(
            in: self.fetch(on: calendars, displayOptions: .all), where: isCandidate)
        guard selector.isID || isCandidate(reminder) else {
            throw RemsError.reminderExcluded(reminder.title ?? selector.text, isCompleted: reminder.isCompleted)
        }
        return reminder
    }

    private func perform(_ action: String, _ body: () throws -> Void) throws {
        do {
            try body()
        } catch let error {
            throw RemsError.operationFailed("Failed to \(action): \(error.localizedDescription)")
        }
    }

    private func requireConfirmation(_ prompt: String) throws {
        guard try self.confirm(prompt) else { throw RemsError.cancelled }
    }

    private func shouldDisplay(reminder: EKReminder, displayOptions: DisplayOptions) -> Bool {
        switch displayOptions {
        case .all:
            return true
        case .incomplete:
            return !reminder.isCompleted
        case .complete:
            return reminder.isCompleted
        }
    }

    private func createCalendar(withName name: String, source: EKSource?) throws -> EKCalendar {
        let newCalendar = EKCalendar(for: .reminder, eventStore: store.eventStore)
        newCalendar.title = name
        newCalendar.source = source
        try self.perform("create list") { try store.saveList(newCalendar) }
        return newCalendar
    }

    private func findCalendar(withName name: String) throws -> EKCalendar? {
        let calendars = try self.getCalendars()
        let exact = calendars.filter { $0.title == name }
        let matches = exact.isEmpty
            ? calendars.filter { $0.title.lowercased() == name.lowercased() }
            : exact
        guard matches.count <= 1 else {
            throw RemsError.ambiguousList(
                name, matches: matches.map { "\($0.title) (\($0.source?.title ?? "unknown account"))" })
        }
        return matches.first
    }

    private func calendar(withName name: String) throws -> EKCalendar {
        guard let calendar = try self.findCalendar(withName: name) else {
            throw RemsError.listNotFound(name)
        }
        return calendar
    }

    private func getCalendars() throws -> [EKCalendar] {
        let calendars = store.lists().filter { $0.allowsContentModifications }
        guard !calendars.isEmpty else { throw RemsError.noLists }
        return calendars
    }

    private func sortedReminderTuples<Element>(
        _ reminders: [Element],
        reminder: (Element) -> EKReminder,
        sort: Sort,
        order: CustomSortOrder,
        now: Date
    ) -> [Element] {
        let compare = sort.sortFunction(order: order, now: now)
        return reminders.enumerated().sorted { lhs, rhs in
            let lhsReminder = reminder(lhs.element)
            let rhsReminder = reminder(rhs.element)

            if compare(lhsReminder, rhsReminder) {
                return true
            }
            if compare(rhsReminder, lhsReminder) {
                return false
            }

            return lhs.offset < rhs.offset
        }.map(\.element)
    }

}

private func encodeToJson(data: Encodable) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return String(decoding: try encoder.encode(data), as: UTF8.self)
}
