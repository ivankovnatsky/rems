import Foundation

struct LocalDue: Equatable {
    let day: String
    let time: String?

    init?(_ components: DateComponents?, timeZone: TimeZone = .current) {
        guard let components = components, components.year != nil,
              components.month != nil, components.day != nil
        else {
            return nil
        }

        var source = components.calendar ?? Calendar(identifier: .gregorian)
        let isTimed = components.hour != nil
        // An all-day date is the same day in every time zone.
        source.timeZone = isTimed ? components.timeZone ?? timeZone : timeZone
        guard let date = source.date(from: DateComponents(
            era: components.era, year: components.year, month: components.month, day: components.day,
            hour: components.hour, minute: components.minute))
        else {
            return nil
        }

        var local = Calendar(identifier: .gregorian)
        local.timeZone = timeZone
        let parts = local.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        self.day = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        self.time = isTimed ? String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0) : nil
    }
}
