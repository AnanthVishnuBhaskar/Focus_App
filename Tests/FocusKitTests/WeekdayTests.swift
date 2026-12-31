import XCTest
@testable import FocusKit

/// The one conversion between this app's weekdays and `Calendar`'s.
///
/// `Weekday` counts Monday as 1 because a schedule reads Monday-first;
/// `Calendar` counts Sunday as 1. `calendarWeekday` is what goes into the
/// `DateComponents` of every `UNCalendarNotificationTrigger`, so getting it
/// wrong puts every reminder in the app on the wrong day — and does so
/// silently, since a reminder that fires on Tuesday instead of Monday looks
/// exactly like a reminder that works until you watch for it.
///
/// It was the only part of the reminder path with no test.
final class WeekdayTests: XCTestCase {

    /// Apple's numbering, written out rather than derived, so this fails if the
    /// formula changes to match a wrong assumption.
    private let appleNumbering: [Weekday: Int] = [
        .sunday: 1,
        .monday: 2,
        .tuesday: 3,
        .wednesday: 4,
        .thursday: 5,
        .friday: 6,
        .saturday: 7
    ]

    func testEveryDayMatchesApplesNumbering() {
        for (day, expected) in appleNumbering {
            XCTAssertEqual(day.calendarWeekday, expected, "\(day.name)")
        }
    }

    func testTheNumbersAreOneToSevenWithNoRepeats() {
        let all = Weekday.allCases.map(\.calendarWeekday)
        XCTAssertEqual(Set(all), Set(1...7), "every day maps to a distinct Calendar weekday")
    }

    func testItSurvivesTheRoundTrip() {
        for day in Weekday.allCases {
            XCTAssertEqual(Weekday(calendarWeekday: day.calendarWeekday), day, "\(day.name)")
        }
    }

    func testOutOfRangeIsRefusedRatherThanWrapped() {
        XCTAssertNil(Weekday(calendarWeekday: 0))
        XCTAssertNil(Weekday(calendarWeekday: 8))
        XCTAssertNil(Weekday(calendarWeekday: -1))
    }

    /// The composition that actually ships: an early-morning session reminds the
    /// evening before, and what reaches `DateComponents.weekday` has to be the
    /// *previous* day in Apple's numbering, not ours.
    func testAMidnightCrossingReminderLandsOnApplesPreviousDay() throws {
        var schedule = Schedule()
        XCTAssertTrue(schedule.save(
            Activity(
                name: "Early run",
                start: TimeOfDay(hour: 0, minute: 30),
                end: TimeOfDay(hour: 1, minute: 30),
                days: [.monday],
                leadMinutes: 60
            )
        ).isEmpty)

        let plan = try XCTUnwrap(Reminders.plans(for: schedule).first)

        XCTAssertEqual(plan.weekday, .sunday)
        XCTAssertEqual(plan.weekday.calendarWeekday, 1, "Sunday is 1 to Calendar, not 7")
        XCTAssertEqual(plan.time.hour, 23)
        XCTAssertEqual(plan.time.minute, 30)
    }
}

// MARK: - Saying a set of days

extension WeekdayTests {

    func testTheNamedRepeatsAreNamed() {
        XCTAssertEqual(Set(Weekday.allCases).said, "Every day")
        XCTAssertEqual(Set<Weekday>([.monday, .tuesday, .wednesday, .thursday, .friday]).said,
                       "Weekdays")
        XCTAssertEqual(Set<Weekday>([.saturday, .sunday]).said, "Weekends")
    }

    func testASmallSetIsNamedInWeekOrder() {
        XCTAssertEqual(Set<Weekday>([.friday, .monday, .wednesday]).said, "Mon Wed Fri")
        XCTAssertEqual(Set<Weekday>([.sunday]).said, "Sun")
        XCTAssertEqual(Set<Weekday>([.saturday, .monday]).said, "Mon Sat")
    }

    /// Five or six days that are not weekdays would run off the end of a row.
    func testALargeSetIsCountedRatherThanListed() {
        XCTAssertEqual(Set<Weekday>([.monday, .tuesday, .wednesday, .thursday, .saturday]).said,
                       "5 days a week")
        XCTAssertEqual(Set(Weekday.allCases.dropLast()).said, "6 days a week")
    }

    func testNoDaysSaysSo() {
        XCTAssertEqual(Set<Weekday>().said, "No days")
    }
}
