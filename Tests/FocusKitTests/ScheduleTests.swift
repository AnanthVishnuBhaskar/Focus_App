import XCTest
import FocusCore
@testable import FocusKit

/// The rules here exist because Screen Time misbehaves without them, so they
/// are worth asserting rather than trusting to the form.
final class ScheduleTests: XCTestCase {

    private func activity(
        _ name: String,
        from: (Int, Int),
        to: (Int, Int),
        days: Set<Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday],
        lead: Int = 30
    ) -> Activity {
        Activity(
            name: name,
            start: TimeOfDay(hour: from.0, minute: from.1),
            end: TimeOfDay(hour: to.0, minute: to.1),
            days: days,
            leadMinutes: lead
        )
    }

    // MARK: - The clock

    func testTimeWrapsRatherThanOverflowing() {
        XCTAssertEqual(TimeOfDay(minutes: 1440).minutes, 0)
        XCTAssertEqual(TimeOfDay(minutes: -30).minutes, 1410)
        XCTAssertEqual(TimeOfDay(hour: 23, minute: 59).adding(minutes: 2).minutes, 1)
    }

    func testTimeIsSpokenAsTwelveHour() {
        XCTAssertEqual(TimeOfDay(hour: 0, minute: 0).spoken, "12:00 AM")
        XCTAssertEqual(TimeOfDay(hour: 7, minute: 0).spoken, "7:00 AM")
        XCTAssertEqual(TimeOfDay(hour: 12, minute: 0).spoken, "12:00 PM")
        XCTAssertEqual(TimeOfDay(hour: 13, minute: 5).spoken, "1:05 PM")
        XCTAssertEqual(TimeOfDay(hour: 21, minute: 30).spoken, "9:30 PM")
    }

    // MARK: - A session that runs past midnight

    func testDurationCrossesMidnight() {
        let reading = activity("Reading", from: (23, 0), to: (0, 30))
        XCTAssertEqual(reading.durationMinutes, 90)
        XCTAssertTrue(reading.isRunning(at: TimeOfDay(hour: 23, minute: 30)))
        XCTAssertTrue(reading.isRunning(at: TimeOfDay(hour: 0, minute: 15)))
        XCTAssertFalse(reading.isRunning(at: TimeOfDay(hour: 0, minute: 45)))
        XCTAssertEqual(reading.elapsed(at: TimeOfDay(hour: 0, minute: 15)), 75)
    }

    func testReminderCanLandOnThePreviousDay() {
        let reading = activity("Reading", from: (0, 15), to: (1, 0), lead: 30)
        XCTAssertEqual(reading.remindsAt?.spoken, "11:45 PM")
    }

    func testNoLeadMeansNoReminder() {
        XCTAssertNil(activity("Yoga", from: (7, 0), to: (7, 45), lead: 0).remindsAt)
    }

    // MARK: - What the schedule refuses

    func testOverlappingActivitiesAreRefused() {
        var schedule = Schedule()
        XCTAssertTrue(schedule.save(activity("Yoga", from: (7, 0), to: (7, 45))).isEmpty)

        let clash = activity("Stretch", from: (7, 20), to: (8, 0))
        let problems = schedule.problems(with: clash)
        guard case .collides(let name, _, _)? = problems.first else {
            return XCTFail("expected a collision, got \(problems)")
        }
        XCTAssertEqual(name, "Yoga")
        XCTAssertEqual(schedule.activities.count, 1, "a refused activity is not stored")
    }

    func testTheGapIsEnforced() {
        var schedule = Schedule()
        schedule.save(activity("Yoga", from: (7, 0), to: (7, 45)))

        // Four minutes after it ends: inside the gap, so refused.
        XCTAssertFalse(schedule.accepts(activity("Shower", from: (7, 49), to: (8, 0))))
        // Five minutes after: allowed.
        XCTAssertTrue(schedule.accepts(activity("Shower", from: (7, 50), to: (8, 0))))
    }

    func testActivitiesOnDifferentDaysCannotCollide() {
        var schedule = Schedule()
        schedule.save(activity("Yoga", from: (7, 0), to: (7, 45), days: [.monday]))
        XCTAssertTrue(
            schedule.accepts(activity("Run", from: (7, 0), to: (7, 45), days: [.tuesday]))
        )
    }

    func testAWrappedSessionStillCollides() {
        var schedule = Schedule()
        schedule.save(activity("Yoga", from: (7, 0), to: (7, 45)))

        // 11pm to 7:10am wraps past midnight onto Yoga's hour. It is also over
        // four hours, so both problems are reported: the wrap must not hide
        // the collision, which is the thing this is really checking.
        let problems = schedule.problems(with: activity("Reading", from: (23, 0), to: (7, 10)))

        let tooLong = problems.contains { problem in
            if case .tooLong = problem { return true }
            return false
        }
        let collides = problems.contains { problem in
            if case .collides(let name, _, _) = problem { return name == "Yoga" }
            return false
        }
        XCTAssertTrue(tooLong, "490 minutes should be refused as too long")
        XCTAssertTrue(collides, "a wrapped session still lands on Yoga")
    }

    func testFourHoursIsTheLimit() {
        let schedule = Schedule()
        XCTAssertTrue(schedule.accepts(activity("Deep work", from: (9, 0), to: (13, 0))))
        XCTAssertFalse(schedule.accepts(activity("Deep work", from: (9, 0), to: (13, 1))))
    }

    func testASessionMustHaveLength() {
        let schedule = Schedule()
        let problems = schedule.problems(with: activity("Nothing", from: (9, 0), to: (9, 0)))
        XCTAssertTrue(problems.contains(.endsBeforeItStarts))
    }

    func testTwentyIsTheCeiling() {
        var schedule = Schedule()
        for i in 0..<Schedule.maxActivities {
            // Ten minutes apart, which clears the five-minute gap.
            let start = (i * 70) % 1440
            let saved = schedule.save(
                Activity(
                    name: "A\(i)",
                    start: TimeOfDay(minutes: start),
                    end: TimeOfDay(minutes: start + 60),
                    days: [.monday]
                )
            )
            XCTAssertTrue(saved.isEmpty, "activity \(i) was refused: \(saved)")
        }
        XCTAssertEqual(schedule.activities.count, Schedule.maxActivities)

        let extra = Activity(
            name: "One too many",
            start: TimeOfDay(hour: 5, minute: 0),
            end: TimeOfDay(hour: 5, minute: 30),
            days: [.sunday]
        )
        XCTAssertTrue(schedule.problems(with: extra).contains(.full(limit: 20)))
    }

    func testEditingAnActivityDoesNotCollideWithItself() {
        var schedule = Schedule()
        var yoga = activity("Yoga", from: (7, 0), to: (7, 45))
        schedule.save(yoga)
        yoga.end = TimeOfDay(hour: 8, minute: 0)
        XCTAssertTrue(schedule.save(yoga).isEmpty)
        XCTAssertEqual(schedule.activities.count, 1)
    }

    // MARK: - Reading the day

    func testTheDayKnowsWhatIsRunningAndWhatIsComing() {
        var schedule = Schedule()
        schedule.save(activity("Yoga", from: (7, 0), to: (7, 45), days: [.wednesday], lead: 15))
        schedule.save(activity("Gym", from: (18, 0), to: (19, 30), days: [.wednesday], lead: 30))

        XCTAssertEqual(schedule.on(.wednesday).count, 2)
        XCTAssertTrue(schedule.on(.thursday).isEmpty)

        XCTAssertEqual(
            schedule.running(at: TimeOfDay(hour: 7, minute: 20), on: .wednesday)?.name, "Yoga")
        XCTAssertNil(schedule.running(at: TimeOfDay(hour: 12, minute: 0), on: .wednesday))

        XCTAssertEqual(
            schedule.warning(at: TimeOfDay(hour: 17, minute: 45), on: .wednesday)?.name, "Gym")
        XCTAssertNil(schedule.warning(at: TimeOfDay(hour: 17, minute: 29), on: .wednesday))

        XCTAssertEqual(
            schedule.next(after: TimeOfDay(hour: 12, minute: 0), on: .wednesday)?.name, "Gym")
        XCTAssertNil(schedule.next(after: TimeOfDay(hour: 20, minute: 0), on: .wednesday))
    }

    func testWeekdaysMapToCalendarAndBack() {
        for day in Weekday.allCases {
            XCTAssertEqual(Weekday(calendarWeekday: day.calendarWeekday), day)
        }
        XCTAssertEqual(Weekday(calendarWeekday: 1), .sunday)
        XCTAssertEqual(Weekday(calendarWeekday: 2), .monday)
        XCTAssertNil(Weekday(calendarWeekday: 8))
    }
}

// MARK: - A day is required

extension ScheduleTests {

    func testAnActivityOnNoDaysIsRefused() {
        var schedule = Schedule()
        let problems = schedule.save(
            Activity(
                name: "Nowhere",
                start: TimeOfDay(hour: 7, minute: 0),
                end: TimeOfDay(hour: 7, minute: 45),
                days: [],
                leadMinutes: 15
            )
        )

        XCTAssertEqual(problems, [.noDays])
        XCTAssertTrue(schedule.activities.isEmpty, "and it is not saved")
    }

    func testOneDayIsEnough() {
        var schedule = Schedule()
        XCTAssertTrue(schedule.save(
            Activity(
                name: "Yoga",
                start: TimeOfDay(hour: 7, minute: 0),
                end: TimeOfDay(hour: 7, minute: 45),
                days: [.sunday],
                leadMinutes: 15
            )
        ).isEmpty)
        XCTAssertEqual(schedule.activities.count, 1)
    }
}
