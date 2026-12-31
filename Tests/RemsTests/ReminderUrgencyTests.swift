import EventKit
import Foundation
@testable import RemsLibrary
import Testing

struct ReminderUrgencyTests {
    @Test func overdueHighPriorityBeatsFutureLowPriority() throws {
        let now = try #require(ISO8601DateFormatter().date(from: "2026-04-12T12:00:00Z"))

        let overdue = ReminderUrgency(
            dueDate: now.addingTimeInterval(-86_400),
            priority: .high,
            creationDate: now.addingTimeInterval(-7 * 86_400),
            now: now
        )

        let future = ReminderUrgency(
            dueDate: now.addingTimeInterval(7 * 86_400),
            priority: .low,
            creationDate: now.addingTimeInterval(-7 * 86_400),
            now: now
        )

        #expect(overdue.score > future.score)
    }

    @Test func higherPriorityRaisesUrgencyForUndatedReminder() throws {
        let now = try #require(ISO8601DateFormatter().date(from: "2026-04-12T12:00:00Z"))

        let low = ReminderUrgency(priority: .low, creationDate: now, now: now)
        let high = ReminderUrgency(priority: .high, creationDate: now, now: now)

        #expect(high.score > low.score)
    }

    @Test func allDayReminderStaysDueTodayUntilEndOfDay() throws {
        let calendar = Calendar.current
        let startOfDay = try #require(
            calendar.date(from: DateComponents(year: 2026, month: 4, day: 14)))
        let midday = startOfDay.addingTimeInterval(12 * 3_600)
        let almostMidnight = startOfDay.addingTimeInterval(86_400 - 60)
        let nextDay = startOfDay.addingTimeInterval(86_400 + 60)

        let middayScore = ReminderUrgency(
            dueDate: startOfDay, isAllDay: true, priority: .none, now: midday
        ).score
        let lateScore = ReminderUrgency(
            dueDate: startOfDay, isAllDay: true, priority: .none, now: almostMidnight
        ).score
        let overdueScore = ReminderUrgency(
            dueDate: startOfDay, isAllDay: true, priority: .none, now: nextDay
        ).score

        // Still in the "due today" band for the whole day
        #expect(middayScore >= 9.0)
        #expect(middayScore < 11.0)
        #expect(lateScore >= 9.0)
        #expect(lateScore < 11.0)
        // Only after the day ends does it tip into overdue
        #expect(overdueScore > lateScore)
    }

    @Test func completedReminderGetsHeavyPenalty() throws {
        let now = try #require(ISO8601DateFormatter().date(from: "2026-04-12T12:00:00Z"))

        let pending = ReminderUrgency(
            dueDate: now.addingTimeInterval(3_600),
            priority: .medium,
            creationDate: now.addingTimeInterval(-86_400),
            isCompleted: false,
            now: now
        )

        let completed = ReminderUrgency(
            dueDate: now.addingTimeInterval(3_600),
            priority: .medium,
            creationDate: now.addingTimeInterval(-86_400),
            isCompleted: true,
            now: now
        )

        #expect(completed.score < pending.score)
    }
}
