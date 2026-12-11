import Foundation

/// What the app does twenty minutes before a window opens.
public enum PreWindowDecision: String, Codable, Sendable, CaseIterable {
    /// Say nothing. The common case, and the one the design optimises for.
    case onTrack

    /// One notification naming the window and the obstacle.
    case nudge

    /// Propose a later start, one tap to accept.
    case offerMove
}

/// The probability bands that choose between the three.
///
/// Fixed until there is enough history, then the user's own quantiles — which
/// sidesteps per-user calibration being impossible at forty sessions. Someone
/// whose sessions succeed nine times in ten needs a higher bar for a nudge
/// than someone at four in ten, and quantiles give that for free.
public struct DecisionBands: Equatable, Sendable {
    public let nudgeFloor: Double
    public let onTrackFloor: Double

    public static let defaultNudgeFloor = 0.3
    public static let defaultOnTrackFloor = 0.7

    /// Below this many past predictions, the fixed bands stand.
    public static let quantileSwitchAfter = 20

    public init(
        nudgeFloor: Double = defaultNudgeFloor,
        onTrackFloor: Double = defaultOnTrackFloor
    ) {
        self.nudgeFloor = nudgeFloor
        self.onTrackFloor = onTrackFloor
    }

    /// Bands for a user, given every probability the model has predicted for
    /// them so far. Speaks on roughly their worst quarter of occasions.
    public static func forUser(pastPredictions: [Double]) -> DecisionBands {
        guard pastPredictions.count >= quantileSwitchAfter else {
            return DecisionBands()
        }
        let sorted = pastPredictions.sorted()
        return DecisionBands(
            nudgeFloor: quantile(sorted, 0.10),
            onTrackFloor: quantile(sorted, 0.25)
        )
    }

    /// Linear interpolation between order statistics.
    static func quantile(_ sorted: [Double], _ q: Double) -> Double {
        if sorted.isEmpty { return 0 }
        if sorted.count == 1 { return sorted[0] }
        let pos = q * Double(sorted.count - 1)
        let lo = Int(pos.rounded(.down))
        let hi = Int(pos.rounded(.up))
        if lo == hi { return sorted[lo] }
        let frac = pos - Double(lo)
        return sorted[lo] * (1.0 - frac) + sorted[hi] * frac
    }
}

/// Every reason the app must stay quiet, checked after the bands and before
/// anything is sent.
///
/// `windowAlreadyOpen` is the one that matters most: nothing is ever sent after
/// the window opens. A lost session is past saving, and saying so only costs
/// trust.
public struct SuppressionState: Equatable, Sendable {
    public var alreadyNotifiedThisSession: Bool
    public var windowAlreadyOpen: Bool
    public var travelling: Bool
    public var publicHoliday: Bool
    public var calendarEventOverlaps: Bool
    public var quietHours: Bool

    public init(
        alreadyNotifiedThisSession: Bool = false,
        windowAlreadyOpen: Bool = false,
        travelling: Bool = false,
        publicHoliday: Bool = false,
        calendarEventOverlaps: Bool = false,
        quietHours: Bool = false
    ) {
        self.alreadyNotifiedThisSession = alreadyNotifiedThisSession
        self.windowAlreadyOpen = windowAlreadyOpen
        self.travelling = travelling
        self.publicHoliday = publicHoliday
        self.calendarEventOverlaps = calendarEventOverlaps
        self.quietHours = quietHours
    }

    public var suppresses: Bool {
        alreadyNotifiedThisSession
            || windowAlreadyOpen
            || travelling
            || publicHoliday
            || calendarEventOverlaps
            || quietHours
    }
}

public enum DecisionPolicy {

    /// The bands alone, before suppression.
    public static func decide(probability: Double, bands: DecisionBands) -> PreWindowDecision {
        if probability >= bands.onTrackFloor { return .onTrack }
        if probability >= bands.nudgeFloor { return .nudge }
        return .offerMove
    }

    /// The whole decision: bands, then every reason to stay silent.
    ///
    /// Suppression collapses to `.onTrack` rather than to a separate state,
    /// because from the user's side a suppressed nudge and a session that never
    /// needed one are the same thing: silence.
    public static func resolve(
        probability: Double,
        bands: DecisionBands,
        suppression: SuppressionState
    ) -> PreWindowDecision {
        let decision = decide(probability: probability, bands: bands)
        if decision == .onTrack { return .onTrack }
        return suppression.suppresses ? .onTrack : decision
    }
}
