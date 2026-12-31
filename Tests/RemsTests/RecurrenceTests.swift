import EventKit
@testable import RemsLibrary
import Testing

struct RecurrenceTests {
    @Test(arguments: [
        ("daily", Recurrence(.daily)),
        ("weekdays", Recurrence(.weekly, weekdays: [.monday, .tuesday, .wednesday, .thursday, .friday])),
        ("weekends", Recurrence(.weekly, weekdays: [.saturday, .sunday])),
        ("weekly", Recurrence(.weekly)),
        ("biweekly", Recurrence(.weekly, interval: 2)),
        ("monthly", Recurrence(.monthly)),
        ("every-3-months", Recurrence(.monthly, interval: 3)),
        ("every-6-months", Recurrence(.monthly, interval: 6)),
        ("yearly", Recurrence(.yearly)),
        ("every day", Recurrence(.daily)),
        ("every 3 days", Recurrence(.daily, interval: 3)),
        ("every other week", Recurrence(.weekly, interval: 2)),
        ("every 2 years", Recurrence(.yearly, interval: 2)),
        ("Every 2 weeks on Sunday", Recurrence(.weekly, interval: 2, weekdays: [.sunday])),
        ("every week on fri, mon and mon", Recurrence(.weekly, weekdays: [.monday, .friday])),
        ("every monday", Recurrence(.weekly, weekdays: [.monday])),
        ("weekly on tuesday", Recurrence(.weekly, weekdays: [.tuesday])),
    ])
    func parses(_ text: String, _ expected: Recurrence) {
        #expect(Recurrence(argument: text) == expected)
    }

    @Test(arguments: [
        "", "every", "every 0 days", "every -1 days", "every 1.5 weeks", "every 1000 days",
        "every 2 weeks on", "every 2 weeks on the 5th", "every 2 weeks on and", "every 2 fortnights",
        "every month on sunday", "every 2 days on monday", "every second sunday", "every monday on friday",
        "every 2 weeks until friday", "every 2 weeks on sunday at 9am", "2 weeks", "hourly",
    ])
    func rejects(_ text: String) {
        #expect(Recurrence(argument: text) == nil)
    }

    @Test(arguments: [
        ("daily", "daily"),
        ("biweekly", "every 2 weeks"),
        ("weekends", "every Sat, Sun"),
        ("every 2 weeks on sunday", "every 2 weeks on Sun"),
        ("every 3 weeks on mon, wed", "every 3 weeks on Mon, Wed"),
        ("every-3-months", "every 3 months"),
    ])
    func humanTextRoundTrips(_ input: String, _ text: String) throws {
        let recurrence = try #require(Recurrence(argument: input))
        #expect(formatRecurrence(recurrence.recurrenceRule) == text)
        #expect(Recurrence(argument: text) == recurrence)
    }

    @Test func monthlyWeekdayText() {
        let rule = EKRecurrenceRule(
            recurrenceWith: .monthly, interval: 1,
            daysOfTheWeek: [EKRecurrenceDayOfWeek(.sunday, weekNumber: 2)], daysOfTheMonth: nil,
            monthsOfTheYear: nil, weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: nil, end: nil)
        #expect(formatRecurrence(rule) == "monthly on 2nd Sun")
    }
}
