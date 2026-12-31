import Foundation

/// A day of the week, Monday first, matching the order the Declare form shows.
public enum Weekday: Int, CaseIterable, Codable, Sendable {
    case monday = 1, tuesday, wednesday, thursday, friday, saturday, sunday

    /// `Calendar`'s `weekday` counts Sunday as 1; this maps one to the other.
    public init?(calendarWeekday: Int) {
        switch calendarWeekday {
        case 1: self = .sunday
        case 2...7: self.init(rawValue: calendarWeekday - 1)
        default: return nil
        }
    }

    public var calendarWeekday: Int { self == .sunday ? 1 : rawValue + 1 }

    public var name: String {
        switch self {
        case .monday: return "Monday"
        case .tuesday: return "Tuesday"
        case .wednesday: return "Wednesday"
        case .thursday: return "Thursday"
        case .friday: return "Friday"
        case .saturday: return "Saturday"
        case .sunday: return "Sunday"
        }
    }

    public var initial: String { String(name.prefix(1)) }

    public var short: String { String(name.prefix(3)) }
}

public extension Set where Element == Weekday {

    /// The days as someone would say them, not as seven letters to read off.
    ///
    /// One reading, used by the form's heading and by the row for an activity
    /// that does not run today — if the two phrased it differently the same
    /// schedule would appear to say two things.
    var said: String {
        if isEmpty { return "No days" }
        if count == Weekday.allCases.count { return "Every day" }
        if self == [.monday, .tuesday, .wednesday, .thursday, .friday] { return "Weekdays" }
        if self == [.saturday, .sunday] { return "Weekends" }

        // Named while they still fit a row; counted once they do not.
        guard count <= 4 else { return "\(count) days a week" }
        return sorted { $0.rawValue < $1.rawValue }
            .map(\.short)
            .joined(separator: " ")
    }
}

/// A time on the clock, held as minutes from midnight.
///
/// The day is a circle: a session may start at 11pm and end at half past
/// midnight, which is an ordinary thing to want from a reading session.
public struct TimeOfDay: Hashable, Comparable, Codable, Sendable {
    public static let minutesInDay = 1440

    public let minutes: Int

    public init(minutes: Int) {
        self.minutes = ((minutes % Self.minutesInDay) + Self.minutesInDay) % Self.minutesInDay
    }

    public init(hour: Int, minute: Int) {
        self.init(minutes: hour * 60 + minute)
    }

    public var hour: Int { minutes / 60 }
    public var minute: Int { minutes % 60 }

    public static func < (a: TimeOfDay, b: TimeOfDay) -> Bool { a.minutes < b.minutes }

    /// Minutes from here forward to `other`, wrapping past midnight.
    public func forward(to other: TimeOfDay) -> Int {
        let raw = other.minutes - minutes
        return raw >= 0 ? raw : raw + Self.minutesInDay
    }

    public func adding(minutes delta: Int) -> TimeOfDay {
        TimeOfDay(minutes: minutes + delta)
    }

    /// 12-hour with AM or PM, which is what every surface shows.
    public var spoken: String {
        let suffix = hour < 12 ? "AM" : "PM"
        var shown = hour % 12
        if shown == 0 { shown = 12 }
        return String(format: "%d:%02d %@", shown, minute, suffix)
    }
}

/// Something the person means to do, with everything the app knows about it.
///
/// Nothing here is inferred. Every field was typed by the person, which is the
/// whole design: the app reminds, enforces and records, and predicts nothing.
public struct Activity: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var name: String
    public var start: TimeOfDay
    public var end: TimeOfDay
    public var days: Set<Weekday>

    /// Minutes before the start to say something. Zero means say nothing, and
    /// the first the person knows of it is the shield.
    public var leadMinutes: Int

    /// Bundle identifiers of the apps held back while it runs. Empty is legal:
    /// a reminder with no shielding is still a reminder.
    public var shieldedApps: [String]

    public init(
        id: UUID = UUID(),
        name: String,
        start: TimeOfDay,
        end: TimeOfDay,
        days: Set<Weekday>,
        leadMinutes: Int = 30,
        shieldedApps: [String] = []
    ) {
        self.id = id
        self.name = name
        self.start = start
        self.end = end
        self.days = days
        self.leadMinutes = leadMinutes
        self.shieldedApps = shieldedApps
    }

    /// How long it runs. Never zero: a session with no length is not a session.
    public var durationMinutes: Int {
        max(1, start.forward(to: end))
    }

    /// When the reminder lands. Nil where the person asked for no warning.
    public var remindsAt: TimeOfDay? {
        leadMinutes > 0 ? start.adding(minutes: -leadMinutes) : nil
    }

    public func runs(on weekday: Weekday) -> Bool {
        days.contains(weekday)
    }

    /// Whether `time` falls inside the session, wrapping past midnight.
    public func isRunning(at time: TimeOfDay) -> Bool {
        start.forward(to: time) < durationMinutes
    }

    /// How far through the session `time` is, clamped to its length.
    public func elapsed(at time: TimeOfDay) -> Int {
        min(start.forward(to: time), durationMinutes)
    }
}
