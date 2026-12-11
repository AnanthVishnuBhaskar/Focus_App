"""Generate the test vectors that Tests/FocusCoreTests asserts against.

Run:  python3 tools/reference/generate_vectors.py

Writes Tests/FocusCoreTests/Vectors.json. The Swift tests read that file, so the
Swift implementation is checked against numbers this reference actually produced
rather than numbers anyone guessed. Regenerate it only when the reference changes,
and expect the Swift tests to fail until Swift is brought back into line.
"""

from __future__ import annotations

import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from focus_reference import (  # noqa: E402
    HAND_SET_PRIOR,
    ContextSample,
    DecisionBands,
    DecisionContext,
    SuppressionState,
    classify_session,
    classify_session as _cs,
    decide,
    encode,
    fit,
    predict,
    resolve,
)

WINDOW = 60

# The Swift enum uses camelCase raw values; the reference uses snake_case.
# Translate here so the vectors file speaks the consumer's language.
DECISION_NAMES = {
    "on_track": "onTrack",
    "nudge": "nudge",
    "offer_move": "offerMove",
}


def _ctx_json(c: DecisionContext) -> dict:
    return {
        "atPlace": c.at_place,
        "distance": c.distance,
        "motion": c.motion,
        "appMinutes30": c.app_minutes_30,
        "prevHeld": c.prev_held,
        "minutesToStart": c.minutes_to_start,
    }


def minute_samples(place_pattern, shield_pattern=None, unknown_pattern=None):
    """Build 60 one-minute samples from per-minute predicates."""
    out = []
    for m in range(WINDOW):
        out.append(
            ContextSample(
                offset_min=m,
                at_declared_place=place_pattern(m),
                shielded_app_foreground=shield_pattern(m) if shield_pattern else False,
                unknown=unknown_pattern(m) if unknown_pattern else False,
            )
        )
    return out


def completion_cases():
    cases = []

    cases.append(
        {
            "name": "clean hour at the place",
            "samples": minute_samples(lambda m: True),
            "bypassed": False,
        }
    )
    cases.append(
        {
            "name": "two minutes away, still held",
            "samples": minute_samples(lambda m: m not in (30, 31)),
            "bypassed": False,
        }
    )
    cases.append(
        {
            "name": "out for a quarter of the hour, broken",
            "samples": minute_samples(lambda m: m < 45),
            "bypassed": False,
        }
    )
    cases.append(
        {
            "name": "present throughout but opened a shielded app",
            "samples": minute_samples(lambda m: True, lambda m: 20 <= m < 35),
            "bypassed": True,
        }
    )
    cases.append(
        {
            "name": "never arrived",
            "samples": minute_samples(lambda m: m >= 30),
            "bypassed": False,
        }
    )
    cases.append(
        {
            "name": "flat battery for most of it",
            "samples": minute_samples(lambda m: True, None, lambda m: m >= 20),
            "bypassed": False,
        }
    )
    cases.append(
        {
            "name": "brief gap, otherwise clean",
            "samples": minute_samples(lambda m: True, None, lambda m: 10 <= m < 20),
            "bypassed": False,
        }
    )

    out = []
    for c in cases:
        outcome, fraction = classify_session(c["samples"], c["bypassed"], WINDOW)
        out.append(
            {
                "name": c["name"],
                "samples": [
                    {
                        "offsetMin": s.offset_min,
                        "atDeclaredPlace": s.at_declared_place,
                        "shieldedAppForeground": s.shielded_app_foreground,
                        "unknown": s.unknown,
                    }
                    for s in c["samples"]
                ],
                "shieldBypassed": c["bypassed"],
                "windowMinutes": WINDOW,
                "expectedOutcome": outcome,
                "expectedHeldFraction": round(fraction, 10),
            }
        )
    return out


def ctx(at_place, distance, motion, app_minutes, prev_held, minutes_to_start=20.0):
    return DecisionContext(
        at_place=at_place,
        distance=distance,
        motion=motion,
        app_minutes_30=app_minutes,
        prev_held=prev_held,
        minutes_to_start=minutes_to_start,
    )


# A fixed, deterministic pilot history. Not random: the point is reproducibility.
PILOT = [
    (ctx(True, "at", "still", 0.0, True), True),
    (ctx(True, "at", "still", 2.0, True), True),
    (ctx(True, "at", "still", 12.0, False), True),
    (ctx(True, "at", "walking", 1.0, True), True),
    (ctx(False, "near", "walking", 3.0, True), True),
    (ctx(False, "near", "vehicle", 0.0, True), True),
    (ctx(False, "near", "still", 18.0, False), False),
    (ctx(False, "far", "vehicle", 0.0, True), False),
    (ctx(False, "far", "vehicle", 6.0, False), False),
    (ctx(False, "far", "unknown", 0.0, False), False),
    (ctx(True, "at", "still", 25.0, False), False),
    (ctx(False, "near", "walking", 20.0, False), False),
    (ctx(True, "at", "still", 0.0, False), True),
    (ctx(True, "at", "still", 4.0, True), True),
    (ctx(False, "far", "vehicle", 2.0, True), False),
    (ctx(False, "near", "walking", 0.0, True), True),
    (ctx(True, "at", "walking", 9.0, False), True),
    (ctx(False, "far", "still", 30.0, False), False),
    (ctx(True, "at", "still", 1.0, True), True),
    (ctx(False, "near", "vehicle", 5.0, False), False),
]

PROBE = [
    ("home and settled", ctx(True, "at", "still", 0.0, True)),
    ("home but deep in a feed", ctx(True, "at", "still", 40.0, True)),
    ("walking, nearly there", ctx(False, "near", "walking", 2.0, True)),
    ("in a car, far out", ctx(False, "far", "vehicle", 0.0, False)),
    ("no signal, far out", ctx(False, "far", "unknown", 0.0, False)),
    ("late decision, at home", ctx(True, "at", "still", 0.0, True, 5.0)),
]


def main() -> None:
    fitted = fit(PILOT, HAND_SET_PRIOR)

    vectors = {
        "note": "Generated by tools/reference/generate_vectors.py. Do not hand-edit.",
        "completion": completion_cases(),
        "probes": [
            {
                "name": name,
                "context": _ctx_json(c),
                "columns": [round(v, 10) for v in encode(c)],
                "priorProbability": round(predict(HAND_SET_PRIOR, c), 10),
                "fittedProbability": round(predict(fitted, c), 10),
            }
            for name, c in PROBE
        ],
        "pilot": [
            dict(_ctx_json(c), held=held) for c, held in PILOT
        ],
        "fittedCoefficients": [round(b, 8) for b in fitted],
        "emptyFitReturnsPrior": [round(b, 10) for b in fit([], HAND_SET_PRIOR)],
        "bands": _band_cases(),
        "decisions": _decision_cases(),
    }

    out_dir = os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "..", "..",
        "Tests", "FocusCoreTests",
    )
    os.makedirs(out_dir, exist_ok=True)
    path = os.path.abspath(os.path.join(out_dir, "Vectors.json"))
    with open(path, "w") as fh:
        json.dump(vectors, fh, indent=2)
        fh.write("\n")

    print(f"wrote {path}")
    print("\nfitted coefficients (prior -> fitted):")
    from focus_reference import FEATURE_NAMES

    for name, p, b in zip(FEATURE_NAMES, HAND_SET_PRIOR, fitted):
        print(f"  {name:>18}  {p:+7.3f} -> {b:+8.4f}")
    print("\npredictions:")
    for name, c in PROBE:
        print(
            f"  {name:>26}  prior {predict(HAND_SET_PRIOR, c):.3f}"
            f"   fitted {predict(fitted, c):.3f}"
        )
    print("\ncompletion:")
    for case in vectors["completion"]:
        print(
            f"  {case['name']:>42}  {case['expectedOutcome']:>13}"
            f"  held={case['expectedHeldFraction']:.4f}"
        )


def _band_cases():
    history_20 = [0.05 * i + 0.02 for i in range(20)]
    few = [0.4, 0.8, 0.6]
    return [
        {
            "name": "fewer than twenty sessions keeps the fixed bands",
            "history": few,
            "nudgeFloor": DecisionBands.for_user(few).nudge_floor,
            "onTrackFloor": DecisionBands.for_user(few).on_track_floor,
        },
        {
            "name": "twenty sessions switches to the user's own quantiles",
            "history": [round(v, 10) for v in history_20],
            "nudgeFloor": round(DecisionBands.for_user(history_20).nudge_floor, 10),
            "onTrackFloor": round(DecisionBands.for_user(history_20).on_track_floor, 10),
        },
    ]


def _decision_cases():
    fixed = DecisionBands()
    cases = [
        ("well above the bar", 0.92, SuppressionState(), "on_track"),
        ("just above the bar", 0.70, SuppressionState(), "on_track"),
        ("marginal", 0.55, SuppressionState(), "nudge"),
        ("just inside the nudge band", 0.30, SuppressionState(), "nudge"),
        ("clearly not happening", 0.18, SuppressionState(), "offer_move"),
        (
            "marginal but already notified",
            0.55,
            SuppressionState(already_notified_this_session=True),
            "on_track",
        ),
        (
            "would offer a move, but they are travelling",
            0.10,
            SuppressionState(travelling=True),
            "on_track",
        ),
        (
            "window already open, never speak",
            0.05,
            SuppressionState(window_already_open=True),
            "on_track",
        ),
    ]
    out = []
    for name, p, state, expected in cases:
        got = resolve(p, fixed, state)
        assert got == expected, f"{name}: expected {expected}, got {got}"
        out.append(
            {
                "name": name,
                "probability": p,
                "alreadyNotified": state.already_notified_this_session,
                "windowAlreadyOpen": state.window_already_open,
                "travelling": state.travelling,
                "publicHoliday": state.public_holiday,
                "calendarEventOverlaps": state.calendar_event_overlaps,
                "quietHours": state.quiet_hours,
                "expected": DECISION_NAMES[got],
            }
        )
    return out


if __name__ == "__main__":
    main()
