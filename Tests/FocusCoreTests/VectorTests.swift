import XCTest
@testable import FocusCore

/// Checks FocusCore against `Vectors.json`, which was produced by running
/// `tools/reference/focus_reference.py`. Every expected number in these tests
/// was computed, not chosen — if Swift and the reference disagree, one of them
/// is wrong and the diff says which.
final class VectorTests: XCTestCase {

    // Tolerances. The reference rounds to ten places on the way out, and the
    // two implementations run the same arithmetic in the same order, so
    // anything looser than this would be hiding a real disagreement.
    private let tightTolerance = 1e-9
    private let fitTolerance = 1e-6

    private var vectors: Vectors!

    override func setUpWithError() throws {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: "Vectors", withExtension: "json"),
            "Vectors.json missing from the test bundle"
        )
        vectors = try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: url))
    }

    // MARK: - The completion rule

    func testCompletionRuleMatchesReference() throws {
        XCTAssertFalse(vectors.completion.isEmpty)

        for c in vectors.completion {
            let verdict = CompletionRule.classify(
                samples: c.samples.map {
                    ContextSample(
                        offsetMin: $0.offsetMin,
                        atDeclaredPlace: $0.atDeclaredPlace,
                        shieldedAppForeground: $0.shieldedAppForeground,
                        unknown: $0.unknown
                    )
                },
                shieldBypassed: c.shieldBypassed,
                windowMinutes: c.windowMinutes
            )

            XCTAssertEqual(
                verdict.outcome.rawValue, c.expectedOutcome,
                "outcome for “\(c.name)”"
            )
            XCTAssertEqual(
                verdict.heldFraction, c.expectedHeldFraction,
                accuracy: tightTolerance,
                "held fraction for “\(c.name)”"
            )
        }
    }

    /// A missing signal is not a negative signal. This is the rule most likely
    /// to be got wrong in a later refactor, so it gets its own test rather than
    /// living only inside the vectors.
    func testUnknownSamplesNeverCountAgainstTheUser() {
        let clean = (0..<60).map {
            ContextSample(offsetMin: $0, atDeclaredPlace: true)
        }
        let withGap = (0..<60).map {
            ContextSample(
                offsetMin: $0,
                atDeclaredPlace: $0 < 10 || $0 >= 25,
                unknown: $0 >= 10 && $0 < 25
            )
        }

        let a = CompletionRule.classify(
            samples: clean, shieldBypassed: false, windowMinutes: 60
        )
        let b = CompletionRule.classify(
            samples: withGap, shieldBypassed: false, windowMinutes: 60
        )

        XCTAssertEqual(a.outcome, .held)
        XCTAssertEqual(b.outcome, .held, "a fifteen-minute signal gap must not break a window")
        XCTAssertEqual(b.heldFraction, 1.0, accuracy: tightTolerance)
    }

    func testIndeterminateSessionsAreNotTrainable() {
        XCTAssertFalse(SessionOutcome.indeterminate.isTrainable)
        for outcome in [SessionOutcome.held, .broken, .missed] {
            XCTAssertTrue(outcome.isTrainable)
        }
    }

    // MARK: - Feature encoding

    func testEncodingMatchesReference() {
        for probe in vectors.probes {
            let columns = Features.encode(probe.context.asDecisionContext)
            XCTAssertEqual(columns.count, Features.count)

            for (i, expected) in probe.columns.enumerated() {
                XCTAssertEqual(
                    columns[i], expected,
                    accuracy: tightTolerance,
                    "column \(Features.names[i]) for “\(probe.name)”"
                )
            }
        }
    }

    // MARK: - The model

    func testPriorPredictionsMatchReference() {
        let model = LogisticModel.prior
        for probe in vectors.probes {
            XCTAssertEqual(
                model.probability(for: probe.context.asDecisionContext),
                probe.priorProbability,
                accuracy: tightTolerance,
                "prior probability for “\(probe.name)”"
            )
        }
    }

    func testFitMatchesReference() {
        let rows = vectors.pilot.map {
            LogisticModel.TrainingRow(context: $0.asDecisionContext, held: $0.held)
        }
        let model = LogisticModel.fit(rows: rows)

        for (i, expected) in vectors.fittedCoefficients.enumerated() {
            XCTAssertEqual(
                model.coefficients[i], expected,
                accuracy: fitTolerance,
                "coefficient \(Features.names[i])"
            )
        }

        for probe in vectors.probes {
            XCTAssertEqual(
                model.probability(for: probe.context.asDecisionContext),
                probe.fittedProbability,
                accuracy: fitTolerance,
                "fitted probability for “\(probe.name)”"
            )
        }
    }

    func testFittingNothingReturnsThePriorUnchanged() {
        let model = LogisticModel.fit(rows: [])
        for (i, expected) in vectors.emptyFitReturnsPrior.enumerated() {
            XCTAssertEqual(model.coefficients[i], expected, accuracy: tightTolerance)
        }
    }

    /// Twenty sessions should barely move the model. If a later change makes
    /// the fit chase the data, this is what catches it.
    func testShrinkageKeepsTheFitNearThePrior() {
        let rows = vectors.pilot.map {
            LogisticModel.TrainingRow(context: $0.asDecisionContext, held: $0.held)
        }
        let model = LogisticModel.fit(rows: rows)

        let placeIndex = Features.names.firstIndex(of: "at_place")!
        XCTAssertEqual(
            model.coefficients[placeIndex],
            LogisticModel.handSetPrior[placeIndex],
            accuracy: 0.25,
            "at_place should still sit close to the prior after twenty sessions"
        )
    }

    func testProbabilitiesAreClamped() {
        let extreme = LogisticModel(
            coefficients: [50, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        )
        let context = DecisionContext(
            atPlace: true, distance: .at, motion: .still,
            appMinutes30: 0, prevHeld: true, minutesToStart: 20
        )
        XCTAssertEqual(
            extreme.probability(for: context),
            LogisticModel.probabilityCeiling,
            accuracy: tightTolerance
        )

        let opposite = LogisticModel(
            coefficients: [-50, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        )
        XCTAssertEqual(
            opposite.probability(for: context),
            LogisticModel.probabilityFloor,
            accuracy: tightTolerance
        )
    }

    // MARK: - Bands and the decision

    func testBandsMatchReference() {
        for c in vectors.bands {
            let bands = DecisionBands.forUser(pastPredictions: c.history)
            XCTAssertEqual(
                bands.nudgeFloor, c.nudgeFloor,
                accuracy: tightTolerance, "nudge floor for “\(c.name)”"
            )
            XCTAssertEqual(
                bands.onTrackFloor, c.onTrackFloor,
                accuracy: tightTolerance, "on-track floor for “\(c.name)”"
            )
        }
    }

    func testDecisionsMatchReference() {
        for c in vectors.decisions {
            let decision = DecisionPolicy.resolve(
                probability: c.probability,
                bands: DecisionBands(),
                suppression: SuppressionState(
                    alreadyNotifiedThisSession: c.alreadyNotified,
                    windowAlreadyOpen: c.windowAlreadyOpen,
                    travelling: c.travelling,
                    publicHoliday: c.publicHoliday,
                    calendarEventOverlaps: c.calendarEventOverlaps,
                    quietHours: c.quietHours
                )
            )
            XCTAssertEqual(decision.rawValue, c.expected, "decision for “\(c.name)”")
        }
    }

    /// Nothing is ever sent once the window is open, whatever the probability.
    func testNothingIsEverSentAfterTheWindowOpens() {
        let open = SuppressionState(windowAlreadyOpen: true)
        for p in stride(from: 0.0, through: 1.0, by: 0.05) {
            XCTAssertEqual(
                DecisionPolicy.resolve(
                    probability: p, bands: DecisionBands(), suppression: open
                ),
                .onTrack,
                "probability \(p) still produced a notification"
            )
        }
    }
}

// MARK: - The vectors file

private struct Vectors: Decodable {
    let completion: [CompletionCase]
    let probes: [Probe]
    let pilot: [PilotRow]
    let fittedCoefficients: [Double]
    let emptyFitReturnsPrior: [Double]
    let bands: [BandCase]
    let decisions: [DecisionCase]
}

private struct CompletionCase: Decodable {
    let name: String
    let samples: [Sample]
    let shieldBypassed: Bool
    let windowMinutes: Int
    let expectedOutcome: String
    let expectedHeldFraction: Double

    struct Sample: Decodable {
        let offsetMin: Int
        let atDeclaredPlace: Bool
        let shieldedAppForeground: Bool
        let unknown: Bool
    }
}

private struct ContextJSON: Decodable {
    let atPlace: Bool
    let distance: String
    let motion: String
    let appMinutes30: Double
    let prevHeld: Bool
    let minutesToStart: Double

    var asDecisionContext: DecisionContext {
        DecisionContext(
            atPlace: atPlace,
            distance: DistanceBucket(rawValue: distance)!,
            motion: MotionState(rawValue: motion)!,
            appMinutes30: appMinutes30,
            prevHeld: prevHeld,
            minutesToStart: minutesToStart
        )
    }
}

private struct Probe: Decodable {
    let name: String
    let context: ContextJSON
    let columns: [Double]
    let priorProbability: Double
    let fittedProbability: Double
}

private struct PilotRow: Decodable {
    let atPlace: Bool
    let distance: String
    let motion: String
    let appMinutes30: Double
    let prevHeld: Bool
    let minutesToStart: Double
    let held: Bool

    var asDecisionContext: DecisionContext {
        DecisionContext(
            atPlace: atPlace,
            distance: DistanceBucket(rawValue: distance)!,
            motion: MotionState(rawValue: motion)!,
            appMinutes30: appMinutes30,
            prevHeld: prevHeld,
            minutesToStart: minutesToStart
        )
    }
}

private struct BandCase: Decodable {
    let name: String
    let history: [Double]
    let nudgeFloor: Double
    let onTrackFloor: Double
}

private struct DecisionCase: Decodable {
    let name: String
    let probability: Double
    let alreadyNotified: Bool
    let windowAlreadyOpen: Bool
    let travelling: Bool
    let publicHoliday: Bool
    let calendarEventOverlaps: Bool
    let quietHours: Bool
    let expected: String
}
