import Foundation
@testable import RemsLibrary
import Testing

struct NaturalLanguageTests {
    @Test func yesterday() throws {
        let components = try #require(DateComponents(argument: "yesterday"))
        let yesterday = try #require(Calendar.current.date(byAdding: .day, value: -1, to: Date()))

        #expect(components.hour == nil)
        let date = try #require(components.date)
        #expect(Calendar.current.isDate(date, inSameDayAs: yesterday))
    }

    @Test func todayString() throws {
        let components = try #require(DateComponents(argument: "today"))

        #expect(components.hour == nil)
        let date = try #require(components.date)
        #expect(Calendar.current.isDateInToday(date))
    }

    @Test func todayNoon() throws {
        let components = try #require(DateComponents(argument: "12:00"))

        #expect(components.hour == 12)
        #expect(components.minute == 0)
        let date = try #require(components.date)
        #expect(Calendar.current.isDateInToday(date))
    }

    @Test func tonight() throws {
        let components = try #require(DateComponents(argument: "tonight"))

        #expect(components.hour != nil)
        let date = try #require(components.date)
        #expect(Calendar.current.isDateInToday(date))
    }

    @Test func tomorrow() throws {
        let components = try #require(DateComponents(argument: "tomorrow"))
        let tomorrow = try #require(Calendar.current.date(byAdding: .day, value: 1, to: Date()))

        #expect(components.hour == nil)
        let date = try #require(components.date)
        #expect(Calendar.current.isDate(date, inSameDayAs: tomorrow))
    }

    @Test func tomorrowAtTime() throws {
        let components = try #require(DateComponents(argument: "tomorrow 9pm"))
        let tomorrow = try #require(Calendar.current.date(byAdding: .day, value: 1, to: Date()))

        #expect(components.hour == 21)
        #expect(components.minute == 0)
        let date = try #require(components.date)
        #expect(Calendar.current.isDate(date, inSameDayAs: tomorrow))
    }

    @Test func relativeDayCount() throws {
        let components = try #require(DateComponents(argument: "in 2 days"))
        let twoDays = try #require(Calendar.current.date(byAdding: .day, value: 2, to: Date()))

        #expect(components.hour == nil)
        let date = try #require(components.date)
        #expect(Calendar.current.isDate(date, inSameDayAs: twoDays))
    }

    @Test func nextSaturday() throws {
        let components = try #require(DateComponents(argument: "next saturday"))
        let date = try #require(Calendar.current.date(from: components))

        #expect(Calendar.current.isDateInWeekend(date))
    }

    // FB8921206
    @Test func nextWeekend() throws {
        // TODO: This should be inverted but DataDetector doesn't support it right now
        #expect(DateComponents(argument: "next weekend") == nil)
    }

    @Test func specificDays() throws {
        #expect(DateComponents(argument: "next monday") != nil)
        #expect(DateComponents(argument: "on monday at 9pm") != nil)
    }

    @Test(arguments: [
        ("2030-01-02", [2030, 1, 2]),
        (" 2030-1-2 ", [2030, 1, 2]),
        ("01/02/2030", [2030, 1, 2]),
        ("on 01/02/2030", [2030, 1, 2]),
        ("02-01-2030", [2030, 1, 2]),
        ("02-01-30", [2030, 1, 2]),
        ("2028-02-29", [2028, 2, 29]),
        ("2030-01-02 09:05", [2030, 1, 2, 9, 5]),
        ("2030-01-02T09:05:07", [2030, 1, 2, 9, 5]),
        ("2030-01-02 9pm", [2030, 1, 2, 21, 0]),
        ("2030-01-02 12:30 am", [2030, 1, 2, 0, 30]),
        ("01/02/2030 9:05", [2030, 1, 2, 9, 5]),
    ])
    func explicitFormats(_ text: String, _ expected: [Int]) throws {
        let due = try #require(DateComponents(argument: text))
        #expect([due.year, due.month, due.day, due.hour, due.minute].compactMap { $0 } == expected)
    }

    @Test(arguments: [
        ("Jan 5 2030", [2030, 1, 5]),
        ("5 January 2030", [2030, 1, 5]),
        ("5-Jan-2030", [2030, 1, 5]),
        ("Jan 5 2030 10:00", [2030, 1, 5, 10, 0]),
        ("Jan 5th, 2030 at 9:30 PM", [2030, 1, 5, 21, 30]),
        ("Jan 5 2030 9pm", [2030, 1, 5, 21, 0]),
        ("5 Jan 2030 9 am", [2030, 1, 5, 9, 0]),
        ("10:00 5 January 2030", [2030, 1, 5, 10, 0]),
    ])
    func datesInWords(_ text: String, _ expected: [Int]) throws {
        let due = try #require(DateComponents(argument: text))
        #expect([due.year, due.month, due.day, due.hour, due.minute].compactMap { $0 } == expected)
    }

    @Test func relativePhrases() throws {
        let morning = try #require(DateComponents(argument: "tomorrow 9am"))
        #expect(morning.hour == 9)
        let friday = try #require(DateComponents(argument: "next friday")?.date)
        #expect(Calendar.current.component(.weekday, from: friday) == 6)
        let expected = try #require(Calendar.current.date(byAdding: .day, value: 14, to: Date()))
        let weeks = try #require(DateComponents(argument: "in 2 weeks")?.date)
        #expect(Calendar.current.isDate(weeks, inSameDayAs: expected))
    }

    @Test(arguments: ["2030-01-02T09:05:00Z", "2030-01-02T09:05:00.250Z", "2030-01-02T11:05:00+02:00", "2030-01-02T04:05-0500"])
    func isoWithZone(_ text: String) throws {
        let date = try #require(DateComponents(argument: text)?.date)
        #expect(abs(date.timeIntervalSince1970 - 1_893_575_100) < 1)
    }

    @Test(arguments: [
        "2030-02-30", "2030-13-01", "2029-02-29", "2030-01-31 25:00", "2030-01-31 09:75", "2030-01-31 13pm",
        "2030-01-31 9", "2030-02-30T09:00:00Z", "2030-01-31T09:00:00Z x", "2030-01-31 blah", "13/02/2030",
        "01/02/30", "01/02", "01.02.2030", "20300230", "monday 01/02/2030", "tomorrow 25:00", "tomorrow 9am blah",
        "tomorrow foo", "", "on",
        "0030-01-31", "01/31/0030", "31-01-0030", "2030 - 02 - 30", "2030 - 02 - 20", "2030 -02-20",
        "2030\u{2013}02\u{2013}30", "2030\u{2011}02\u{2011}30", "2030\u{2212}02\u{2212}20", "01\u{2013}02\u{2013}2030",
        "2030 / 02 / 30", "01 / 02 / 2030", "01. 02. 2030", "01.02", "2030 02 30", "01 02 2030", "2030:02:30",
        "01:02:2030", "2030_02_30", "2030\u{2013}02\u{2013}30 9pm", "monday 01 \u{2013} 02", "Jan 5 2030 10:00 +0200",
    ])
    func rejectsInvalidOrPartialDates(_ text: String) {
        #expect(DateComponents(argument: text) == nil)
    }

    @Test(arguments: ["2030-01-02 09:05", "2030-01-02", "Jan 2 2030", "Jan 2 2030 09:05"])
    func componentsAreGregorianWhateverTheUserCalendar(_ text: String) throws {
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = .current
        let due = try #require(components(from: text, current: buddhist))
        #expect(due.calendar?.identifier == .gregorian)
        #expect(due.year == 2030 && due.month == 1 && due.day == 2)
    }

    @Test func ignoreRandomString() {
        #expect(DateComponents(argument: "blah tomorrow 9pm") == nil)
    }
}
