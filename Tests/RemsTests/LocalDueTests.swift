import Foundation
@testable import RemsLibrary
import Testing

struct LocalDueTests {
    private let utc = TimeZone(secondsFromGMT: 0)!
    private let ahead = TimeZone(secondsFromGMT: 5 * 3_600)!

    @Test func timedDueIsConvertedToLocalTime() throws {
        let due = try #require(LocalDue(
            DateComponents(timeZone: utc, year: 2030, month: 1, day: 31, hour: 21, minute: 5), timeZone: ahead))
        #expect(due.day == "2030-02-01")
        #expect(due.time == "02:05")
    }

    @Test func allDayDueKeepsItsDay() throws {
        for zone in [utc, ahead] {
            let due = try #require(LocalDue(
                DateComponents(timeZone: ahead, year: 2030, month: 1, day: 2), timeZone: zone))
            #expect(due.day == "2030-01-02")
            #expect(due.time == nil)
        }
    }

    @Test func midnightIsNotAllDay() {
        let due = LocalDue(DateComponents(year: 2030, month: 1, day: 2, hour: 0), timeZone: utc)
        #expect(due?.time == "00:00")
    }

    @Test func missingDue() {
        #expect(LocalDue(nil) == nil)
        #expect(LocalDue(DateComponents(hour: 9)) == nil)
    }
}
