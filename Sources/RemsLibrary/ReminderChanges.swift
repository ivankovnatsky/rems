import EventKit

struct ReminderChanges {
    var title: String?
    var notes: String?
    var dueDate: DateComponents?
    var clearDueDate = false
    var priority: Priority?
    var recurrence: Recurrence?
    var clearRecurrence = false
    var completionDate: Date?

    func validate(for reminder: EKReminder) throws {
        let hasDueDate = !clearDueDate && (dueDate != nil || reminder.dueDateComponents != nil)
        if recurrence != nil && !hasDueDate {
            throw RemsError.operationFailed("A repeating reminder needs a due date, add --due-date.")
        }
    }

    /// Describes what `apply` removes without being asked to, besides the alert at the due time.
    func warnings(for reminder: EKReminder) -> [String] {
        let old = date(of: reminder.dueDateComponents)
        let count = removedAlarms(from: reminder).filter { !fires($0, at: old) }.count
        var warnings: [String] = []
        if count > 0 {
            warnings.append("Warning: removed \(count) extra alert(s) along with the due time")
        }
        if clearDueDate && !clearRecurrence && reminder.recurrenceRules?.isEmpty == false {
            warnings.append("Warning: removed the repeat rule along with the due date")
        }
        return warnings
    }

    func apply(to reminder: EKReminder) {
        if let title = title {
            reminder.title = title
        }
        if let notes = notes {
            reminder.notes = notes
        }
        if clearDueDate {
            removedAlarms(from: reminder).forEach(reminder.removeAlarm)
            setDueDate(nil, of: reminder)
            removeRecurrence(from: reminder)
        } else if let dueDate = dueDate, !isSameDue(dueDate, reminder.dueDateComponents) {
            removedAlarms(from: reminder).forEach(reminder.removeAlarm)
            setDueDate(dueDate, of: reminder)
            if let date = dueDate.date, dueDate.hour != nil,
               !(reminder.alarms ?? []).contains(where: { fires($0, at: date) }) {
                reminder.addAlarm(EKAlarm(absoluteDate: date))
            }
        }
        if let priority = priority {
            reminder.priority = Int(priority.value.rawValue)
        }
        if clearRecurrence || recurrence != nil {
            removeRecurrence(from: reminder)
        }
        if let recurrence = recurrence {
            reminder.addRecurrenceRule(recurrence.recurrenceRule)
        }
        if let completionDate = completionDate {
            reminder.completionDate = completionDate
        }
    }

    /// EventKit keeps one time zone for both dates and copies the due date to an empty start.
    /// Changing one date in place can drop that zone or shift the other date, so both are set again.
    private func setDueDate(_ dueDate: DateComponents?, of reminder: EKReminder) {
        var keptStart = startMatchesDue(of: reminder) ? nil : reminder.startDateComponents
        if let start = date(of: keptStart), let due = date(of: dueDate), start > due {
            keptStart = nil
        }
        reminder.dueDateComponents = nil
        reminder.startDateComponents = nil
        reminder.dueDateComponents = dueDate
        if let start = keptStart {
            reminder.startDateComponents = self.start(start, besideDue: dueDate)
        }
    }

    /// The same start in the due date's time zone. An all-day start would make a timed due date all-day.
    private func start(_ start: DateComponents, besideDue due: DateComponents?) -> DateComponents {
        var calendar = Calendar.forEventKit()
        calendar.timeZone = due?.timeZone ?? calendar.timeZone
        if start.hour != nil {
            guard let date = date(of: start) else { return start }
            return calendar.dateComponents(
                [.calendar, .timeZone, .year, .month, .day, .hour, .minute, .second], from: date)
        }
        guard due?.hour != nil else { return start }
        return DateComponents(
            calendar: calendar, timeZone: calendar.timeZone,
            year: start.year, month: start.month, day: start.day, hour: 0, minute: 0)
    }

    private func startMatchesDue(of reminder: EKReminder) -> Bool {
        guard let start = reminder.startDateComponents, let due = reminder.dueDateComponents else { return false }
        if (start.hour == nil) != (due.hour == nil) { return LocalDue(start)?.day == LocalDue(due)?.day }
        return isSameDue(start, due)
    }

    private func removedAlarms(from reminder: EKReminder) -> [EKAlarm] {
        let timeAlarms = (reminder.alarms ?? []).filter { !isLocationAlarm($0) }
        if clearDueDate { return timeAlarms }

        let old = reminder.dueDateComponents
        guard let dueDate = dueDate, let old = old, !isSameDue(dueDate, old) else { return [] }
        // A relative alert would count from midnight once the date is all-day.
        let becomesAllDay = old.hour != nil && dueDate.hour == nil
        return timeAlarms.filter {
            $0.absoluteDate == nil ? becomesAllDay : old.hour != nil && fires($0, at: date(of: old))
        }
    }

    private func isLocationAlarm(_ alarm: EKAlarm) -> Bool {
        alarm.structuredLocation != nil || alarm.proximity != .none
    }

    private func fires(_ alarm: EKAlarm, at due: Date?) -> Bool {
        guard let due = due, !isLocationAlarm(alarm) else { return false }
        guard let absolute = alarm.absoluteDate else { return alarm.relativeOffset == 0 }
        return abs(absolute.timeIntervalSince(due)) < 1
    }

    private func date(of components: DateComponents?) -> Date? {
        components.flatMap { $0.date ?? Calendar.forEventKit().date(from: $0) }
    }

    private func isSameDue(_ new: DateComponents, _ old: DateComponents?) -> Bool {
        guard let old = old, (new.hour == nil) == (old.hour == nil) else { return false }
        if new.hour == nil { return LocalDue(new) == LocalDue(old) }
        guard let newDate = date(of: new), let oldDate = date(of: old) else { return false }
        return abs(newDate.timeIntervalSince(oldDate)) < 1
    }

    private func removeRecurrence(from reminder: EKReminder) {
        for rule in reminder.recurrenceRules ?? [] {
            reminder.removeRecurrenceRule(rule)
        }
    }
}
