import Combine
import Foundation
import FocusKit

/// Everything the screens read from, and the only thing that changes.
///
/// The app is driven by the time of day: a reminder lands before a session, a
/// shield stands while one runs, a summary follows it. So the store carries the
/// clock, and the screens ask it what moment it is rather than deciding for
/// themselves.
public final class FocusStore: ObservableObject {

    @Published public private(set) var schedule: Schedule
    @Published public private(set) var records: [SessionRecord]

    /// Updated by whoever owns the timer. Injectable so a screenshot, a preview
    /// or a test can sit at a chosen moment instead of waiting for one.
    @Published public var now: Date

    private let calendar: Calendar

    /// Where the schedule is kept between launches. Nil for a demo or a test
    /// that should leave no trace.
    private let vault: Vault?

    public init(
        schedule: Schedule = Schedule(),
        records: [SessionRecord] = [],
        now: Date = Date(),
        calendar: Calendar = .current,
        vault: Vault? = nil
    ) {
        self.schedule = schedule
        self.records = records
        self.now = now
        self.calendar = calendar
        self.vault = vault
    }

    /// A store backed by a file, for the real app. Whatever is on disk wins; an
    /// empty schedule is what a first launch looks like, not an error.
    public convenience init(vault: Vault, now: Date = Date(), calendar: Calendar = .current) {
        let saved = vault.read() ?? Vault.Contents()
        self.init(
            schedule: saved.schedule,
            records: saved.records,
            now: now,
            calendar: calendar,
            vault: vault
        )
    }

    /// Every change to the schedule, the one loaded from the file at launch
    /// included. Exposed explicitly rather than leaving callers to reach for
    /// `$schedule`, whose access level is muddied by `private(set)`.
    public var scheduleChanged: AnyPublisher<Schedule, Never> {
        $schedule.eraseToAnyPublisher()
    }

    /// Called after anything the person would expect to still be there next
    /// time. Best-effort: a failed write must not take the app down with it.
    private func persist() {
        vault?.write(Vault.Contents(schedule: schedule, records: records))
    }

    // MARK: - What time it is

    public var timeNow: TimeOfDay {
        let parts = calendar.dateComponents([.hour, .minute], from: now)
        return TimeOfDay(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
    }

    public var today: Weekday {
        Weekday(calendarWeekday: calendar.component(.weekday, from: now)) ?? .monday
    }

    // MARK: - The day

    public var todaysActivities: [Activity] {
        schedule.on(today)
    }

    public var runningNow: Activity? {
        schedule.running(at: timeNow, on: today)
    }

    public var beingWarnedAbout: Activity? {
        schedule.warning(at: timeNow, on: today)
    }

    /// Where an activity sits relative to now, as the day list says it.
    ///
    /// Read along the day rather than around it: the circular reading calls a
    /// seven o'clock session "done" at six in the morning, because by then it
    /// is nearly a full day since yesterday's. A session that runs past
    /// midnight is the one case that needs the wrap, and it gets it explicitly.
    public func standing(of activity: Activity) -> String? {
        switch position(of: activity) {
        case .running:
            return "now"
        case .done:
            return "done"
        case .coming(let away):
            return "in " + Self.spoken(minutes: away)
        case .unplaced:
            return nil
        }
    }

    /// The same reading as a number, for a surface that wants to size or count
    /// with it rather than print it.
    ///
    /// `standing(of:)` is derived from this rather than repeating the
    /// arithmetic. The reading was checked case by case against the prototype
    /// and there must be one of it.
    public func position(of activity: Activity) -> Standing {
        let minute = timeNow.minutes
        let start = activity.start.minutes
        let end = start + activity.durationMinutes      // may run past midnight

        if minute >= start && minute < end {
            return .running(minutesLeft: end - minute)
        }
        if end > TimeOfDay.minutesInDay && minute < end - TimeOfDay.minutesInDay {
            return .running(minutesLeft: end - TimeOfDay.minutesInDay - minute)
        }
        if end <= TimeOfDay.minutesInDay && minute >= end {
            return .done
        }

        let until = start - minute
        guard until > 0 else { return .unplaced }
        return .coming(minutesAway: until)
    }

    /// The one the screen should lead with: whatever is running, or the next
    /// thing coming. Nil once the day is behind you.
    public var upNext: Activity? {
        if let running = runningNow { return running }

        return todaysActivities
            .compactMap { activity -> (Activity, Int)? in
                guard case .coming(let away) = position(of: activity) else { return nil }
                return (activity, away)
            }
            .min { $0.1 < $1.1 }?
            .0
    }

    /// "45 min", "2 h", "2 h 31 min". No leading preposition, so a caller can
    /// put it after "in", after "for", or on its own.
    public static func spoken(minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }

    // MARK: - Changing the schedule

    @discardableResult
    /// A new activity, starting on the next whole hour.
    ///
    /// Nearly always closer to what someone wants than midnight, and it means
    /// the form opens with every field already plausible rather than empty.
    public func newActivity() -> Activity {
        let start = timeNow.adding(minutes: 60 - timeNow.minute)
        return Activity(
            name: "",
            start: start,
            end: start.adding(minutes: 60),
            days: [today],
            leadMinutes: 30
        )
    }

    public func save(_ activity: Activity) -> [Schedule.Problem] {
        var working = schedule
        let problems = working.save(activity)
        if problems.isEmpty {
            schedule = working
            persist()
        }
        return problems
    }

    public func remove(_ id: Activity.ID) {
        var working = schedule
        working.remove(id)
        schedule = working
        persist()
    }

    public func problems(with activity: Activity) -> [Schedule.Problem] {
        schedule.problems(with: activity)
    }

    // MARK: - What happened

    public func record(_ session: SessionRecord) {
        records.append(session)
        persist()
    }

    /// Most recent first, which is the order History reads in.
    public func history(for activityID: Activity.ID) -> [SessionRecord] {
        records
            .filter { $0.activityID == activityID }
            .sorted { $0.date > $1.date }
    }

    /// Yesterday's sessions, for the strip under the day list.
    public var yesterdaysSessions: [SessionRecord] {
        guard let start = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)),
              let end = calendar.date(byAdding: .day, value: 1, to: start)
        else { return [] }

        return records
            .filter { $0.date >= start && $0.date < end }
            .sorted { $0.date < $1.date }
    }
}

/// Where an activity sits relative to now.
public enum Standing: Equatable, Sendable {
    case running(minutesLeft: Int)
    case coming(minutesAway: Int)
    case done

    /// Not on the day's clock at all — the start has passed but the end has not
    /// been reached by the along-the-day reading, which happens only for a
    /// session that wraps midnight and is read on the wrong side of it.
    case unplaced
}
