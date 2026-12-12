import Foundation

/// Working out where someone's places are, from a sparse trickle of location
/// fixes.
///
/// The app never asks where you are in so many words. Over weeks it notices
/// that there are perhaps four places in your life, then registers a geofence
/// on each so the OS does the waking from then on.
///
/// Mirrors `tools/reference/place_reference.py`, checked against it by
/// `Tests/FocusCoreTests/PlaceVectors.json`.

// MARK: - Geometry

public enum Geo {
    public static let earthRadiusM = 6_371_000.0

    public static func haversineMetres(
        _ aLat: Double, _ aLon: Double,
        _ bLat: Double, _ bLon: Double
    ) -> Double {
        let p1 = aLat * .pi / 180
        let p2 = bLat * .pi / 180
        let dp = p2 - p1
        let dl = (bLon - aLon) * .pi / 180
        let h = sin(dp / 2) * sin(dp / 2)
            + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        return 2 * earthRadiusM * asin(min(1.0, h.squareRoot()))
    }
}

/// One location sample. `t` is seconds from local midnight on day zero, so the
/// hour of day is a modulus and no calendar is involved. The app converts with
/// `Calendar`; the arithmetic here stays pure.
public struct LocationFix: Equatable, Sendable {
    public let t: Double
    public let lat: Double
    public let lon: Double

    public init(t: Double, lat: Double, lon: Double) {
        self.t = t
        self.lat = lat
        self.lon = lon
    }
}

/// A run of fixes that did not go anywhere, for long enough to mean something.
public struct StayPoint: Equatable, Sendable {
    public let arrival: Double
    public let departure: Double
    public let lat: Double
    public let lon: Double

    public var duration: Double { departure - arrival }

    public init(arrival: Double, departure: Double, lat: Double, lon: Double) {
        self.arrival = arrival
        self.departure = departure
        self.lat = lat
        self.lon = lon
    }
}

/// Somewhere that shows up often enough to be part of a life.
public struct Place: Equatable, Sendable {
    public let index: Int
    public let lat: Double
    public let lon: Double

    /// How far the visits actually spread. Often a few metres, sometimes zero.
    public let radiusM: Double

    public let visits: Int

    /// Seconds spent here between 02:00 and 05:00, across every visit.
    public let nightSeconds: Double

    /// What to hand the OS, as opposed to what was measured. A fence drawn at
    /// the measured radius would be metres across and would never fire.
    public var geofenceRadiusM: Double {
        max(radiusM, PlaceInference.minGeofenceRadiusM)
    }

    public init(
        index: Int, lat: Double, lon: Double,
        radiusM: Double, visits: Int, nightSeconds: Double
    ) {
        self.index = index
        self.lat = lat
        self.lon = lon
        self.radiusM = radiusM
        self.visits = visits
        self.nightSeconds = nightSeconds
    }
}

// MARK: - Inference

public enum PlaceInference {

    /// A stay point is a run of fixes whose spread stays under this. 100 m is
    /// about the accuracy of a cell-tower-driven fix indoors.
    public static let stayRadiusM = 100.0

    /// …for at least this long, which keeps a traffic light from registering
    /// as a place.
    public static let minDwellS = 600.0

    /// A run also ends when the fixes themselves stop. Without this, two
    /// visits to the same place on different days with nothing recorded in
    /// between read as one continuous stay, and a phone that was off all
    /// afternoon reads as having sat still all afternoon. Absence of evidence
    /// is not evidence of presence.
    public static let maxFixGapS = 1800.0

    public static let clusterEpsM = 100.0

    /// Three visits before somewhere counts as a place: two could be a
    /// coincidence.
    public static let minVisits = 3

    /// iOS region monitoring wants something nearer 200 m to fire reliably, so
    /// the measured radius describes the place and this describes the fence.
    public static let minGeofenceRadiusM = 150.0

    public static let nightStartHour = 2
    public static let nightEndHour = 5

    static let secondsPerDay = 86_400.0

    // MARK: Stay points

    /// Forward scan: hold an anchor, extend while everything stays near it.
    ///
    /// Anything that is not a stay point is, by elimination, transit — which
    /// matters downstream, because it means the app never has to detect
    /// movement, only its absence.
    public static func detectStayPoints(
        fixes: [LocationFix],
        radiusM: Double = stayRadiusM,
        minDwellS: Double = minDwellS,
        maxGapS: Double = maxFixGapS
    ) -> [StayPoint] {
        var points: [StayPoint] = []
        let n = fixes.count
        var i = 0

        while i < n {
            var j = i + 1
            while j < n,
                  Geo.haversineMetres(fixes[i].lat, fixes[i].lon, fixes[j].lat, fixes[j].lon) <= radiusM,
                  (fixes[j].t - fixes[j - 1].t) <= maxGapS {
                j += 1
            }

            let last = j - 1
            if last > i && (fixes[last].t - fixes[i].t) >= minDwellS {
                let run = fixes[i..<j]
                let count = Double(run.count)
                points.append(
                    StayPoint(
                        arrival: fixes[i].t,
                        departure: fixes[last].t,
                        lat: run.reduce(0) { $0 + $1.lat } / count,
                        lon: run.reduce(0) { $0 + $1.lon } / count
                    )
                )
                i = j
            } else {
                i += 1
            }
        }

        return points
    }

    // MARK: Clustering

    /// Single-link clustering over stay points, then a visit-count floor.
    ///
    /// DBSCAN with `minSamples = 1` reduces to exactly this, and single-link is
    /// easier to reason about: two stay points within eps are the same place,
    /// and sameness is transitive. The visit floor is what keeps a one-off
    /// errand from becoming a place.
    public static func clusterPlaces(
        stayPoints: [StayPoint],
        epsM: Double = clusterEpsM,
        minVisits: Int = minVisits
    ) -> [Place] {
        let n = stayPoints.count
        guard n > 0 else { return [] }

        var parent = Array(0..<n)

        func find(_ x: Int) -> Int {
            var x = x
            while parent[x] != x {
                parent[x] = parent[parent[x]]
                x = parent[x]
            }
            return x
        }

        func union(_ a: Int, _ b: Int) {
            let ra = find(a), rb = find(b)
            if ra != rb { parent[max(ra, rb)] = min(ra, rb) }
        }

        for a in 0..<n {
            for b in (a + 1)..<n {
                let d = Geo.haversineMetres(
                    stayPoints[a].lat, stayPoints[a].lon,
                    stayPoints[b].lat, stayPoints[b].lon
                )
                if d <= epsM { union(a, b) }
            }
        }

        var groups: [Int: [Int]] = [:]
        for i in 0..<n {
            groups[find(i), default: []].append(i)
        }

        // Ordered by first appearance, so a place's index is stable run to run.
        let roots = groups.keys.sorted { (groups[$0]!.min() ?? 0) < (groups[$1]!.min() ?? 0) }

        var places: [Place] = []
        for root in roots {
            let members = groups[root]!.map { stayPoints[$0] }
            guard members.count >= minVisits else { continue }

            let count = Double(members.count)
            let lat = members.reduce(0) { $0 + $1.lat } / count
            let lon = members.reduce(0) { $0 + $1.lon } / count
            let radius = members
                .map { Geo.haversineMetres(lat, lon, $0.lat, $0.lon) }
                .max() ?? 0

            places.append(
                Place(
                    index: places.count,
                    lat: lat,
                    lon: lon,
                    radiusM: radius,
                    visits: members.count,
                    nightSeconds: members.reduce(0) { $0 + nightOverlap($1) }
                )
            )
        }

        return places
    }

    /// Seconds of a stay that fall between 02:00 and 05:00, on any day it spans.
    public static func nightOverlap(_ stay: StayPoint) -> Double {
        var total = 0.0
        let firstDay = Int((stay.arrival / secondsPerDay).rounded(.down))
        let lastDay = Int((stay.departure / secondsPerDay).rounded(.down))

        guard firstDay <= lastDay else { return 0 }

        for day in firstDay...lastDay {
            let base = Double(day) * secondsPerDay
            let windowStart = base + Double(nightStartHour) * 3600
            let windowEnd = base + Double(nightEndHour) * 3600
            let overlap = min(stay.departure, windowEnd) - max(stay.arrival, windowStart)
            if overlap > 0 { total += overlap }
        }

        return total
    }

    // MARK: Labelling

    /// The cluster with the most 02:00–05:00 occupancy.
    ///
    /// Close to deterministic for anyone on a normal sleep schedule, and wrong
    /// for night-shift workers — which is why the user confirms it with one tap
    /// rather than being told.
    ///
    /// Returns `nil` when no place has any night occupancy at all, rather than
    /// guessing. A wrong home label poisons every judgement downstream.
    public static func homeIndex(places: [Place]) -> Int? {
        var best: Place?
        for place in places where place.nightSeconds > 0 {
            if best == nil || place.nightSeconds > best!.nightSeconds {
                best = place
            }
        }
        return best?.index
    }
}
