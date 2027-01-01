import ArgumentParser
import EventKit
import Foundation

private let reminders = Reminders()

protocol SkipsAccessRequest {}

private func requireText(_ text: String, _ name: String) throws {
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        throw ValidationError("The \(name) cannot be empty")
    }
}

private struct Lists: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Manage reminder lists",
        subcommands: [
            Lists.Show.self,
            Lists.New.self,
            Lists.Delete.self,
            Lists.Clean.self,
            Lists.Rename.self,
        ]
    )

    struct Show: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Print the name of lists")
        @Option(
            name: .shortAndLong,
            help: "Output format: plain, table, json, tsv, or quiet")
        var format: OutputFormat = .plain

        func run() throws {
            try reminders.showLists(outputFormat: format)
        }
    }

    struct New: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Create a new list")

        @Argument(
            help: "The name of the new list")
        var listName: String

        @Option(
            name: .shortAndLong,
            help: "The name of the source of the list, if all your lists use the same source it will default to that")
        var source: String?

        func validate() throws {
            try requireText(self.listName, "list name")
        }

        func run() throws {
            try reminders.newList(with: self.listName, source: self.source)
        }
    }

    struct Delete: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Delete a list")

        @Argument(
            help: "The name of the list to delete, see 'lists' for names",
            completion: .custom(listNameCompletion))
        var listName: String

        @Flag(
            name: .shortAndLong,
            help: "Skip confirmation prompt")
        var force = false

        @Flag(
            help: "Delete the list even if it has items")
        var deleteItems = false

        func run() throws {
            try reminders.deleteList(withName: self.listName, force: self.force, deleteItems: self.deleteItems)
        }
    }

    struct Clean: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Delete all empty lists")

        @Flag(
            name: .shortAndLong,
            help: "Skip confirmation prompt")
        var force = false

        @Flag(
            name: [.customShort("n"), .customLong("dry-run")],
            help: "Preview the action without making changes")
        var dryRun = false

        func run() throws {
            try reminders.purgeLists(force: force, dryRun: dryRun)
        }
    }

    struct Rename: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Rename a list")

        @Argument(
            help: "The current name of the list",
            completion: .custom(listNameCompletion))
        var listName: String

        @Argument(
            help: "The new name for the list")
        var newName: String

        func validate() throws {
            try requireText(self.newName, "new list name")
        }

        func run() throws {
            try reminders.renameList(oldName: self.listName, newName: self.newName)
        }
    }
}

struct Show: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Print reminders, optionally filtered by list")

    @Argument(
        help: "The list to print items from, see 'lists' for names. Omit to show all reminders",
        completion: .custom(listNameCompletion))
    var listName: String?

    @Option(
        name: .long,
        help: "Filter reminders: today, tomorrow, week, overdue, upcoming, completed, or all")
    var filter: ReminderFilter?

    @Flag(help: "Show completed items only")
    var onlyCompleted = false

    @Flag(help: "Include completed items in output")
    var includeCompleted = false

    @Flag(help: "When using --due-date, also include items due before the due date")
    var includeOverdue = false

    @Option(
        name: .shortAndLong,
        help: "Show the reminders in a specific order, one of: \(Sort.commaSeparatedCases)")
    var sort: Sort = .dueDate

    @Option(
        name: [.customShort("o"), .long],
        help: "How the sort order should be applied, one of: \(CustomSortOrder.commaSeparatedCases)")
    var sortOrder: CustomSortOrder?

    @Option(
        name: .shortAndLong,
        help: "Show only reminders due on this date")
    var dueDate: DateComponents?

    @Option(
        name: .shortAndLong,
        help: "Output format: plain, table, json, tsv, or quiet")
    var format: OutputFormat = .plain

    @Flag(help: "Show notes in plain and table output. JSON always has them")
    var notes = false

    func validate() throws {
        if self.onlyCompleted && self.includeCompleted {
            throw ValidationError(
                "Cannot specify both --show-completed and --only-completed")
        }
        if self.filter != nil && self.listName != nil {
            throw ValidationError(
                "Cannot use --filter with a specific list")
        }
        if self.filter != nil && (self.onlyCompleted || self.includeCompleted) {
            throw ValidationError(
                "Cannot use --filter with --only-completed or --include-completed")
        }
    }

    func run() throws {
        let resolvedSortOrder = self.sortOrder ?? sort.defaultOrder

        if let listName = self.listName {
            var displayOptions = DisplayOptions.incomplete
            if self.onlyCompleted {
                displayOptions = .complete
            } else if self.includeCompleted {
                displayOptions = .all
            }

            try reminders.showListItems(
                withName: listName, dueOn: self.dueDate, includeOverdue: self.includeOverdue,
                displayOptions: displayOptions, outputFormat: format,
                sort: sort, sortOrder: resolvedSortOrder, showNotes: notes)
        } else {
            var displayOptions = DisplayOptions.incomplete
            if self.filter != nil {
                displayOptions = .all
            } else if self.onlyCompleted {
                displayOptions = .complete
            } else if self.includeCompleted {
                displayOptions = .all
            }

            try reminders.showAllReminders(
                dueOn: self.dueDate, includeOverdue: self.includeOverdue,
                displayOptions: displayOptions, outputFormat: format,
                filter: self.filter,
                sort: sort, sortOrder: resolvedSortOrder, showNotes: notes)
        }
    }
}

private struct Add: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Add a reminder to a list")

    @Argument(
        help: "The list to add to, see 'lists' for names",
        completion: .custom(listNameCompletion))
    var listName: String?

    @Argument(
        parsing: .remaining,
        help: "The reminder contents")
    var reminder: [String] = []

    @Flag(help: "Add to the default list, all arguments are then the reminder contents")
    var defaultList = false

    @Option(
        name: .shortAndLong,
        help: "The date the reminder is due")
    var dueDate: DateComponents?

    @Option(
        name: .shortAndLong,
        help: "The priority of the reminder")
    var priority: Priority = .none

    @Option(
        name: .shortAndLong,
        help: "Output format: plain, table, json, tsv, or quiet")
    var format: OutputFormat = .plain

    @Option(
        name: .shortAndLong,
        help: "The notes to add to the reminder")
    var notes: String?

    @Option(
        name: [.customLong("repeat"), .customShort("r")],
        help: Recurrence.argumentHelp)
    var recurrence: Recurrence?

    @Flag(name: .shortAndLong, help: "Create the list if it doesn't exist")
    var create = false

    private var title: String {
        let words = self.defaultList ? [self.listName].compactMap { $0 } + self.reminder : self.reminder
        return words.joined(separator: " ")
    }

    func validate() throws {
        if self.defaultList {
            if self.listName == nil {
                throw ValidationError("Specify the reminder contents")
            }
            if self.create {
                throw ValidationError("Cannot specify both --default-list and --create")
            }
        } else if self.listName == nil || self.reminder.isEmpty {
            throw ValidationError("Specify a list name and the reminder contents, or use --default-list")
        }
        try requireText(self.title, "reminder title")
        if self.create, let listName = self.listName {
            try requireText(listName, "list name")
        }
        if self.recurrence != nil && self.dueDate == nil {
            throw ValidationError("--repeat needs --due-date")
        }
    }

    func run() throws {
        try reminders.addReminder(
            string: self.title,
            notes: self.notes,
            toListNamed: self.defaultList ? nil : self.listName,
            dueDateComponents: self.dueDate,
            priority: priority,
            recurrence: recurrence,
            createList: create,
            outputFormat: format)
    }
}

private struct Complete: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Complete one or more reminders")

    @Argument(
        help: "The list to complete a reminder on, see 'lists' for names",
        completion: .custom(listNameCompletion))
    var listName: String?

    @Argument(
        help: "The index(es), id(s), or title(s) of the reminders, see 'show' for indexes")
    var indexes: [String] = []

    @Option(
        name: .customLong("id"),
        help: "The exact external ID of a reminder, instead of a list name and indexes. Can be repeated")
    var ids: [String] = []

    @Option(
        name: .long,
        help: "The due day (YYYY-MM-DD) the reminder must have. Required for a repeating reminder picked by ID")
    var occurrence: String?

    @Option(
        name: .long,
        help: "The completion date to set on the reminder")
    var completionDate: DateComponents?

    @Flag(
        name: [.customShort("n"), .customLong("dry-run")],
        help: "Preview the action without making changes")
    var dryRun = false

    private func target() throws -> ReminderTarget {
        try ReminderTarget(ids: self.ids, listName: self.listName, indexes: self.indexes)
    }

    func validate() throws {
        _ = try self.target()
        if let occurrence = self.occurrence,
           LocalDue(DateComponents(argument: occurrence))?.day != occurrence {
            throw ValidationError("--occurrence must be a date as YYYY-MM-DD")
        }
    }

    func run() throws {
        try reminders.setComplete(
            true, target: self.target(), occurrence: self.occurrence,
            completionDate: self.completionDate?.date, dryRun: self.dryRun)
    }
}

private struct Uncomplete: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Uncomplete one or more reminders")

    @Argument(
        help: "The list to uncomplete a reminder on, see 'lists' for names",
        completion: .custom(listNameCompletion))
    var listName: String?

    @Argument(
        help: "The index(es), id(s), or title(s) of the reminders, see 'show' for indexes")
    var indexes: [String] = []

    @Option(
        name: .customLong("id"),
        help: "The exact external ID of a reminder, instead of a list name and indexes. Can be repeated")
    var ids: [String] = []

    @Flag(
        name: [.customShort("n"), .customLong("dry-run")],
        help: "Preview the action without making changes")
    var dryRun = false

    private func target() throws -> ReminderTarget {
        try ReminderTarget(ids: self.ids, listName: self.listName, indexes: self.indexes)
    }

    func validate() throws {
        _ = try self.target()
    }

    func run() throws {
        try reminders.setComplete(false, target: self.target(), dryRun: self.dryRun)
    }
}

private struct Delete: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Delete a reminder")

    @Argument(
        help: "The list to delete a reminder on, see 'lists' for names",
        completion: .custom(listNameCompletion))
    var listName: String?

    @Argument(
        help: "The index, id, or title of the reminder, see 'show' for indexes")
    var index: String?

    @Option(
        name: .customLong("id"),
        help: "The exact external ID of the reminder, instead of a list name and index")
    var ids: [String] = []

    @Flag(help: "Show completed items only")
    var onlyCompleted = false

    @Flag(help: "Include completed items in output")
    var includeCompleted = false

    @Flag(
        name: [.customShort("n"), .customLong("dry-run")],
        help: "Preview the action without making changes")
    var dryRun = false

    @Flag(help: "Delete a whole repeating series. Required for an open repeating reminder picked by ID")
    var series = false

    @Flag(
        name: .shortAndLong,
        help: "Skip confirmation prompt")
    var force = false

    private func target() throws -> ReminderTarget {
        try .one(ids: self.ids, listName: self.listName, index: self.index)
    }

    func validate() throws {
        if !self.ids.isEmpty && (self.onlyCompleted || self.includeCompleted) {
            throw ValidationError("--id already covers completed reminders")
        }
        _ = try self.target()
        if self.onlyCompleted && self.includeCompleted {
            throw ValidationError(
                "Cannot specify both --show-completed and --only-completed")
        }
    }

    func run() throws {
        var displayOptions = DisplayOptions.incomplete
        if self.onlyCompleted {
            displayOptions = .complete
        } else if self.includeCompleted {
            displayOptions = .all
        }

        try reminders.delete(
            self.target(), displayOptions: displayOptions, series: self.series,
            dryRun: self.dryRun, force: self.force)
    }
}

func listNameCompletion(_ arguments: [String]) -> [String] {
    guard let names = try? reminders.getListNames() else { return [] }
    return names.map { $0.replacingOccurrences(of: ":", with: "\\:") }
}

private struct Edit: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Edit the text of a reminder")

    @Argument(
        help: "The list to edit a reminder on, see 'lists' for names",
        completion: .custom(listNameCompletion))
    var listName: String?

    @Argument(
        help: "The index, id, or title of the reminder, see 'show' for indexes")
    var index: String?

    @Option(
        name: .customLong("id"),
        help: "The exact external ID of the reminder, instead of a list name and index")
    var ids: [String] = []

    @Option(
        name: .long,
        help: "The notes to set on the reminder, overwriting previous notes")
    var notes: String?

    @Option(
        name: .shortAndLong,
        help: "The due date to set on the reminder")
    var dueDate: DateComponents?

    @Option(
        name: .shortAndLong,
        help: "The priority to set on the reminder")
    var priority: Priority?

    @Option(
        name: [.customLong("repeat"), .customShort("r")],
        help: Recurrence.argumentHelp)
    var recurrence: Recurrence?

    @Option(
        name: .long,
        help: "The completion date to set on the reminder")
    var completionDate: DateComponents?

    @Flag(help: "Clear the due date on the reminder")
    var clearDueDate = false

    @Flag(help: "Stop the reminder repeating, keeping its due date")
    var clearRepeat = false

    @Flag(help: "Show completed items only")
    var onlyCompleted = false

    @Flag(help: "Include completed items in output")
    var includeCompleted = false

    @Flag(
        name: [.customShort("n"), .customLong("dry-run")],
        help: "Preview the action without making changes")
    var dryRun = false

    @Argument(
        parsing: .remaining,
        help: "The new reminder contents")
    var reminder: [String] = []

    private func target() throws -> ReminderTarget {
        let byID = !self.ids.isEmpty
        return try .one(ids: self.ids, listName: byID ? nil : self.listName, index: byID ? nil : self.index)
    }

    /// With --id there is no list name or index, so every positional argument is the new text.
    private var newText: String? {
        let words = self.ids.isEmpty
            ? self.reminder
            : [self.listName, self.index].compactMap { $0 } + self.reminder
        return words.isEmpty ? nil : words.joined(separator: " ")
    }

    func validate() throws {
        if !self.ids.isEmpty && (self.onlyCompleted || self.includeCompleted) {
            throw ValidationError("--id already covers completed reminders")
        }
        _ = try self.target()
        if self.newText == nil && self.notes == nil && self.dueDate == nil && self.priority == nil && self.recurrence == nil && self.completionDate == nil && !self.clearDueDate && !self.clearRepeat {
            throw ValidationError("Must specify either new reminder content, notes, due date, clear due date, priority, repeat, clear repeat, or completion date")
        }
        if let newText = self.newText {
            try requireText(newText, "new title")
        }
        if self.dueDate != nil && self.clearDueDate {
            throw ValidationError("Cannot specify both --due-date and --clear-due-date")
        }
        if self.recurrence != nil && self.clearDueDate {
            throw ValidationError("Cannot specify both --repeat and --clear-due-date")
        }
        if self.recurrence != nil && self.clearRepeat {
            throw ValidationError("Cannot specify both --repeat and --clear-repeat")
        }
        if self.onlyCompleted && self.includeCompleted {
            throw ValidationError(
                "Cannot specify both --show-completed and --only-completed")
        }
    }

    func run() throws {
        var displayOptions = DisplayOptions.incomplete
        if self.onlyCompleted {
            displayOptions = .complete
        } else if self.includeCompleted {
            displayOptions = .all
        }

        try reminders.edit(
            self.target(),
            changes: ReminderChanges(
                title: self.newText,
                notes: self.notes,
                dueDate: self.dueDate,
                clearDueDate: self.clearDueDate,
                priority: self.priority,
                recurrence: self.recurrence,
                clearRecurrence: self.clearRepeat,
                completionDate: self.completionDate?.date),
            displayOptions: displayOptions,
            dryRun: self.dryRun
        )
    }
}

private struct Move: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Move a reminder to a different list")

    @Argument(
        help: "The list to move a reminder from, see 'lists' for names",
        completion: .custom(listNameCompletion))
    var fromListName: String

    @Argument(
        help: "The index, id, or title of the reminder to move, see 'show' for indexes")
    var index: String

    @Argument(
        help: "The list to move the reminder to, see 'lists' for names",
        completion: .custom(listNameCompletion))
    var toListName: String

    @Flag(name: .shortAndLong, help: "Create the destination list if it doesn't exist")
    var create = false

    @Flag(help: "Show completed items only")
    var onlyCompleted = false

    @Flag(help: "Include completed items in output")
    var includeCompleted = false

    @Flag(
        name: [.customShort("n"), .customLong("dry-run")],
        help: "Preview the action without making changes")
    var dryRun = false

    func validate() throws {
        if self.create {
            try requireText(self.toListName, "destination list name")
        }
        if self.onlyCompleted && self.includeCompleted {
            throw ValidationError(
                "Cannot specify both --show-completed and --only-completed")
        }
    }

    func run() throws {
        var displayOptions = DisplayOptions.incomplete
        if self.onlyCompleted {
            displayOptions = .complete
        } else if self.includeCompleted {
            displayOptions = .all
        }

        try reminders.move(
            itemAtIndex: self.index,
            fromListNamed: self.fromListName,
            toListNamed: self.toListName,
            createList: self.create,
            displayOptions: displayOptions,
            dryRun: self.dryRun)
    }
}


private struct Auth: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Manage Reminders authorization",
        subcommands: [
            Auth.Status.self,
            Auth.Request.self,
        ]
    )

    struct Status: ParsableCommand, SkipsAccessRequest {
        static let configuration = CommandConfiguration(
            abstract: "Show Reminders authorization status")

        func run() {
            printAuthorizationStatus()
        }
    }

    struct Request: ParsableCommand, SkipsAccessRequest {
        static let configuration = CommandConfiguration(
            abstract: "Request Reminders access")

        func run() {
            let current = EKEventStore.authorizationStatus(for: .reminder)
            if current == .notDetermined {
                let (granted, error) = Reminders.requestAccess()
                printAuthorizationStatus()
                if !granted {
                    if let error = error {
                        Console.printError("Error: \(error.localizedDescription)")
                    }
                    Darwin.exit(1)
                }
            } else {
                printAuthorizationStatus()
                if current == .denied || current == .restricted || isWriteOnly(current) {
                    Darwin.exit(1)
                }
            }
        }
    }
}

private func isWriteOnly(_ status: EKAuthorizationStatus) -> Bool {
    if #available(macOS 14.0, *) { return status == .writeOnly }
    return false
}

private func printAuthorizationStatus() {
    let status = EKEventStore.authorizationStatus(for: .reminder)
    switch status {
    case .notDetermined:
        print("not-determined")
    case .restricted:
        print("restricted")
    case .denied:
        print("denied")
        print("Grant access in System Settings > Privacy & Security > Reminders")
    case .fullAccess:
        print("full-access")
    case .writeOnly:
        print("write-only")
        print("Grant full access in System Settings > Privacy & Security > Reminders")
    case .authorized:
        print("authorized")
    @unknown default:
        print("unknown")
    }
}

public struct CLI: ParsableCommand {
    public static let configuration = CommandConfiguration(
        commandName: "rems",
        abstract: "Interact with macOS Reminders from the command line",
        version: "0.1.0",
        subcommands: [
            Add.self,
            Auth.self,
            Complete.self,
            Uncomplete.self,
            Delete.self,
            Edit.self,
            Lists.self,
            Move.self,
            Show.self,
        ],
        defaultSubcommand: Show.self
    )

    public init() {}

    public static func commandSkipsAccess(_ command: ParsableCommand) -> Bool {
        return command is SkipsAccessRequest || type(of: command).configuration.commandName == "help"
    }
}
