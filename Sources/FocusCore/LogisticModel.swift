import Foundation

/// Predicts the probability that a session will be Held, given the context
/// twenty minutes before it opens.
///
/// L2-penalised logistic regression where the penalty is centred on a
/// population prior rather than on zero. With forty training examples the model
/// is barely entitled to exist, so almost everything here is about keeping it
/// close to the prior until the user's own history earns a departure.
///
/// Mirrors `fit` and `predict` in `tools/reference/focus_reference.py`.
public struct LogisticModel: Equatable, Sendable {

    /// Probabilities are clamped to this range. At this sample size the model
    /// has no business being certain.
    public static let probabilityFloor = 0.05
    public static let probabilityCeiling = 0.95

    /// The prior carries weight `k`, the user's own history weight `n`, giving
    /// the personal fit `n / (n + k)` of the total.
    public static let shrinkageK = 20.0

    /// The prior shipped before any pilot data exists. It encodes exactly the
    /// phase-1 rule — strongly positive at the place, strongly negative far
    /// away, nothing else — so the model starts life *as* the rule and departs
    /// from it only where a user's own data earns the departure.
    public static let handSetPrior: [Double] = [
        0.0,   // intercept
        2.0,   // at_place
        -0.5,  // dist_near
        -2.0,  // dist_far
        0.0,   // motion_walking
        0.0,   // motion_vehicle
        0.0,   // motion_unknown
        0.0,   // app_minutes
        0.0,   // prev_held
        0.0    // minutes_to_start
    ]

    public let coefficients: [Double]

    public init(coefficients: [Double]) {
        precondition(
            coefficients.count == Features.count,
            "expected \(Features.count) coefficients, got \(coefficients.count)"
        )
        self.coefficients = coefficients
    }

    /// A model that has learned nothing yet.
    public static var prior: LogisticModel {
        LogisticModel(coefficients: handSetPrior)
    }

    public func probability(for context: DecisionContext) -> Double {
        let x = Features.encode(context)
        var z = 0.0
        for i in 0..<x.count {
            z += coefficients[i] * x[i]
        }
        return min(Self.probabilityCeiling, max(Self.probabilityFloor, Self.sigmoid(z)))
    }

    static func sigmoid(_ z: Double) -> Double {
        if z >= 0 {
            return 1.0 / (1.0 + exp(-z))
        }
        let e = exp(z)
        return e / (1.0 + e)
    }

    /// One labelled session.
    public struct TrainingRow: Equatable, Sendable {
        public let context: DecisionContext
        public let held: Bool

        public init(context: DecisionContext, held: Bool) {
            self.context = context
            self.held = held
        }
    }

    /// Fit by Newton / IRLS on `-loglik(beta) + (k/2)·‖beta − prior‖²`.
    ///
    /// Deterministic: the same history always gives the same model. Converges
    /// in about ten iterations; a 120×10 problem fits in well under a
    /// millisecond, so this runs nightly on charger without ceremony.
    ///
    /// With no rows it returns the prior unchanged.
    public static func fit(
        rows: [TrainingRow],
        prior: [Double] = handSetPrior,
        k: Double = shrinkageK,
        iterations: Int = 25
    ) -> LogisticModel {
        let p = Features.count
        var beta = prior

        guard !rows.isEmpty else {
            return LogisticModel(coefficients: beta)
        }

        let x = rows.map { Features.encode($0.context) }
        let y = rows.map { $0.held ? 1.0 : 0.0 }

        for _ in 0..<iterations {
            var gradient = (0..<p).map { k * (beta[$0] - prior[$0]) }
            var hessian = (0..<p).map { i in
                (0..<p).map { j in i == j ? k : 0.0 }
            }

            for (row, label) in zip(x, y) {
                var z = 0.0
                for i in 0..<p {
                    z += beta[i] * row[i]
                }
                let mu = sigmoid(z)
                let w = max(mu * (1.0 - mu), 1e-9)
                let residual = mu - label

                for a in 0..<p {
                    gradient[a] += row[a] * residual
                    for b in a..<p {
                        hessian[a][b] += row[a] * w * row[b]
                    }
                }
            }

            for a in 0..<p {
                for b in 0..<a {
                    hessian[a][b] = hessian[b][a]
                }
            }

            guard let step = solve(hessian, gradient) else { break }

            for i in 0..<p {
                beta[i] -= step[i]
            }
            let largestStep = step.map { abs($0) }.max() ?? 0
            if largestStep < 1e-10 { break }
        }

        return LogisticModel(coefficients: beta)
    }

    /// Gaussian elimination with partial pivoting. `nil` if singular.
    static func solve(_ a: [[Double]], _ b: [Double]) -> [Double]? {
        let n = b.count
        var m = (0..<n).map { a[$0] + [b[$0]] }

        for col in 0..<n {
            var pivot = col
            for r in col..<n where abs(m[r][col]) > abs(m[pivot][col]) {
                pivot = r
            }
            if abs(m[pivot][col]) < 1e-12 { return nil }
            m.swapAt(col, pivot)

            let pv = m[col][col]
            for r in (col + 1)..<n {
                let f = m[r][col] / pv
                if f == 0 { continue }
                for c in col...n {
                    m[r][c] -= f * m[col][c]
                }
            }
        }

        var x = [Double](repeating: 0, count: n)
        for col in stride(from: n - 1, through: 0, by: -1) {
            var s = m[col][n]
            for c in (col + 1)..<n {
                s -= m[col][c] * x[c]
            }
            x[col] = s / m[col][col]
        }
        return x
    }
}
