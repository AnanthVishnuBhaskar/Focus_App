import Foundation

/// How far the user is from the declared place.
public enum DistanceBucket: String, Codable, Sendable, CaseIterable {
    case at
    case near
    case far
}

/// Motion state as the OS reports it, reduced to what the model can use.
///
/// `unknown` is a level in its own right, never imputed: imputing it would turn
/// a dead battery into evidence about the user.
public enum MotionState: String, Codable, Sendable, CaseIterable {
    case still
    case walking
    case vehicle
    case unknown
}

/// Everything known twenty minutes before a window opens.
public struct DecisionContext: Codable, Equatable, Sendable {
    public let atPlace: Bool
    public let distance: DistanceBucket
    public let motion: MotionState

    /// Foreground minutes across the shielded set in the last thirty.
    public let appMinutes30: Double

    /// Whether the previous session for this intention was Held. The strongest
    /// single feature in the first month.
    public let prevHeld: Bool

    /// Minutes until the window opens. The decision can fire late, so this is
    /// not a constant.
    public let minutesToStart: Double

    public init(
        atPlace: Bool,
        distance: DistanceBucket,
        motion: MotionState,
        appMinutes30: Double,
        prevHeld: Bool,
        minutesToStart: Double
    ) {
        self.atPlace = atPlace
        self.distance = distance
        self.motion = motion
        self.appMinutes30 = appMinutes30
        self.prevHeld = prevHeld
        self.minutesToStart = minutesToStart
    }
}

/// The design matrix: nine columns plus an intercept.
///
/// Weekday is deliberately absent. Seven levels means six dummies — over half
/// the parameter budget at forty sessions — for an effect that lives on perhaps
/// two days. Weekday patterns are used by the slot-proposal logic instead,
/// which can simply count and needs no model.
public enum Features {

    public static let names = [
        "intercept",
        "at_place",
        "dist_near",
        "dist_far",
        "motion_walking",
        "motion_vehicle",
        "motion_unknown",
        "app_minutes",
        "prev_held",
        "minutes_to_start"
    ]

    public static var count: Int { names.count }

    // Fixed standardisation constants, so the encoding is reproducible across
    // devices and releases. They are not refitted per user: a column whose
    // meaning drifts between sessions would make the stored coefficients lie.
    static let appMinutesMean = 2.0
    static let appMinutesSD = 1.0
    static let minutesToStartMean = 20.0
    static let minutesToStartSD = 10.0

    public static func encode(_ context: DecisionContext) -> [Double] {
        [
            1.0,
            context.atPlace ? 1.0 : 0.0,
            context.distance == .near ? 1.0 : 0.0,
            context.distance == .far ? 1.0 : 0.0,
            context.motion == .walking ? 1.0 : 0.0,
            context.motion == .vehicle ? 1.0 : 0.0,
            context.motion == .unknown ? 1.0 : 0.0,
            (log1p(context.appMinutes30) - appMinutesMean) / appMinutesSD,
            context.prevHeld ? 1.0 : 0.0,
            (context.minutesToStart - minutesToStartMean) / minutesToStartSD
        ]
    }
}
