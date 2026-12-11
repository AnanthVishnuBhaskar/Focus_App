import Foundation

/// How a window ended.
///
/// The app never claims to know whether the work happened — only whether the
/// conditions the user declared were kept. `held` means the window held, not
/// that anything was written.
public enum SessionOutcome: String, Codable, Sendable, CaseIterable {
    /// Declared context satisfied for at least `heldFractionThreshold` of the
    /// window, with no shielded app opened.
    case held

    /// The context fell short, or the shield was bypassed.
    case broken

    /// The declared place was never reached inside the arrival grace period.
    case missed

    /// Too little usable signal to judge. Kept in the user's history, excluded
    /// from training — a week of flat battery must teach the model nothing.
    case indeterminate

    /// Whether a session with this outcome may be used as a training label.
    public var isTrainable: Bool {
        self != .indeterminate
    }
}

/// One minute of observed context inside a window.
public struct ContextSample: Codable, Equatable, Sendable {
    /// Minutes from the window's scheduled start. Negative values sit in the
    /// watch hour and are ignored by the completion rule.
    public let offsetMin: Int

    public let atDeclaredPlace: Bool
    public let shieldedAppForeground: Bool

    /// No usable signal: a location gap, airplane mode, a flat battery.
    ///
    /// Unknown samples are excluded from the completion arithmetic entirely.
    /// They must never count against the user, because a missing signal is not
    /// a negative signal.
    public let unknown: Bool

    public init(
        offsetMin: Int,
        atDeclaredPlace: Bool,
        shieldedAppForeground: Bool = false,
        unknown: Bool = false
    ) {
        self.offsetMin = offsetMin
        self.atDeclaredPlace = atDeclaredPlace
        self.shieldedAppForeground = shieldedAppForeground
        self.unknown = unknown
    }
}

/// What the completion rule concluded, and the fraction it concluded it from.
public struct SessionVerdict: Equatable, Sendable {
    public let outcome: SessionOutcome

    /// Share of *usable* samples where the context was kept. Zero for `missed`
    /// and `indeterminate`, where the fraction carries no meaning.
    public let heldFraction: Double

    public init(outcome: SessionOutcome, heldFraction: Double) {
        self.outcome = outcome
        self.heldFraction = heldFraction
    }
}
