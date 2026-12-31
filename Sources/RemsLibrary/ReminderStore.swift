import EventKit

/// The EventKit calls `Reminders` depends on, so tests can run without the real store.
protocol ReminderStore: AnyObject {
    var eventStore: EKEventStore { get }
    var defaultList: EKCalendar? { get }
    func lists() -> [EKCalendar]
    /// Returns nil when the fetch fails.
    func fetchReminders(in lists: [EKCalendar]) -> [EKReminder]?
    func save(_ reminder: EKReminder) throws
    func remove(_ reminder: EKReminder) throws
    func saveList(_ list: EKCalendar) throws
    func removeList(_ list: EKCalendar) throws
}

extension EKEventStore: ReminderStore {
    var eventStore: EKEventStore { self }

    var defaultList: EKCalendar? { self.defaultCalendarForNewReminders() }

    func lists() -> [EKCalendar] {
        self.calendars(for: .reminder)
    }

    func fetchReminders(in lists: [EKCalendar]) -> [EKReminder]? {
        let semaphore = DispatchSemaphore(value: 0)
        var result: [EKReminder]?
        self.fetchReminders(matching: self.predicateForReminders(in: lists)) { reminders in
            result = reminders
            semaphore.signal()
        }
        semaphore.wait()
        return result
    }

    func save(_ reminder: EKReminder) throws {
        try self.save(reminder, commit: true)
    }

    func remove(_ reminder: EKReminder) throws {
        try self.remove(reminder, commit: true)
    }

    func saveList(_ list: EKCalendar) throws {
        try self.saveCalendar(list, commit: true)
    }

    func removeList(_ list: EKCalendar) throws {
        try self.removeCalendar(list, commit: true)
    }
}
