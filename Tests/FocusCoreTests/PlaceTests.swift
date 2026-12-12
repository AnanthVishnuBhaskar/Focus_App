import XCTest
@testable import FocusCore

/// Checks place inference against `PlaceVectors.json`, produced by running
/// `tools/reference/place_reference.py` over a synthetic fortnight.
final class PlaceTests: XCTestCase {

    private let metres = 0.001      // a millimetre is far below any real fix
    private let seconds = 0.001
    private let degrees = 1e-9

    private var vectors: PlaceVectors!

    override func setUpWithError() throws {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: "PlaceVectors", withExtension: "json"),
            "PlaceVectors.json missing from the test bundle"
        )
        vectors = try JSONDecoder().decode(PlaceVectors.self, from: Data(contentsOf: url))
    }

    // MARK: - The constants must not drift from the reference

    func testConstantsMatchReference() {
        let c = vectors.constants
        XCTAssertEqual(PlaceInference.stayRadiusM, c.stayRadiusM, accuracy: metres)
        XCTAssertEqual(PlaceInference.minDwellS, c.minDwellS, accuracy: seconds)
        XCTAssertEqual(PlaceInference.clusterEpsM, c.clusterEpsM, accuracy: metres)
        XCTAssertEqual(PlaceInference.minVisits, c.minVisits)
        XCTAssertEqual(PlaceInference.minGeofenceRadiusM, c.minGeofenceRadiusM, accuracy: metres)
        XCTAssertEqual(PlaceInference.maxFixGapS, c.maxFixGapS, accuracy: seconds)
    }

    // MARK: - Distance

    func testHaversineMatchesReference() {
        for c in vectors.haversine {
            XCTAssertEqual(
                Geo.haversineMetres(c.a[0], c.a[1], c.b[0], c.b[1]),
                c.metres,
                accuracy: metres,
                "distance for “\(c.name)”"
            )
        }
    }

    // MARK: - A fortnight

    func testFortnightMatchesReference() {
        let scenario = vectors.fortnight
        assertScenario(scenario, named: "the fortnight")

        // The scenario is built so that these hold; if they stop holding, the
        // vectors were regenerated from changed logic and deserve a look.
        XCTAssertEqual(scenario.places.count, 2, "home and work, and nothing else")
        XCTAssertNotNil(scenario.homeIndex)
    }

    /// The café was visited once. One visit is not a place.
    func testAOneOffVisitDoesNotBecomeAPlace() {
        let places = PlaceInference.clusterPlaces(
            stayPoints: PlaceInference.detectStayPoints(fixes: vectors.fortnight.fixes.map(\.asFix))
        )
        for place in places {
            XCTAssertGreaterThanOrEqual(
                place.visits, PlaceInference.minVisits,
                "a place survived clustering with too few visits"
            )
        }
    }

    // MARK: - Edges

    func testEdgeCasesMatchReference() {
        XCTAssertFalse(vectors.edges.isEmpty)
        for scenario in vectors.edges {
            assertScenario(scenario, named: scenario.name ?? "edge case")
        }
    }

    /// A gap in the fixes ends a run. Without this, a phone that was off all
    /// afternoon reads as having sat still all afternoon.
    func testAGapInTheFixesEndsAStay() {
        let here = (lat: 34.4208, lon: -119.6982)

        let continuous = (0..<10).map {
            LocationFix(t: Double($0) * 600, lat: here.lat, lon: here.lon)
        }
        XCTAssertEqual(
            PlaceInference.detectStayPoints(fixes: continuous).count, 1,
            "ten-minute spacing is within the gap limit, so this is one stay"
        )

        // Same place, same count, but a day between the two halves.
        let split = (0..<5).map {
            LocationFix(t: Double($0) * 600, lat: here.lat, lon: here.lon)
        } + (0..<5).map {
            LocationFix(t: 86_400 + Double($0) * 600, lat: here.lat, lon: here.lon)
        }
        XCTAssertEqual(
            PlaceInference.detectStayPoints(fixes: split).count, 2,
            "a day of silence must break the run rather than extend it"
        )
    }

    /// A measured radius of a few metres would make a geofence the OS never
    /// fires. The floor is not cosmetic.
    func testGeofenceRadiusNeverFallsBelowTheFloor() {
        let tight = Place(
            index: 0, lat: 34.42, lon: -119.69,
            radiusM: 0, visits: 9, nightSeconds: 3600
        )
        XCTAssertEqual(
            tight.geofenceRadiusM, PlaceInference.minGeofenceRadiusM, accuracy: metres
        )

        let sprawling = Place(
            index: 0, lat: 34.42, lon: -119.69,
            radiusM: 420, visits: 9, nightSeconds: 3600
        )
        XCTAssertEqual(sprawling.geofenceRadiusM, 420, accuracy: metres)
    }

    /// Guessing home wrong poisons every judgement downstream, so with no
    /// night evidence it declines to guess.
    func testHomeIsNilWithoutNightOccupancy() {
        let daytimeOnly = [
            Place(index: 0, lat: 34.41, lon: -119.68, radiusM: 10, visits: 20, nightSeconds: 0),
            Place(index: 1, lat: 34.43, lon: -119.70, radiusM: 10, visits: 8, nightSeconds: 0)
        ]
        XCTAssertNil(PlaceInference.homeIndex(places: daytimeOnly))
    }

    func testHomeIsTheMostNocturnalPlace() {
        let places = [
            Place(index: 0, lat: 34.41, lon: -119.68, radiusM: 10, visits: 20, nightSeconds: 600),
            Place(index: 1, lat: 34.43, lon: -119.70, radiusM: 10, visits: 8, nightSeconds: 90_000),
            Place(index: 2, lat: 34.44, lon: -119.71, radiusM: 10, visits: 40, nightSeconds: 0)
        ]
        XCTAssertEqual(
            PlaceInference.homeIndex(places: places), 1,
            "visit count must not outvote night occupancy"
        )
    }

    // MARK: - Shared assertion

    private func assertScenario(_ scenario: Scenario, named name: String) {
        let fixes = scenario.fixes.map(\.asFix)
        let stays = PlaceInference.detectStayPoints(fixes: fixes)

        XCTAssertEqual(
            stays.count, scenario.stayPoints.count,
            "stay point count for “\(name)”"
        )

        for (i, expected) in scenario.stayPoints.enumerated() where i < stays.count {
            XCTAssertEqual(stays[i].arrival, expected.arrival, accuracy: seconds, "\(name) stay \(i) arrival")
            XCTAssertEqual(stays[i].departure, expected.departure, accuracy: seconds, "\(name) stay \(i) departure")
            XCTAssertEqual(stays[i].lat, expected.lat, accuracy: degrees, "\(name) stay \(i) latitude")
            XCTAssertEqual(stays[i].lon, expected.lon, accuracy: degrees, "\(name) stay \(i) longitude")
        }

        let places = PlaceInference.clusterPlaces(stayPoints: stays)
        XCTAssertEqual(places.count, scenario.places.count, "place count for “\(name)”")

        for (i, expected) in scenario.places.enumerated() where i < places.count {
            XCTAssertEqual(places[i].index, expected.index, "\(name) place \(i) index")
            XCTAssertEqual(places[i].lat, expected.lat, accuracy: degrees, "\(name) place \(i) latitude")
            XCTAssertEqual(places[i].lon, expected.lon, accuracy: degrees, "\(name) place \(i) longitude")
            XCTAssertEqual(places[i].radiusM, expected.radiusM, accuracy: metres, "\(name) place \(i) radius")
            XCTAssertEqual(places[i].geofenceRadiusM, expected.geofenceRadiusM, accuracy: metres, "\(name) place \(i) fence")
            XCTAssertEqual(places[i].visits, expected.visits, "\(name) place \(i) visits")
            XCTAssertEqual(places[i].nightSeconds, expected.nightSeconds, accuracy: seconds, "\(name) place \(i) night")
        }

        XCTAssertEqual(
            PlaceInference.homeIndex(places: places), scenario.homeIndex,
            "home index for “\(name)”"
        )

        if let expectedNight = scenario.nightSecondsOfFirstStay, let first = stays.first {
            XCTAssertEqual(
                PlaceInference.nightOverlap(first), expectedNight,
                accuracy: seconds, "night overlap for “\(name)”"
            )
        }
    }
}

// MARK: - The vectors file

private struct PlaceVectors: Decodable {
    let constants: Constants
    let haversine: [HaversineCase]
    let fortnight: Scenario
    let edges: [Scenario]
}

private struct Constants: Decodable {
    let stayRadiusM: Double
    let minDwellS: Double
    let clusterEpsM: Double
    let minVisits: Int
    let minGeofenceRadiusM: Double
    let maxFixGapS: Double
}

private struct HaversineCase: Decodable {
    let name: String
    let a: [Double]
    let b: [Double]
    let metres: Double
}

private struct FixJSON: Decodable {
    let t: Double
    let lat: Double
    let lon: Double

    var asFix: LocationFix { LocationFix(t: t, lat: lat, lon: lon) }
}

private struct StayJSON: Decodable {
    let arrival: Double
    let departure: Double
    let lat: Double
    let lon: Double
}

private struct PlaceJSON: Decodable {
    let index: Int
    let lat: Double
    let lon: Double
    let radiusM: Double
    let geofenceRadiusM: Double
    let visits: Int
    let nightSeconds: Double
}

private struct Scenario: Decodable {
    let name: String?
    let fixes: [FixJSON]
    let stayPoints: [StayJSON]
    let places: [PlaceJSON]
    let homeIndex: Int?
    let nightSecondsOfFirstStay: Double?
}
