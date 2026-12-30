import XCTest
import FocusCore
@testable import FocusKit

/// The scoring itself lives in `FocusCore.CompletionRule` and is checked
/// against the Python reference by `FocusCoreTests`. What is asserted here is
/// everything this layer adds on top of it: that a session is scored against
/// the length the person set, that an unseen minute never counts against them,
/// and that the number shown cannot contradict the verdict shown beside it.
final class SessionRecordTests: XCTestCase {

    private func record(
        planned: Int,
        ranFor: Int? = nil,
        inApps: Set<Int> = [],
        unknown: Set<Int> = [],
        bypassed: Bool = false
    ) -> SessionRecord {
        let observed = ranFor ?? planned
        return SessionRecord(
            activityID: UUID(),
            activityName: "Writing",
            date: Date(timeIntervalSince1970: 0),
            weekday: .wednesday,
            plannedMinutes: planned,
            ranForMinutes: observed,
            leadMinutes: 30,
            minutes: (0..<observed).map {
                SessionMinute(
                    offset: $0,
                    shieldedAppInFront: inApps.contains($0),
                    unknown: unknown.contains($0)
                )
            },
            shieldBypassed: bypassed
        )
    }

    func testACleanSessionHolds() {
        let session = record(planned: 60)
        XCTAssertEqual(session.verdict.outcome, .held)
        XCTAssertEqual(session.percentage, 100)
        XCTAssertFalse(session.endedEarly)
        XCTAssertEqual(session.gaps.count, 0)
    }

    func testAMinuteOrTwoOfSlippingStillHolds() {
        let session = record(planned: 60, inApps: [30, 31])
        XCTAssertEqual(session.verdict.outcome, .held)
        XCTAssertEqual(session.percentage, 97)
        XCTAssertEqual(session.gaps.count, 1)
        XCTAssertEqual(session.gaps.first?.from, 30)
        XCTAssertEqual(session.gaps.first?.to, 32)
    }

    func testAThirdOfItInTheAppsBreaksIt() {
        let session = record(planned: 60, inApps: Set(0..<20))
        XCTAssertEqual(session.verdict.outcome, .broken)
        XCTAssertEqual(session.percentage, 67)
    }

    // MARK: - Stopping early

    func testStoppingEarlyIsScoredAgainstWhatWasPlanned() {
        // Thirty clean minutes of a ninety-minute session is a third of it.
        let session = record(planned: 90, ranFor: 30)
        XCTAssertTrue(session.endedEarly)
        XCTAssertEqual(session.verdict.outcome, .broken)
        XCTAssertEqual(session.percentage, 33)
        XCTAssertEqual(
            session.verdict.outcome.title(for: "Gym", endedEarly: true),
            "Gym ended early"
        )
    }

    func testStoppingJustShortStillHolds() {
        let session = record(planned: 90, ranFor: 85)
        XCTAssertTrue(session.endedEarly)
        XCTAssertEqual(session.verdict.outcome, .held)
        XCTAssertEqual(session.percentage, 94)
    }

    // MARK: - What the phone could not see

    func testAFlatBatteryIsNotAFailure() {
        // Clean for the half that was visible, nothing known about the rest.
        let session = record(planned: 60, unknown: Set(30..<60))
        XCTAssertEqual(session.verdict.outcome, .held)
        XCTAssertEqual(session.usableMinutes, 30)
        XCTAssertEqual(
            session.percentage, 100,
            "the number must not contradict the verdict beside it"
        )
    }

    func testTooLittleSignalIsNoVerdictAtAll() {
        let session = record(planned: 60, unknown: Set(20..<60))
        XCTAssertEqual(session.verdict.outcome, .indeterminate)
    }

    // MARK: - The shield

    func testPushingPastTheShieldEndsIt() {
        let session = record(planned: 60, bypassed: true)
        XCTAssertEqual(session.verdict.outcome, .broken)
        XCTAssertEqual(
            session.percentage, 100,
            "it still says what was kept; the outcome is what changes"
        )
    }

    // MARK: - Missed cannot happen here

    func testMissedIsUnreachableWithoutAPlaceToBe() {
        // Every shape of session this product can produce. None of them can be
        // a miss, because there is nowhere to fail to turn up.
        let shapes: [SessionRecord] = [
            record(planned: 60),
            record(planned: 60, inApps: Set(0..<60)),
            record(planned: 90, ranFor: 1),
            record(planned: 45, inApps: Set(0..<10)),
            record(planned: 60, unknown: Set(0..<29)),
            record(planned: 60, bypassed: true)
        ]
        for session in shapes {
            XCTAssertNotEqual(session.verdict.outcome, .missed)
        }
    }

    // MARK: - Gaps, which is what a tapped session says in words

    func testGapsAreFoundAtBothEnds() {
        let session = record(planned: 60, inApps: Set(0..<5).union(Set(50..<60)))
        XCTAssertEqual(session.gaps.count, 2)
        XCTAssertEqual(session.gaps.first?.from, 0)
        XCTAssertEqual(session.gaps.first?.to, 5)
        XCTAssertEqual(session.gaps.last?.from, 50)
        XCTAssertEqual(session.gaps.last?.to, 60)
    }
}
