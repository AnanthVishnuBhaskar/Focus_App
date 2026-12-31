import Foundation

/// A day's worth of activities, and the rules about what may sit beside what.
///
/// The rules here are not house style. Screen Time drops the earlier of two
/// overlapping schedules without saying so, and delivers events early when one
/// schedule ends as another begins, so a collision has to be refused when it is
/// typed rather than discovered on the phone a week later.
public struct Schedule: Codable, Sendable {

    /// `DeviceActivityCenter` monitors at most twenty activities for an app and
    /// its extensions, and `startMonitoring` throws past that. A repeating
    /// daily schedule counts as one.
    public static let maxActivities = 20

    /// Back-to-back schedules misbehave, so sessions are kept apart.
    public static let minimumGapMinutes = 5

    /// Four hours. Longer than this is not a session, it is a day.
    public static let maxDurationMinutes = 240

    public private(set) var activities: [Activity]

    public init(activities: [Activity] = []) {
        self.activities = activities
    }

    // MARK: - What can go wrong

    public enum Problem: Equatable, Sendable {
        case noDays
        case endsBeforeItStarts
        case tooLong(minutes: Int)
        case collides(with: String, start: TimeOfDay, end: TimeOfDay)
        case full(limit: Int)

        public var said: String {
            switch self {
            case .noDays:
                return "Pick at least one day, or it will never run."
            case .endsBeforeItStarts:
                return "It has to end after it starts."
            case .tooLong(let minutes):
                let hours = minutes / 60, rest = minutes % 60
                let length = rest == 0 ? "\(hours)h" : "\(hours)h\(rest)"
                return "That is \(length). Four hours is the longest a session can run."
            case .collides(let name, let start, let end):
                return "That runs into \(name) (\(start.spoken)–\(end.spoken)). "
                     + "Leave \(Schedule.minimumGapMinutes) minutes between sessions."
            case .full(let limit):
                return "\(limit) activities is the most the phone will keep track of."
            }
        }
    }

    // MARK: - Checking

    /// Whether two spans touch anywhere on the circle of the day, once a gap is
    /// allowed either side. The shifted copies cover the pair where one of them
    /// has wrapped past midnight.
    static func touches(
        _ aStart: TimeOfDay, _ aLength: Int,
        _ bStart: TimeOfDay, _ bLength: Int,
        gap: Int
    ) -> Bool {
        let a = aStart.minutes
        let from = bStart.minutes - gap
        let to = bStart.minutes + bLength + gap
        for shift in [-TimeOfDay.minutesInDay, 0, TimeOfDay.minutesInDay] {
            if a < to + shift && from + shift < a + aLength { return true }
        }
        return false
    }

    /// What is wrong with putting `candidate` in this schedule, if anything.
    /// An activity already here is checked against the others, not itself.
    public func problems(with candidate: Activity) -> [Problem] {
        var found: [Problem] = []

        // An activity on no days is not a quiet activity, it is nothing: it
        // never runs, never reminds, and appears on no day of the week. The
        // form used to take one and save it without comment.
        if candidate.days.isEmpty {
            found.append(.noDays)
        }

        if candidate.start == candidate.end {
            found.append(.endsBeforeItStarts)
        }

        let length = candidate.durationMinutes
        if length > Self.maxDurationMinutes {
            found.append(.tooLong(minutes: length))
        }

        let isNew = !activities.contains { $0.id == candidate.id }
        if isNew && activities.count >= Self.maxActivities {
            found.append(.full(limit: Self.maxActivities))
        }

        for other in activities where other.id != candidate.id {
            guard !candidate.days.isDisjoint(with: other.days) else { continue }
            if Self.touches(
                candidate.start, length,
                other.start, other.durationMinutes,
                gap: Self.minimumGapMinutes
            ) {
                found.append(.collides(with: other.name, start: other.start, end: other.end))
                break   // one name is enough to act on
            }
        }

        return found
    }

    public func accepts(_ candidate: Activity) -> Bool {
        problems(with: candidate).isEmpty
    }

    // MARK: - Changing

    /// Adds or replaces, refusing anything the rules above reject. Returns the
    /// problems rather than throwing, because every one of them is something
    /// the person needs to read on the form.
    @discardableResult
    public mutating func save(_ activity: Activity) -> [Problem] {
        let found = problems(with: activity)
        guard found.isEmpty else { return found }

        if let at = activities.firstIndex(where: { $0.id == activity.id }) {
            activities[at] = activity
        } else {
            activities.append(activity)
        }
        activities.sort { $0.start < $1.start }
        return []
    }

    public mutating func remove(_ id: Activity.ID) {
        activities.removeAll { $0.id == id }
    }

    // MARK: - Reading the day

    public func on(_ weekday: Weekday) -> [Activity] {
        activities.filter { $0.runs(on: weekday) }.sorted { $0.start < $1.start }
    }

    /// Whichever activity is running at `time` on `weekday`, if any.
    public func running(at time: TimeOfDay, on weekday: Weekday) -> Activity? {
        on(weekday).first { $0.isRunning(at: time) }
    }

    /// Whichever activity is inside its lead-up at `time`: the reminder has
    /// landed and the session has not started.
    public func warning(at time: TimeOfDay, on weekday: Weekday) -> Activity? {
        on(weekday).first { activity in
            guard let remindsAt = activity.remindsAt else { return false }
            return remindsAt.forward(to: time) < activity.leadMinutes
        }
    }

    /// The next activity due after `time`, looking only at today.
    public func next(after time: TimeOfDay, on weekday: Weekday) -> Activity? {
        on(weekday).first { $0.start.minutes > time.minutes }
    }
}
