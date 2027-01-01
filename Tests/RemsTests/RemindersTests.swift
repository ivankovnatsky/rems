import ArgumentParser
import EventKit
import Foundation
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
            // EventKit can return reminders without a list.
            guard let list = reminder.calendar else { return true }
            return lists.contains { $0.calendarIdentifier == list.calendarIdentifier }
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

    private let earlier = DateComponents(calendar: .current, timeZone: .current, year: 2029, month: 12, day: 30)

    private func day(_ components: DateComponents?) -> String? { LocalDue(components)?.day }
    private func time(_ components: DateComponents?) -> String? { LocalDue(components)?.time }

    @Test(arguments: [true, false], [true, false])
    func startFollowsTheDueDate(fromTimed: Bool, toTimed: Bool) {
        var old = fromTimed ? timed : dateOnly
        var new = toTimed ? laterTimed : DateComponents(calendar: .current, year: 2030, month: 1, day: 5)
        old.timeZone = .current
        new.timeZone = .current
        first.dueDateComponents = old
        first.startDateComponents = old
        ReminderChanges(recurrence: Recurrence(.daily)).apply(to: first)

        ReminderChanges(dueDate: new).apply(to: first)
        for dates in [first.startDateComponents, first.dueDateComponents] {
            #expect(day(dates) == "2030-01-05")
            #expect(time(dates) == (toTimed ? "10:00" : nil))
            if toTimed { #expect(dates?.timeZone == .current) }
        }
        #expect(first.recurrenceRules?.count == 1)
        #expect((first.alarms ?? []).count == (toTimed ? 1 : 0))
    }

    @Test func dueTimeSurvivesAllDayAndBack() {
        var due = laterTimed
        due.timeZone = .current
        ReminderChanges(dueDate: due).apply(to: first)
        ReminderChanges(dueDate: dateOnly).apply(to: first)
        ReminderChanges(dueDate: due).apply(to: first)
        for dates in [first.startDateComponents, first.dueDateComponents] {
            #expect(day(dates) == "2030-01-05" && time(dates) == "10:00")
            #expect(dates?.timeZone == .current)
        }
    }

    @Test func earlierStartIsKept() {
        first.dueDateComponents = dateOnly
        first.startDateComponents = earlier
        var due = laterTimed
        due.timeZone = .current
        ReminderChanges(dueDate: due).apply(to: first)
        #expect(day(first.startDateComponents) == "2029-12-30")
        #expect(time(first.dueDateComponents) == "10:00")
        #expect(first.dueDateComponents?.timeZone == .current)

        ReminderChanges(clearDueDate: true).apply(to: first)
        #expect(first.dueDateComponents == nil)
        #expect(day(first.startDateComponents) == "2029-12-30")
    }

    @Test(arguments: [true, false], [[true, true, true], [false, false, false], [true, false, true], [false, true, false]])
    func keptStartSurvivesRepeatedEdits(startTimed: Bool, dueTimed: [Bool]) {
        for oldTimed in [true, false] {
            let reminder = EKReminder(eventStore: store.eventStore)
            var start = earlier
            if startTimed { (start.hour, start.minute) = (9, 0) }
            var old = oldTimed ? timed : dateOnly
            old.timeZone = .current
            reminder.startDateComponents = start
            reminder.dueDateComponents = old

            for (index, isTimed) in dueTimed.enumerated() {
                var due = DateComponents(calendar: .current, timeZone: .current, year: 2030, month: 1, day: 10 + index)
                if isTimed { (due.hour, due.minute) = (10, 0) }
                ReminderChanges(dueDate: due).apply(to: reminder)
                #expect(day(reminder.startDateComponents) == "2029-12-30")
                #expect((time(reminder.startDateComponents) ?? "00:00") == (startTimed ? "09:00" : "00:00"))
                #expect(day(reminder.dueDateComponents) == "2030-01-\(10 + index)")
                #expect(time(reminder.dueDateComponents) == (isTimed ? "10:00" : nil))
                if isTimed { #expect(reminder.dueDateComponents?.timeZone == .current) }
            }
            ReminderChanges(clearDueDate: true).apply(to: reminder)
            #expect(day(reminder.startDateComponents) == "2029-12-30")
            #expect((time(reminder.startDateComponents) ?? "00:00") == (startTimed ? "09:00" : "00:00"))
        }
    }

    @Test func startAfterTheNewDueDateIsMoved() {
        first.dueDateComponents = laterTimed
        first.startDateComponents = timed
        ReminderChanges(dueDate: earlier).apply(to: first)
        #expect(day(first.startDateComponents) == "2029-12-30")
        #expect(time(first.startDateComponents) == nil)
    }

    @Test func clearingTheDueDateClearsAnEqualStart() {
        first.dueDateComponents = timed
        #expect(first.startDateComponents != nil)
        ReminderChanges(clearDueDate: true).apply(to: first)
        #expect(first.startDateComponents == nil && first.dueDateComponents == nil)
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

    private func complete(
        _ target: ReminderTarget, occurrence: String? = nil, complete: Bool = true, dryRun: Bool = false
    ) -> (output: [String], errors: [String]) {
        var output: [String] = []
        var errors: [String] = []
        let reminders = Reminders(store: store, warn: { errors.append($0) }, output: { output.append($0) })
        do {
            try reminders.setComplete(complete, target: target, occurrence: occurrence, dryRun: dryRun)
            #expect(errors.isEmpty)
        } catch {
            #expect(error as? ExitCode == .failure && !errors.isEmpty)
        }
        return (output, errors)
    }

    @Test(arguments: [nil, "2030-01-02"], [true, false])
    func repeatingIDNeedsTheCurrentOccurrence(wrong: String?, dryRun: Bool) throws {
        ReminderChanges(dueDate: dateOnly, recurrence: Recurrence(.daily)).apply(to: first)
        let refused = try complete(byID(first), occurrence: wrong, dryRun: dryRun)
        #expect(refused.errors.count == 1 && refused.errors[0].contains("now due on 2030-01-03"))
        #expect(refused.output.isEmpty && !first.isCompleted && store.saved.isEmpty)

        let done = try complete(byID(first), occurrence: "2030-01-03", dryRun: dryRun)
        #expect(done.output.count == 1 && done.output[0].contains("the series moved") == !dryRun)
        #expect(store.saved.count == (dryRun ? 0 : 1))
    }

    @Test func retriedOccurrenceIsRefusedOnceTheSeriesMoved() throws {
        ReminderChanges(dueDate: dateOnly, recurrence: Recurrence(.daily)).apply(to: first)
        _ = try complete(byID(first), occurrence: "2030-01-03")
        first.isCompleted = false
        first.dueDateComponents = laterTimed
        let retry = try complete(byID(first), occurrence: "2030-01-03")
        #expect(retry.errors.first?.contains("2030-01-05") == true)
        #expect(store.saved.count == 1 && !first.isCompleted)
    }

    @Test func occurrenceIsOptionalWithoutARuleOrByTitle() throws {
        #expect(try complete(byID(second)).output == ["Completed 'Water garden'"])
        ReminderChanges(dueDate: dateOnly, recurrence: Recurrence(.daily)).apply(to: first)
        #expect(try complete(lookup("0"), occurrence: "2030-01-02").errors.count == 1)
        #expect(try complete(lookup("0")).output == ["Completed 'Water plants', the series moved to its next date"])
    }

    @Test func dryRunNamesTheAction() throws {
        #expect(try complete(byID(first), dryRun: true).output == ["Would complete 'Water plants'"])
        first.isCompleted = true
        #expect(try complete(byID(first), complete: false, dryRun: true).output == ["Would uncomplete 'Water plants'"])
    }

    @Test func deletingARepeatingIDNeedsSeries() throws {
        ReminderChanges(dueDate: dateOnly, recurrence: Recurrence(.daily)).apply(to: first)
        for dryRun in [true, false] {
            let error = #expect(throws: RemsError.self) {
                try reminders().delete(byID(first), dryRun: dryRun, force: true)
            }
            #expect(error?.localizedDescription.contains("--series") == true)
        }
        #expect(store.removed.isEmpty)
        try reminders().delete(byID(first), series: true, force: true)
        #expect(store.removed == [first])
        try reminders().delete(lookup("0"), force: true)
        first.isCompleted = true
        try reminders().delete(byID(first), force: true)
        #expect(store.removed.count == 3)
    }

    /// The --id form, the full ID and an ID prefix.
    private func idForms(_ reminder: EKReminder) throws -> [ReminderTarget] {
        [try byID(reminder), try lookup(reminder.matchID), try lookup(String(reminder.matchID.prefix(13)))]
    }

    @Test func everyIDFormIsGuarded() throws {
        ReminderChanges(dueDate: dateOnly, recurrence: Recurrence(.daily)).apply(to: first)
        for target in try idForms(first) {
            #expect(complete(target).errors.count == 1)
            #expect(throws: RemsError.self) { try reminders().delete(target, force: true) }
        }
        #expect(store.saved.isEmpty && store.removed.isEmpty && !first.isCompleted)
        #expect(try complete(lookup(first.matchID), occurrence: "2030-01-03").errors.isEmpty)
    }

    @Test func editCannotCompleteARepeatingID() throws {
        ReminderChanges(dueDate: dateOnly, recurrence: Recurrence(.daily)).apply(to: first)
        let change = ReminderChanges(completionDate: dateOnly.date)
        for target in try idForms(first) {
            for dryRun in [true, false] {
                let error = #expect(throws: RemsError.self) {
                    try reminders().edit(target, changes: change, dryRun: dryRun)
                }
                #expect(error?.localizedDescription.contains("complete --id \(first.matchID) --occurrence") == true)
            }
        }
        #expect(store.saved.isEmpty && !first.isCompleted)

        first.isCompleted = true
        try reminders().edit(byID(first), changes: change)
        #expect(first.completionDate == dateOnly.date)
        try reminders().edit(byID(second), changes: change)
        #expect(second.isCompleted && store.saved == [first, second])
    }

    @Test func dueDateSortPutsUndatedLastAndKeepsIndexes() {
        func reminder(day: Int?) -> EKReminder {
            let reminder = EKReminder(eventStore: store.eventStore)
            reminder.dueDateComponents = day.map {
                DateComponents(calendar: .current, year: 2030, month: 1, day: $0)
            }
            return reminder
        }
        let items = [nil, 9, nil, 2].enumerated().map { (reminder(day: $0.element), $0.offset) }
        let sorted = reminders().sortedReminderTuples(
            items, reminder: { $0.0 }, sort: .dueDate, order: .ascending, now: Date())
        #expect(sorted.map(\.1) == [3, 1, 0, 2])
    }

    @Test func plainShowsTitlesAndNotesOnlyWhenAsked() {
        let reminder = EKReminder(eventStore: store.eventStore)
        reminder.title = "Milk"
        reminder.dueDateComponents = DateComponents(year: 2030, month: 1, day: 2)
        reminder.priority = 1
        reminder.notes = "From the shop\n\n  \nhttps://example.com"
        #expect(format(reminder, width: nil) == "Milk")
        #expect(format(reminder, at: 0, width: nil) == "0: Milk")
        #expect(format(reminder, showNotes: true, width: 12)
            == "Milk\n    From the shop\n    https://example.com")
        #expect(!makeTable(reminders: [(reminder, nil, nil)], includeList: true).contains("shop"))
        #expect(makeTable(reminders: [(reminder, nil, nil)], includeList: true, showNotes: true).contains("Milk ["))
    }

    @Test func reminderWithoutAListIsShown() throws {
        let orphan = EKReminder(eventStore: store.eventStore)
        orphan.title = "Orphan"
        store.reminders = [orphan]
        for format in [OutputFormat.plain, .table, .tsv] {
            try reminders().showAllReminders(
                dueOn: nil, includeOverdue: false, displayOptions: .all, outputFormat: format)
            try reminders().showListItems(
                withName: "Home", dueOn: nil, includeOverdue: false, displayOptions: .all, outputFormat: format,
                sort: .none, sortOrder: .ascending)
        }
        #expect(makeTable(reminders: [(orphan, nil, nil)], includeList: true).contains("Orphan"))
        let object = try json(orphan)
        #expect(object["list"] is NSNull && object["title"] as? String == "Orphan")
    }

    @Test func emptyListsAreKeptWhenAReminderHasNoList() {
        store.reminders = [EKReminder(eventStore: store.eventStore)]
        #expect(throws: RemsError.self) { try reminders().purgeLists(force: true) }
    }

    @Test func missingAnswerTimesOut() throws {
        #expect(throws: RemsError.timedOut) {
            try waitForAnswer(timeout: .milliseconds(20)) { (_: @escaping (Int) -> Void) in }
        }
        #expect(try waitForAnswer { $0(1) } == 1)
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
