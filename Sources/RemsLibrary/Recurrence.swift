import ArgumentParser
import EventKit

public struct Recurrence: ExpressibleByArgument, Equatable {
    let frequency: EKRecurrenceFrequency
    let interval: Int
    let weekdays: [EKWeekday]

    init(_ frequency: EKRecurrenceFrequency, interval: Int = 1, weekdays: [EKWeekday] = []) {
        self.frequency = frequency
        self.interval = interval
        self.weekdays = weekdays
    }

    private static let workingDays: [EKWeekday] = [.monday, .tuesday, .wednesday, .thursday, .friday]
    private static let weekendDays: [EKWeekday] = [.saturday, .sunday]
    private static let allDays = workingDays + weekendDays

    private static let presets: [(name: String, value: Recurrence)] = [
        ("daily", Recurrence(.daily)),
        ("weekdays", Recurrence(.weekly, weekdays: workingDays)),
        ("weekends", Recurrence(.weekly, weekdays: weekendDays)),
        ("weekly", Recurrence(.weekly)),
        ("biweekly", Recurrence(.weekly, interval: 2)),
        ("monthly", Recurrence(.monthly)),
        ("every-3-months", Recurrence(.monthly, interval: 3)),
        ("every-6-months", Recurrence(.monthly, interval: 6)),
        ("yearly", Recurrence(.yearly)),
    ]

    static let argumentHelp = ArgumentHelp(
        "The repeat rule: \(presets.map { $0.name }.joined(separator: ", ")), "
            + "or a phrase like \"every 3 days\", \"every monday, friday\" or \"every 2 weeks on sunday\"")

    /// Accepts a preset, `every [N|other] <unit>`, or `every <weekdays>`.
    /// Weekly rules may end with `on <weekdays>`. Anything else is rejected.
    public init?(argument: String) {
        let words = argument.lowercased()
            .replacingOccurrences(of: ",", with: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        let onIndex = words.firstIndex(of: "on")
        let head = Array(words[..<(onIndex ?? words.endIndex)])

        guard let base = Self.parseHead(head) else { return nil }
        guard let onIndex = onIndex else {
            self = base
            return
        }

        guard base.frequency == .weekly, base.weekdays.isEmpty,
              let days = Self.parseWeekdays(Array(words[(onIndex + 1)...]))
        else {
            return nil
        }
        self.init(.weekly, interval: base.interval, weekdays: days)
    }

    private static func parseHead(_ words: [String]) -> Recurrence? {
        if words.count == 1 {
            return presets.first { $0.name == words[0] }?.value
        }
        guard words.first == "every" else { return nil }

        let rest = Array(words.dropFirst())
        if rest.count == 1, let frequency = parseUnit(rest[0]) {
            return Recurrence(frequency)
        }
        if rest.count == 2, let frequency = parseUnit(rest[1]),
           let interval = rest[0] == "other" ? 2 : Int(rest[0]), (1...999).contains(interval) {
            return Recurrence(frequency, interval: interval)
        }
        return parseWeekdays(rest).map { Recurrence(.weekly, weekdays: $0) }
    }

    private static func parseUnit(_ word: String) -> EKRecurrenceFrequency? {
        switch word {
        case "day", "days": return .daily
        case "week", "weeks": return .weekly
        case "month", "months": return .monthly
        case "year", "years": return .yearly
        default: return nil
        }
    }

    private static func parseWeekdays(_ words: [String]) -> [EKWeekday]? {
        var days = Set<EKWeekday>()
        for word in words where word != "and" {
            switch word {
            case "weekday", "weekdays": days.formUnion(workingDays)
            case "weekend", "weekends": days.formUnion(weekendDays)
            case "monday", "mondays", "mon": days.insert(.monday)
            case "tuesday", "tuesdays", "tue": days.insert(.tuesday)
            case "wednesday", "wednesdays", "wed": days.insert(.wednesday)
            case "thursday", "thursdays", "thu": days.insert(.thursday)
            case "friday", "fridays", "fri": days.insert(.friday)
            case "saturday", "saturdays", "sat": days.insert(.saturday)
            case "sunday", "sundays", "sun": days.insert(.sunday)
            default: return nil
            }
        }
        return days.isEmpty ? nil : allDays.filter(days.contains)
    }

    var recurrenceRule: EKRecurrenceRule {
        guard !weekdays.isEmpty else {
            return EKRecurrenceRule(recurrenceWith: frequency, interval: interval, end: nil)
        }
        return EKRecurrenceRule(
            recurrenceWith: frequency, interval: interval,
            daysOfTheWeek: weekdays.map { EKRecurrenceDayOfWeek($0) }, daysOfTheMonth: nil,
            monthsOfTheYear: nil, weeksOfTheYear: nil,
            daysOfTheYear: nil, setPositions: nil, end: nil)
    }
}

func formatRecurrence(_ rule: EKRecurrenceRule) -> String {
    let name: String
    let unit: String
    switch rule.frequency {
    case .daily: (name, unit) = ("daily", "days")
    case .weekly: (name, unit) = ("weekly", "weeks")
    case .monthly: (name, unit) = ("monthly", "months")
    case .yearly: (name, unit) = ("yearly", "years")
    @unknown default: (name, unit) = ("unknown", "units")
    }
    let base = rule.interval == 1 ? name : "every \(rule.interval) \(unit)"

    guard let days = rule.daysOfTheWeek, !days.isEmpty else { return base }
    let dayNames = days.map(formatDay).joined(separator: ", ")
    if rule.frequency == .weekly && rule.interval == 1 {
        return "every \(dayNames)"
    }
    return "\(base) on \(dayNames)"
}

private func formatDay(_ day: EKRecurrenceDayOfWeek) -> String {
    let name: String
    switch day.dayOfTheWeek {
    case .monday: name = "Mon"
    case .tuesday: name = "Tue"
    case .wednesday: name = "Wed"
    case .thursday: name = "Thu"
    case .friday: name = "Fri"
    case .saturday: name = "Sat"
    case .sunday: name = "Sun"
    @unknown default: name = "?"
    }
    switch day.weekNumber {
    case 0: return name
    case -1: return "last \(name)"
    case 1: return "1st \(name)"
    case 2: return "2nd \(name)"
    case 3: return "3rd \(name)"
    default: return "\(day.weekNumber)th \(name)"
    }
}
