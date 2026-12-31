import XCTest
@testable import FocusKit

/// A reminder is the whole product on the half that can ship without Apple's
/// permission, so what gets scheduled is worth asserting.
final class ReminderTests: XCTestCase {

    private func schedule(_ activities: Activity...) -> Schedule {
        var out = Schedule()
        for activity in activities {
            let problems = out.save(activity)
            XCTAssertTrue(problems.isEmpty, "setup was refused: \(problems)")
        }
        return out
    }

    func testOnePerActivityPerDay() {
        let plans = Reminders.plans(for: schedule(
            Activity(
                name: "Yoga",
                start: TimeOfDay(hour: 7, minute: 0),
                end: TimeOfDay(hour: 7, minute: 45),
                days: [.monday, .wednesday, .friday],
                leadMinutes: 15
            )
        ))

        XCTAssertEqual(plans.count, 3)
        XCTAssertEqual(Set(plans.map(\.weekday)), [.monday, .wednesday, .friday])
        XCTAssertEqual(Set(plans.map(\.time.spoken)), ["6:45 AM"])
        XCTAssertEqual(plans.first?.title, "Yoga at 7:00 AM")
    }

    func testIdentifiersAreStableAndDistinct() {
        let yoga = Activity(
            name: "Yoga",
            start: TimeOfDay(hour: 7, minute: 0),
            end: TimeOfDay(hour: 7, minute: 45),
            days: [.monday, .wednesday],
            leadMinutes: 15
        )
        let once = Reminders.plans(for: schedule(yoga))
        let again = Reminders.plans(for: schedule(yoga))

        XCTAssertEqual(once.map(\.id), again.map(\.id), "rescheduling must replace, not duplicate")
        XCTAssertEqual(Set(once.map(\.id)).count, once.count, "two days, two identifiers")
    }

    func testNoLeadTimeSchedulesNothing() {
        let plans = Reminders.plans(for: schedule(
            Activity(
                name: "Yoga",
                start: TimeOfDay(hour: 7, minute: 0),
                end: TimeOfDay(hour: 7, minute: 45),
                days: [.monday],
                leadMinutes: 0
            )
        ))
        XCTAssertTrue(plans.isEmpty, "no warning asked for, so nothing is scheduled")
    }

    /// An early session with a long lead reminds you the evening before, so the
    /// notification belongs to the previous weekday.
    func testAReminderThatCrossesMidnightMovesToTheDayBefore() {
        let plans = Reminders.plans(for: schedule(
            Activity(
                name: "Early run",
                start: TimeOfDay(hour: 0, minute: 30),
                end: TimeOfDay(hour: 1, minute: 30),
                days: [.monday],
                leadMinutes: 60
            )
        ))

        XCTAssertEqual(plans.count, 1)
        XCTAssertEqual(plans.first?.time.spoken, "11:30 PM")
        XCTAssertEqual(plans.first?.weekday, .sunday, "Monday's 12:30am is reminded on Sunday night")
    }

    func testTheDayBeforeWrapsBackwards() {
        XCTAssertEqual(Reminders.dayBefore(.monday), .sunday)
        XCTAssertEqual(Reminders.dayBefore(.sunday), .saturday)
        XCTAssertEqual(Reminders.dayBefore(.wednesday), .tuesday)
    }

    func testTheBodySaysWhatIsAboutToHappen() {
        func body(lead: Int, apps: [String]) -> String {
            Reminders.body(for: Activity(
                name: "Writing",
                start: TimeOfDay(hour: 21, minute: 0),
                end: TimeOfDay(hour: 22, minute: 0),
                days: [.monday],
                leadMinutes: lead,
                shieldedApps: apps
            ))
        }

        XCTAssertEqual(body(lead: 30, apps: ["a", "b"]), "Starts in 30 minutes. 2 apps go away.")
        XCTAssertEqual(body(lead: 60, apps: ["a"]), "Starts in an hour. 1 app goes away.")
        XCTAssertEqual(body(lead: 120, apps: []), "Starts in two hours.")
        XCTAssertEqual(body(lead: 90, apps: []), "Starts in 1.5 hours.")
        // "1 minutes" was what the old wording gave here.
        XCTAssertEqual(body(lead: 1, apps: []), "Starts in a minute.")
        XCTAssertEqual(body(lead: 15, apps: []), "Starts in 15 minutes.")
    }

    func testEveryActivityInADayIsCovered() {
        let plans = Reminders.plans(for: schedule(
            Activity(name: "Yoga", start: TimeOfDay(hour: 7, minute: 0),
                     end: TimeOfDay(hour: 7, minute: 45),
                     days: [.monday, .tuesday], leadMinutes: 15),
            Activity(name: "Gym", start: TimeOfDay(hour: 18, minute: 0),
                     end: TimeOfDay(hour: 19, minute: 30),
                     days: [.monday], leadMinutes: 30),
            Activity(name: "Writing", start: TimeOfDay(hour: 21, minute: 0),
                     end: TimeOfDay(hour: 22, minute: 0),
                     days: [.monday], leadMinutes: 45)
        ))

        XCTAssertEqual(plans.count, 4)
        XCTAssertEqual(plans.filter { $0.weekday == .monday }.count, 3)
        XCTAssertEqual(Set(plans.map(\.id)).count, 4)
    }
}
