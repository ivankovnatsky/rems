import ArgumentParser
import Foundation

extension Calendar {
    /// EventKit only takes Gregorian components, whatever calendar the user has set.
    static func forEventKit(_ current: Calendar = .current) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = current.timeZone
        return calendar
    }
}

private let allComponents: Set<Calendar.Component> = [
    .era, .year, .yearForWeekOfYear, .quarter, .month,
    .weekOfYear, .weekOfMonth, .weekday, .weekdayOrdinal, .day,
    .hour, .minute, .second, .nanosecond,
    .calendar, .timeZone
]
let timeComponents: Set<Calendar.Component> = [
    .hour, .minute, .second, .nanosecond,
]

func calendarComponents(except removedComponents: Set<Calendar.Component> = []) -> Set<Calendar.Component> {
    return allComponents.subtracting(removedComponents)
}

private func firstMatch(_ pattern: String, in string: String) -> [String?]? {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
        fatalError("error: invalid pattern \(pattern)")
    }
    return regex.firstMatch(in: string, range: NSRange(string.startIndex..., in: string)).map { match in
        (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: string).map { String(string[$0]) } }
    }
}

/// yyyy-MM-dd, MM/dd/yyyy, dd-MM-yyyy or dd-MM-yy, each optionally with a time,
/// which may be 24-hour or am/pm and may end with an ISO 8601 zone.
private func parseExplicitFormat(_ string: String, calendar: Calendar) -> DateComponents? {
    let datePatterns: [(pattern: String, year: Int, month: Int, day: Int)] = [
        (#"([1-9][0-9]{3})-([0-9]{1,2})-([0-9]{1,2})"#, 1, 2, 3),
        (#"([0-9]{1,2})/([0-9]{1,2})/([1-9][0-9]{3})"#, 3, 1, 2),
        (#"([0-9]{1,2})-([0-9]{1,2})-([1-9][0-9]{3}|[0-9]{2})"#, 3, 2, 1),
    ]
    let time = #"(?:(?:T|\s+)([0-9]{1,2})(?::([0-9]{2})(?::([0-9]{2})(?:\.[0-9]+)?)?)?\s*(am|pm)?(Z|[+-][0-9]{2}:?[0-9]{2})?)?"#

    for format in datePatterns {
        guard let groups = firstMatch("^\(format.pattern)\(time)$", in: string) else { continue }
        func number(_ group: Int) -> Int? { groups[group].flatMap { Int($0) } }

        var inputCalendar = calendar
        var parts = DateComponents(year: number(format.year), month: number(format.month), day: number(format.day))
        if let year = parts.year, year < 100 { parts.year = 2000 + year }

        let hasTime = groups[4] != nil
        if var hour = number(4) {
            if let half = groups[7]?.lowercased() {
                guard (1...12).contains(hour) else { return nil }
                hour = hour % 12 + (half == "pm" ? 12 : 0)
            } else if groups[5] == nil {
                return nil
            }
            parts.hour = hour
            parts.minute = number(5) ?? 0
            parts.second = number(6) ?? 0
        }
        if let zone = groups[8] {
            guard let timeZone = parseZone(zone) else { return nil }
            inputCalendar.timeZone = timeZone
        }

        // Calendar rolls impossible dates over, such as February 30 into March.
        guard parts.isValidDate(in: inputCalendar), let date = inputCalendar.date(from: parts) else { return nil }
        return calendar.dateComponents(
            hasTime ? calendarComponents() : calendarComponents(except: timeComponents), from: date)
    }
    return nil
}

private func parseZone(_ zone: String) -> TimeZone? {
    if zone.uppercased() == "Z" { return TimeZone(secondsFromGMT: 0) }
    let digits = zone.filter { $0.isNumber }
    guard let hours = Int(digits.prefix(2)), let minutes = Int(digits.suffix(2)), minutes < 60 else { return nil }
    let seconds = (hours * 60 + minutes) * 60
    return TimeZone(secondsFromGMT: zone.hasPrefix("-") ? -seconds : seconds)
}

/// The detector reads numeric dates by locale and rolls impossible ones over, so it gets none.
/// Numbers without a word between them pass only as a clock time, or before a year, a time or a word.
private func containsNumericDate(_ string: String) -> Bool {
    let allowed = #":\d{2}(?!\d)|,?\s+(?:\d{4}(?!\d)|\d{1,2}(?::|\s*\p{L}))"#
    return firstMatch(#"\d(?!\#(allowed))[^\p{L}\d]+\d|\d{3}:|\d{5}"#, in: string) != nil
}

func components(from argument: String, current: Calendar = .current) -> DateComponents? {
    let calendar = Calendar.forEventKit(current)
    var string = argument.trimmingCharacters(in: .whitespacesAndNewlines)
    // The detector leaves a leading "on" out of its match.
    if let rest = firstMatch(#"^on\s+(.+)$"#, in: string)?[1] {
        string = rest
    }
    if let explicit = parseExplicitFormat(string, calendar: calendar) {
        return explicit
    }
    guard !containsNumericDate(string) else { return nil }

    guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else {
        fatalError("error: failed to create NSDataDetector")
    }

    let range = NSRange(string.startIndex..<string.endIndex, in: string)
    let matches = detector.matches(in: string, options: .anchored, range: range)
    guard matches.count == 1, let match = matches.first, match.range == range, let date = match.date else {
        return nil
    }

    var includeTime = true
    if match.responds(to: NSSelectorFromString("timeIsSignificant")) {
        includeTime = match.value(forKey: "timeIsSignificant") as? Bool ?? true
    } else {
        Console.printError("warning: timeIsSignificant is not available, please report this to ivankovnatsky/rems")
    }

    if includeTime {
        return calendar.dateComponents(in: match.timeZone ?? .current, from: date)
    }
    return calendar.dateComponents(calendarComponents(except: timeComponents), from: date)
}

extension DateComponents: @retroactive ExpressibleByArgument {
      public init?(argument: String) {
          if let components = components(from: argument) {
              self = components
          } else {
              return nil
          }
      }
}
