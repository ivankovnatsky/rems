import ArgumentParser
import EventKit
@testable import RemsLibrary
import Testing

/// Holds unsaved EventKit objects in memory and never reaches the real store.
private final class FakeStore: ReminderStore {
    let eventStore = EKEventStore()
    var defaultList: EKCalendar?
    var calendars: [EKCalendar] = []
    var reminders: [EKReminder] = []
    var fetchFails = false
    var saved: [EKReminder] = []
    var removed: [EKReminder] = []
    var savedLists: [EKCalendar] = []

    func lists() -> [EKCalendar] { calendars }
    func fetchReminders(in lists: [EKCalendar]) -> [EKReminder]? {
        fetchFails ? nil : reminders.filter { reminder in
            lists.contains { $0.calendarIdentifier == reminder.calendar.calendarIdentifier }
        }
    }
    func save(_ reminder: EKReminder) throws { saved.append(reminder) }
    func remove(_ reminder: EKReminder) throws { removed.append(reminder) }
    func saveList(_ list: EKCalendar) throws { savedLists.append(list) }
    func removeList(_ list: EKCalendar) throws { Issue.record("Unexpected list removal") }

    func addList(_ title: String) -> EKCalendar {
        let list = EKCalendar(for: .reminder, eventStore: eventStore)
        list.title = title
        calendars.append(list)
        return list
    }

    func addReminder(_ title: String, to list: EKCalendar) -> EKReminder {
        let reminder = EKReminder(eventStore: eventStore)
        reminder.title = title
        reminder.calendar = list
        reminders.append(reminder)
        return reminder
    }
}

private final class SharedIDReminder: EKReminder {
    override var calendarItemExternalIdentifier: String! { "SHARED-ID" }
}

struct RemindersTests {
    private let store = FakeStore()
    private let first: EKReminder
    private let second: EKReminder
    private let timed = DateComponents(calendar: .current, year: 2030, month: 1, day: 2, hour: 9, minute: 5)
    private let dateOnly = DateComponents(calendar: .current, year: 2030, month: 1, day: 3)

    init() {
        let list = store.addList("Home")
        first = store.addReminder("Water plants", to: list)
        second = store.addReminder("Water garden", to: store.addList("Garden"))
    }

    private func reminders(confirm: Bool = true) -> Reminders {
        Reminders(store: store, confirm: { _ in confirm })
    }

    private func byID(_ reminder: EKReminder) throws -> ReminderTarget {
        try ReminderTarget(ids: [reminder.matchID], listName: nil, indexes: [])
    }

    @Test func idWorksAcrossListsAndOnCompleted() throws {
        try reminders().setComplete(true, target: byID(second))
        #expect(second.isCompleted)
        try reminders().edit(byID(second), changes: ReminderChanges(notes: "Back yard"))
        #expect(second.notes == "Back yard")
        try reminders().setComplete(false, target: byID(second))
        #expect(!second.isCompleted)
        try reminders().delete(byID(second), force: true)
        #expect(store.removed == [second])
        #expect(!first.isCompleted && first.notes == nil)
    }

    @Test func unknownIDFails() throws {
        let target = try ReminderTarget(ids: [String(first.matchID.prefix(8))], listName: nil, indexes: [])
        #expect(throws: RemsError.self) { try reminders().delete(target, force: true) }
        #expect(throws: RemsError.self) { try reminders().edit(target, changes: ReminderChanges(title: "x")) }
        #expect(throws: ExitCode.failure) { try reminders().setComplete(true, target: target) }
        #expect(throws: ExitCode.failure) { try reminders().setComplete(false, target: target) }
        #expect(store.saved.isEmpty && store.removed.isEmpty)
    }

    @Test func ambiguousTitleIsNotDeletedWithForce() throws {
        _ = store.addReminder("Water plants", to: first.calendar)
        let target = try ReminderTarget(ids: [], listName: "Home", indexes: ["Water plants"])
        #expect(throws: RemsError.self) { try reminders().delete(target, force: true) }
        #expect(store.removed.isEmpty)
    }

    @Test func unconfirmedDeleteFails() throws {
        #expect(throws: RemsError.cancelled) { try reminders(confirm: false).delete(byID(first)) }
        let noTerminal = Reminders(store: store, confirm: { _ in throw RemsError.confirmationUnavailable })
        #expect(throws: RemsError.confirmationUnavailable) { try noTerminal.delete(byID(first)) }
        #expect(store.removed.isEmpty)
    }

    @Test func repeatedSelectionIsCompletedOnce() throws {
        let target = try ReminderTarget(ids: [first.matchID, first.matchID], listName: nil, indexes: [])
        try reminders().setComplete(true, target: target)
        #expect(store.saved.count == 1)
    }

    private func lookup(_ text: String...) throws -> ReminderTarget {
        try ReminderTarget(ids: [], listName: "Home", indexes: text)
    }

    @Test func completedExactTitleIsNotReplacedByLooserMatch() throws {
        let milk = store.addReminder("Milk", to: first.calendar)
        let oatMilk = store.addReminder("Oat Milk", to: first.calendar)
        _ = store.addList("Other")
        milk.isCompleted = true

        try reminders().setComplete(true, target: lookup("Milk"))
        #expect(!oatMilk.isCompleted)
        let excluded = RemsError.reminderExcluded("Milk", isCompleted: true)
        #expect(throws: excluded) { try reminders().edit(lookup("Milk"), changes: ReminderChanges(notes: "x")) }
        #expect(throws: excluded) { try reminders().delete(lookup("Milk"), force: true) }
        #expect(throws: excluded) {
            try reminders().move(itemAtIndex: "Milk", fromListNamed: "Home", toListNamed: "Other")
        }
        #expect(store.saved.isEmpty && store.removed.isEmpty)

        try reminders().delete(lookup("Milk"), displayOptions: .all, force: true)
        #expect(store.removed == [milk])
    }

    @Test(arguments: [DisplayOptions.all, .incomplete, .complete])
    func shownIndexMeansTheSameReminderEverywhere(_ options: DisplayOptions) throws {
        first.isCompleted = true
        for title in ["Open", "Done", "Last"] {
            store.addReminder(title, to: first.calendar).isCompleted = title == "Done"
        }
        let home = first.calendar
        let other = store.addList("Other")
        let shown = try reminders().indexedReminders(onListNamed: "Home", displayOptions: options)
        #expect(shown.count == (options == .all ? 4 : 2))

        for (reminder, index) in shown {
            let wasCompleted = reminder.isCompleted
            store.saved = []
            try reminders().setComplete(wasCompleted, target: lookup("\(index)"))
            #expect(store.saved.isEmpty)
            try reminders().setComplete(!wasCompleted, target: lookup("\(index)"))
            #expect(store.saved == [reminder])
            try reminders().setComplete(wasCompleted, target: lookup("\(index)"))
            #expect(reminder.isCompleted == wasCompleted)

            store.saved = []
            try reminders().edit(lookup("\(index)"), changes: ReminderChanges(notes: "x"), displayOptions: options)
            #expect(store.saved == [reminder])
            try reminders().delete(lookup("\(index)"), displayOptions: options, force: true)
            #expect(store.removed.last == reminder)
            try reminders().move(
                itemAtIndex: "\(index)", fromListNamed: "Home", toListNamed: "Other", displayOptions: options)
            #expect(reminder.calendar == other)
            reminder.calendar = home
        }
    }

    @Test func indexOfAnExcludedReminderIsRefused() throws {
        first.isCompleted = true
        _ = store.addReminder("Open", to: first.calendar)
        let excluded = RemsError.reminderExcluded("Water plants", isCompleted: true)
        #expect(throws: excluded) { try reminders().edit(lookup("0"), changes: ReminderChanges(notes: "x")) }
        #expect(throws: excluded) { try reminders().delete(lookup("0"), force: true) }
        #expect(store.saved.isEmpty && store.removed.isEmpty)
    }

    private func addSharedIDPair() -> [EKReminder] {
        ["One", "Two"].map { title in
            let reminder = store.addReminder(title, to: first.calendar)
            object_setClass(reminder, SharedIDReminder.self)
            return reminder
        }
    }

    @Test func sharedIDIsAmbiguousWhateverTheState() throws {
        let pair = addSharedIDPair()
        pair[0].isCompleted = true
        let target = try ReminderTarget(ids: ["SHARED-ID"], listName: nil, indexes: [])
        #expect(throws: ExitCode.failure) { try reminders().setComplete(true, target: target) }
        #expect(throws: ExitCode.failure) { try reminders().setComplete(false, target: target) }
        #expect(store.saved.isEmpty)
    }

    @Test func remindersSharingAnIDAreBothCompleted() throws {
        let pair = addSharedIDPair()
        try reminders().setComplete(true, target: lookup("One", "Two"))
        #expect(store.saved == pair)
    }

    @Test func listNamePrefersExactAndRejectsSeveral() throws {
        let lower = store.addList("home")
        try reminders().renameList(oldName: "home", newName: "Flat")
        #expect(lower.title == "Flat" && first.calendar.title == "Home")
        try reminders().renameList(oldName: "FLAT", newName: "home")
        #expect(store.savedLists == [lower, lower])

        func expectAmbiguous(_ name: String) {
            let error = RemsError.ambiguousList(name, matches: ["Home (unknown account)", "\(lower.title) (unknown account)"])
            #expect(throws: error) { try reminders().renameList(oldName: name, newName: "x") }
            #expect(throws: error) { try reminders().deleteList(withName: name, force: true, deleteItems: true) }
            #expect(throws: error) { try add(to: name) }
            #expect(throws: error) {
                try reminders().move(itemAtIndex: "0", fromListNamed: "Garden", toListNamed: name, createList: true)
            }
        }
        expectAmbiguous("HOME")
        lower.title = "Home"
        expectAmbiguous("Home")
        #expect(store.savedLists.count == 2 && store.saved.isEmpty)
    }

    @Test func failedReadIsAnError() {
        func show() throws {
            try reminders().showAllReminders(
                dueOn: nil, includeOverdue: false, displayOptions: .all, outputFormat: .json)
        }
        store.fetchFails = true
        #expect(throws: RemsError.fetchFailed) { try show() }
        store.calendars = []
        #expect(throws: RemsError.noLists) { try show() }
    }

    @Test func moveDryRunWritesNothing() throws {
        try reminders().move(
            itemAtIndex: "0", fromListNamed: "Home", toListNamed: "New", createList: true, dryRun: true)
        #expect(store.savedLists.isEmpty && store.saved.isEmpty)
        #expect(first.calendar.title == "Home")
    }

    @Test func moveOfMissingReminderDoesNotCreateList() {
        #expect(throws: RemsError.reminderNotFound("7")) {
            try reminders().move(itemAtIndex: "7", fromListNamed: "Home", toListNamed: "New", createList: true)
        }
        #expect(store.savedLists.isEmpty)
    }

    private func add(to list: String?) throws {
        try reminders().addReminder(
            string: "Feed cat", notes: nil, toListNamed: list, dueDateComponents: dateOnly, priority: .none,
            recurrence: Recurrence(argument: "every 2 weeks on sunday"), createList: false, outputFormat: .quiet)
    }

    @Test func addUsesDefaultListOnlyWhenAsked() throws {
        #expect(throws: RemsError.self) { try add(to: nil) }
        store.defaultList = second.calendar
        try add(to: nil)
        #expect(store.saved.first?.calendar.title == "Garden")
        #expect(store.saved.first?.recurrenceRules?.first?.interval == 2)
        #expect(throws: RemsError.listNotFound("Missing")) { try add(to: "Missing") }
    }

    @Test func dateOnlyDueRemovesTimeAlarmAndKeepsLocationAlarm() throws {
        let place = EKAlarm()
        place.structuredLocation = EKStructuredLocation(title: "Shop")
        place.proximity = .enter
        first.addAlarm(place)
        ReminderChanges(dueDate: timed).apply(to: first)
        #expect(first.alarms?.count == 2)

        ReminderChanges(dueDate: dateOnly).apply(to: first)
        #expect(first.alarms?.count == 1)
        #expect(first.alarms?.first?.structuredLocation?.title == "Shop")
        #expect(first.dueDateComponents?.hour == nil)
        #expect(first.dueDateComponents?.day == 3)
    }

    private var laterTimed: DateComponents {
        DateComponents(calendar: .current, year: 2030, month: 1, day: 5, hour: 10, minute: 0)
    }

    @Test func newDueTimeKeepsExtraAlarms() throws {
        let fixed = try #require(dateOnly.date)
        ReminderChanges(dueDate: timed).apply(to: first)
        first.addAlarm(EKAlarm(relativeOffset: -3_600))
        first.addAlarm(EKAlarm(absoluteDate: fixed))

        let change = ReminderChanges(dueDate: laterTimed)
        #expect(change.warnings(for: first).isEmpty)
        change.apply(to: first)
        let alarms = try #require(first.alarms)
        #expect(Set(alarms.compactMap { $0.absoluteDate }) == [fixed, try #require(laterTimed.date)])
        #expect(alarms.filter { $0.absoluteDate == nil }.map { $0.relativeOffset } == [-3_600])
    }

    @Test func relativeAlarmAtDueTimeIsNotDoubled() {
        first.dueDateComponents = timed
        first.addAlarm(EKAlarm(relativeOffset: 0))
        ReminderChanges(dueDate: laterTimed).apply(to: first)
        #expect(first.alarms?.count == 1)
    }

    @Test func sameDueDateChangesNothing() {
        first.dueDateComponents = timed
        ReminderChanges(dueDate: timed).apply(to: first)
        #expect(first.alarms?.isEmpty != false)
    }

    @Test(arguments: [true, false])
    func losingTheDueTimeWarnsAboutExtraAlarms(clear: Bool) {
        ReminderChanges(dueDate: timed).apply(to: first)
        let change = clear ? ReminderChanges(clearDueDate: true) : ReminderChanges(dueDate: dateOnly)
        #expect(change.warnings(for: first).isEmpty)
        first.addAlarm(EKAlarm(relativeOffset: -3_600))
        #expect(change.warnings(for: first).contains { $0.contains("1 extra alert") })
        change.apply(to: first)
        #expect(first.alarms?.isEmpty != false)
    }

    @Test(arguments: [true, false])
    func clearingTheDueDateWarnsAboutTheRepeatRule(dryRun: Bool) throws {
        var warnings: [String] = []
        let reminders = Reminders(store: store, confirm: { _ in true }, warn: { warnings.append($0) })
        try reminders.edit(byID(first), changes: ReminderChanges(clearDueDate: true), dryRun: dryRun)
        #expect(warnings.isEmpty)

        ReminderChanges(dueDate: dateOnly, recurrence: Recurrence(.daily)).apply(to: first)
        try reminders.edit(byID(first), changes: ReminderChanges(clearDueDate: true), dryRun: dryRun)
        #expect(warnings.count == 1 && warnings[0].contains("repeat rule"))
        #expect((first.recurrenceRules?.isEmpty == false) == dryRun)
    }

    @Test(arguments: [true, false])
    func repeatNeedsADueDate(dryRun: Bool) throws {
        #expect(throws: RemsError.self) {
            try reminders().edit(byID(first), changes: ReminderChanges(recurrence: Recurrence(.daily)), dryRun: dryRun)
        }
        #expect(first.recurrenceRules?.isEmpty != false && store.saved.isEmpty)
        try reminders().edit(
            byID(first), changes: ReminderChanges(dueDate: dateOnly, recurrence: Recurrence(.daily)), dryRun: dryRun)
        #expect(store.saved.count == (dryRun ? 0 : 1))
    }

    @Test func clearRepeatKeepsDueDateAndAlarm() {
        ReminderChanges(dueDate: timed, recurrence: Recurrence(.daily)).apply(to: first)
        #expect(first.recurrenceRules?.count == 1)
        ReminderChanges(clearRecurrence: true).apply(to: first)
        #expect(first.recurrenceRules?.isEmpty != false)
        #expect(first.dueDateComponents?.hour == 9)
        #expect(first.alarms?.count == 1)
    }

    private func json(_ reminder: EKReminder) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(reminder)) as? [String: Any])
    }

    @Test func jsonHasLocalDueKeys() throws {
        ReminderChanges(dueDate: timed).apply(to: first)
        var object = try json(first)
        #expect(object["externalId"] as? String == first.matchID)
        #expect(object["dueDay"] as? String == "2030-01-02")
        #expect(object["dueTime"] as? String == "09:05")
        #expect(object["allDay"] as? Bool == false)
        #expect(object["dueDate"] != nil)

        ReminderChanges(dueDate: dateOnly).apply(to: first)
        object = try json(first)
        #expect(object["dueDay"] as? String == "2030-01-03")
        #expect(object["dueTime"] is NSNull)
        #expect(object["allDay"] as? Bool == true)

        object = try json(second)
        #expect(object["dueDay"] is NSNull)
        #expect(object["allDay"] as? Bool == false)
    }
}
