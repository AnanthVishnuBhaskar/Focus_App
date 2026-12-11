"""Reference implementation of the Focus app's decision numerics.

This is the executable specification. It exists so the Swift in Sources/FocusCore
can be checked against numbers that were actually computed rather than numbers
that were guessed, and so the population prior can be fitted from pilot data
before any of it ships.

Three pieces, matching the spec:
  1. the completion rule       -> Held / Broken / Missed / Indeterminate
  2. the prior-centred fit     -> logistic regression shrunk toward a population prior
  3. the pre-window decision   -> silence / nudge / move offer

No third-party dependencies: this must run anywhere, including CI.
"""

from __future__ import annotations

import math
from dataclasses import dataclass, field
from typing import Sequence


# --------------------------------------------------------------------------
# 1. The completion rule
# --------------------------------------------------------------------------

HELD_FRACTION_THRESHOLD = 0.8
MIN_USABLE_FRACTION = 0.5
ARRIVAL_GRACE_MINUTES = 10


@dataclass(frozen=True)
class ContextSample:
    """One minute of observed context inside a window."""

    offset_min: int            # minutes from scheduled_start
    at_declared_place: bool
    shielded_app_foreground: bool = False
    unknown: bool = False      # no usable signal: gap, airplane mode, flat battery


def classify_session(
    samples: Sequence[ContextSample],
    shield_bypassed: bool,
    window_minutes: int,
) -> tuple[str, float]:
    """Return (outcome, held_fraction).

    held_fraction counts only usable samples. Unknown samples are excluded from
    both numerator and denominator, so a flat battery never reads as a failure.
    """
    in_window = [s for s in samples if 0 <= s.offset_min < window_minutes]
    usable = [s for s in in_window if not s.unknown]

    if not in_window or len(usable) / len(in_window) < MIN_USABLE_FRACTION:
        return ("indeterminate", 0.0)

    # Never arrived: no usable sample inside the grace period puts them in place.
    early = [s for s in usable if s.offset_min < ARRIVAL_GRACE_MINUTES]
    if early and not any(s.at_declared_place for s in early):
        return ("missed", 0.0)

    kept = [s for s in usable if s.at_declared_place and not s.shielded_app_foreground]
    held_fraction = len(kept) / len(usable)

    if shield_bypassed or held_fraction < HELD_FRACTION_THRESHOLD:
        return ("broken", held_fraction)
    return ("held", held_fraction)


# --------------------------------------------------------------------------
# 2. Features and the prior-centred fit
# --------------------------------------------------------------------------

# Nine columns plus an intercept. Weekday is deliberately absent: six dummies for
# an effect that lives on two days is more than the parameter budget allows.
FEATURE_NAMES = [
    "intercept",
    "at_place",
    "dist_near",        # 'at' is the reference level
    "dist_far",
    "motion_walking",   # 'still' is the reference level
    "motion_vehicle",
    "motion_unknown",
    "app_minutes",      # log1p then standardised
    "prev_held",
    "minutes_to_start",  # standardised
]

APP_MINUTES_MEAN = 2.0   # of log1p(minutes); fixed so encoding is reproducible
APP_MINUTES_SD = 1.0
MINUTES_TO_START_MEAN = 20.0
MINUTES_TO_START_SD = 10.0

PROB_FLOOR = 0.05
PROB_CEILING = 0.95
SHRINKAGE_K = 20.0


@dataclass(frozen=True)
class DecisionContext:
    """What is known twenty minutes before a window opens."""

    at_place: bool
    distance: str          # "at" | "near" | "far"
    motion: str            # "still" | "walking" | "vehicle" | "unknown"
    app_minutes_30: float
    prev_held: bool
    minutes_to_start: float


def encode(ctx: DecisionContext) -> list[float]:
    return [
        1.0,
        1.0 if ctx.at_place else 0.0,
        1.0 if ctx.distance == "near" else 0.0,
        1.0 if ctx.distance == "far" else 0.0,
        1.0 if ctx.motion == "walking" else 0.0,
        1.0 if ctx.motion == "vehicle" else 0.0,
        1.0 if ctx.motion == "unknown" else 0.0,
        (math.log1p(ctx.app_minutes_30) - APP_MINUTES_MEAN) / APP_MINUTES_SD,
        1.0 if ctx.prev_held else 0.0,
        (ctx.minutes_to_start - MINUTES_TO_START_MEAN) / MINUTES_TO_START_SD,
    ]


def sigmoid(z: float) -> float:
    if z >= 0:
        return 1.0 / (1.0 + math.exp(-z))
    e = math.exp(z)
    return e / (1.0 + e)


# The hand-set prior that ships before any pilot data exists. It encodes exactly
# the phase-1 rule: strongly positive at the place, strongly negative far away,
# nothing else. The model therefore starts life as the rule.
HAND_SET_PRIOR: list[float] = [0.0, 2.0, -0.5, -2.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]


def predict(beta: Sequence[float], ctx: DecisionContext) -> float:
    z = sum(b * x for b, x in zip(beta, encode(ctx)))
    return min(PROB_CEILING, max(PROB_FLOOR, sigmoid(z)))


def shrinkage_lambda(n: int, k: float = SHRINKAGE_K) -> float:
    """Penalty weight giving personal weight n / (n + k).

    With n observations the personal fit should carry n / (n + k) of the weight,
    so the prior carries k. Expressed as an L2 penalty centred on the prior,
    that is a weight of k.
    """
    return k


def fit(
    rows: Sequence[tuple[DecisionContext, bool]],
    prior: Sequence[float],
    k: float = SHRINKAGE_K,
    iterations: int = 25,
) -> list[float]:
    """Newton / IRLS on the penalised negative log-likelihood.

    Objective: -loglik(beta) + (k/2) * ||beta - prior||^2
    Deterministic, and with no rows at all it returns the prior unchanged.
    """
    p = len(FEATURE_NAMES)
    beta = list(prior)
    if not rows:
        return beta

    X = [encode(ctx) for ctx, _ in rows]
    y = [1.0 if held else 0.0 for _, held in rows]

    for _ in range(iterations):
        # gradient = X'(mu - y) + k (beta - prior)
        grad = [k * (beta[j] - prior[j]) for j in range(p)]
        # hessian = X' W X + k I
        hess = [[k if i == j else 0.0 for j in range(p)] for i in range(p)]

        for xi, yi in zip(X, y):
            z = sum(b * v for b, v in zip(beta, xi))
            mu = sigmoid(z)
            w = max(mu * (1.0 - mu), 1e-9)
            r = mu - yi
            for a in range(p):
                grad[a] += xi[a] * r
                for b_ in range(a, p):
                    hess[a][b_] += xi[a] * w * xi[b_]
        for a in range(p):
            for b_ in range(a):
                hess[a][b_] = hess[b_][a]

        step = _solve(hess, grad)
        if step is None:
            break
        beta = [beta[j] - step[j] for j in range(p)]
        if max(abs(s) for s in step) < 1e-10:
            break

    return beta


def _solve(a: list[list[float]], b: list[float]) -> list[float] | None:
    """Gaussian elimination with partial pivoting. Returns None if singular."""
    n = len(b)
    m = [row[:] + [b[i]] for i, row in enumerate(a)]

    for col in range(n):
        pivot = max(range(col, n), key=lambda r: abs(m[r][col]))
        if abs(m[pivot][col]) < 1e-12:
            return None
        m[col], m[pivot] = m[pivot], m[col]
        pv = m[col][col]
        for r in range(col + 1, n):
            f = m[r][col] / pv
            if f == 0.0:
                continue
            for c in range(col, n + 1):
                m[r][c] -= f * m[col][c]

    x = [0.0] * n
    for col in range(n - 1, -1, -1):
        s = m[col][n] - sum(m[col][c] * x[c] for c in range(col + 1, n))
        x[col] = s / m[col][col]
    return x


# --------------------------------------------------------------------------
# 3. The pre-window decision
# --------------------------------------------------------------------------

NUDGE_FLOOR = 0.3
ON_TRACK_FLOOR = 0.7
QUANTILE_SWITCH_AFTER = 20


@dataclass
class DecisionBands:
    """Fixed bands until there is enough history, then the user's own quantiles."""

    nudge_floor: float = NUDGE_FLOOR
    on_track_floor: float = ON_TRACK_FLOOR

    @staticmethod
    def for_user(past_predictions: Sequence[float]) -> "DecisionBands":
        n = len(past_predictions)
        if n < QUANTILE_SWITCH_AFTER:
            return DecisionBands()
        s = sorted(past_predictions)
        return DecisionBands(
            nudge_floor=_quantile(s, 0.10),
            on_track_floor=_quantile(s, 0.25),
        )


def _quantile(sorted_values: Sequence[float], q: float) -> float:
    """Linear interpolation between order statistics (numpy's default method)."""
    if not sorted_values:
        return 0.0
    if len(sorted_values) == 1:
        return sorted_values[0]
    pos = q * (len(sorted_values) - 1)
    lo = math.floor(pos)
    hi = math.ceil(pos)
    if lo == hi:
        return sorted_values[int(pos)]
    frac = pos - lo
    return sorted_values[lo] * (1.0 - frac) + sorted_values[hi] * frac


def decide(probability: float, bands: DecisionBands) -> str:
    """One of: on_track (say nothing) | nudge | offer_move."""
    if probability >= bands.on_track_floor:
        return "on_track"
    if probability >= bands.nudge_floor:
        return "nudge"
    return "offer_move"


@dataclass
class SuppressionState:
    """Reasons the app must stay quiet, checked before anything is sent."""

    already_notified_this_session: bool = False
    window_already_open: bool = False
    travelling: bool = False
    public_holiday: bool = False
    calendar_event_overlaps: bool = False
    quiet_hours: bool = False

    def suppresses(self) -> bool:
        return any(
            [
                self.already_notified_this_session,
                self.window_already_open,
                self.travelling,
                self.public_holiday,
                self.calendar_event_overlaps,
                self.quiet_hours,
            ]
        )


def resolve(probability: float, bands: DecisionBands, state: SuppressionState) -> str:
    """The whole decision: bands first, then every reason to stay silent."""
    outcome = decide(probability, bands)
    if outcome == "on_track":
        return "on_track"
    return "on_track" if state.suppresses() else outcome
