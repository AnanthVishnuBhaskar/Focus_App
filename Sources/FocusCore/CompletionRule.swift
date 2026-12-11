import Foundation

/// Decides how a window ended, from the context sampled during it.
///
/// Mirrors `classify_session` in `tools/reference/focus_reference.py`. The two
/// are checked against each other by `Tests/FocusCoreTests/Vectors.json`.
public enum CompletionRule {

    /// A session is Held at or above this share of kept samples. Eighty percent
    /// rather than a hundred: a bathroom break or an incoming call would
    /// otherwise mark almost every window broken.
    public static let heldFractionThreshold = 0.8

    /// Below this share of usable samples, no verdict is possible.
    public static let minUsableFraction = 0.5

    /// If the place was never reached inside this many minutes, the session was
    /// missed rather than broken — the distinction matters, because a miss says
    /// the user never started and a break says they started and lost it.
    public static let arrivalGraceMinutes = 10

    /// Classify a window.
    ///
    /// - Parameters:
    ///   - samples: one-minute samples; those outside the window are ignored.
    ///   - shieldBypassed: inferred from foreground use of a shielded app,
    ///     because iOS offers no way to ask whether a shield is in force.
    ///   - windowMinutes: the declared length of the window.
    public static func classify(
        samples: [ContextSample],
        shieldBypassed: Bool,
        windowMinutes: Int
    ) -> SessionVerdict {
        let inWindow = samples.filter { $0.offsetMin >= 0 && $0.offsetMin < windowMinutes }
        let usable = inWindow.filter { !$0.unknown }

        guard !inWindow.isEmpty else {
            return SessionVerdict(outcome: .indeterminate, heldFraction: 0)
        }

        let usableShare = Double(usable.count) / Double(inWindow.count)
        guard usableShare >= minUsableFraction else {
            return SessionVerdict(outcome: .indeterminate, heldFraction: 0)
        }

        let early = usable.filter { $0.offsetMin < arrivalGraceMinutes }
        if !early.isEmpty && !early.contains(where: { $0.atDeclaredPlace }) {
            return SessionVerdict(outcome: .missed, heldFraction: 0)
        }

        let kept = usable.filter { $0.atDeclaredPlace && !$0.shieldedAppForeground }
        let heldFraction = Double(kept.count) / Double(usable.count)

        if shieldBypassed || heldFraction < heldFractionThreshold {
            return SessionVerdict(outcome: .broken, heldFraction: heldFraction)
        }
        return SessionVerdict(outcome: .held, heldFraction: heldFraction)
    }
}
