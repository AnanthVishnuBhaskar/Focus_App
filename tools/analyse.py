"""End-to-end harness: run the whole app's reasoning over a trace and report.

    python3 tools/analyse.py                  # synthetic fortnight, full report
    python3 tools/analyse.py --holdout        # simulate the phase-0 experiment
    python3 tools/analyse.py --trace mine.json

Needs nothing but Python 3.9+. No Swift, no Xcode, no upgrade — so the logic
can be exercised and argued with before any of it runs on a phone.

What it does, in order:
  1. infers places from location fixes, and picks home
  2. for each evening, builds the context twenty minutes before the window
  3. predicts, decides between silence / nudge / move, and scores the session
  4. refits the model nightly, the way the app would

A trace file is {"fixes": [{"t","lat","lon"}, ...]}, where t is seconds from
local midnight on day zero.
"""

from __future__ import annotations

import argparse
import json
import os
import random
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "reference"))

from focus_reference import (  # noqa: E402
    HAND_SET_PRIOR,
    ContextSample,
    DecisionBands,
    DecisionContext,
    SuppressionState,
    classify_session,
    decide,
    fit,
    predict,
    resolve,
)
from place_reference import (  # noqa: E402
    Fix,
    cluster_places,
    detect_stay_points,
    haversine_m,
    home_index,
)

WINDOW_START_H = 19
WINDOW_MINUTES = 60
DECISION_LEAD_MIN = 20


# --------------------------------------------------------------------------
# A trace to chew on, if none is given
# --------------------------------------------------------------------------

HOME = (34.4208, -119.6982)
WORK = (34.4140, -119.6870)

def synthetic_trace(days: int = 28, seed: int = 7) -> list[Fix]:
    """A month of evenings, some of which go wrong in realistic ways.

    Deliberately not uniform: the user is usually home by seven, late on
    Thursdays, and away entirely a couple of times.
    """
    rng = random.Random(seed)
    fixes: list[Fix] = []

    for day in range(days):
        weekday = day % 7
        fixes += _sit(HOME, day, 0, 8)
        if weekday < 5:
            fixes += _sit(WORK, day, 9, 17)

        # When they get home. Thursdays run late.
        if weekday == 3:
            home_at = rng.choice([19.4, 19.6, 20.2, 18.6])
        elif weekday >= 5:
            home_at = 17.0
        else:
            home_at = rng.choice([18.0, 18.2, 18.4, 18.7, 19.1])

        if day % 11 == 10:
            home_at = 22.0          # out for the evening

        fixes += _sit(HOME, day, home_at, 23.9)

    fixes.sort(key=lambda f: f.t)
    return fixes


def _sit(place, day, from_h, to_h, step_min=10):
    out, t = [], day * 86400 + from_h * 3600
    end = day * 86400 + to_h * 3600
    k = 0
    while t <= end:
        out.append(Fix(t, place[0] + ((k % 3) - 1) * 1e-5, place[1] + ((k % 2) - 0.5) * 2e-5))
        t += step_min * 60
        k += 1
    return out


# --------------------------------------------------------------------------
# Replaying an evening
# --------------------------------------------------------------------------

def at_place(fixes, t, place_lat, place_lon, radius_m):
    """Nearest fix at or before t, and whether it was at the place."""
    best = None
    for f in fixes:
        if f.t <= t and (best is None or f.t > best.t):
            best = f
    if best is None:
        return None, False
    d = haversine_m(best.lat, best.lon, place_lat, place_lon)
    return d, d <= radius_m


def evening(fixes, day, home_lat, home_lon, radius_m, prev_held):
    """Reconstruct the decision context and the session outcome for one day."""
    start = day * 86400 + WINDOW_START_H * 3600
    decide_at = start - DECISION_LEAD_MIN * 60

    distance, is_at = at_place(fixes, decide_at, home_lat, home_lon, radius_m)
    if distance is None:
        return None

    if is_at:
        bucket, motion = "at", "still"
    elif distance < 3000:
        bucket, motion = "near", "walking"
    else:
        bucket, motion = "far", "vehicle"

    context = DecisionContext(
        at_place=is_at,
        distance=bucket,
        motion=motion,
        app_minutes_30=0.0,
        prev_held=prev_held,
        minutes_to_start=float(DECISION_LEAD_MIN),
    )

    samples = []
    for minute in range(WINDOW_MINUTES):
        _, here = at_place(fixes, start + minute * 60, home_lat, home_lon, radius_m)
        samples.append(ContextSample(minute, here, False, False))

    outcome, fraction = classify_session(samples, False, WINDOW_MINUTES)
    return context, outcome, fraction


# --------------------------------------------------------------------------
# Report
# --------------------------------------------------------------------------

def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--trace", help="JSON file of fixes; omit for a synthetic month")
    ap.add_argument("--days", type=int, default=28)
    ap.add_argument("--holdout", action="store_true",
                    help="suppress the nudge on half the eligible evenings and compare")
    ap.add_argument("--seed", type=int, default=7)
    args = ap.parse_args()

    if args.trace:
        with open(args.trace) as fh:
            raw = json.load(fh)
        fixes = [Fix(f["t"], f["lat"], f["lon"]) for f in raw["fixes"]]
        fixes.sort(key=lambda f: f.t)
    else:
        fixes = synthetic_trace(args.days, args.seed)

    rule("Places")
    stays = detect_stay_points(fixes)
    places = cluster_places(stays)
    home = home_index(places)
    print(f"  {len(fixes)} fixes  ->  {len(stays)} stays  ->  {len(places)} places")
    for p in places:
        mark = "  <- home" if p.index == home else ""
        print(f"    place {p.index}: {p.visits:3d} visits   fence {p.geofence_radius_m:5.0f} m"
              f"   night {p.night_seconds / 3600:5.1f} h{mark}")

    if home is None:
        print("\n  No home could be identified, so there is nothing to judge against.")
        print("  The app would ask the user rather than guess.")
        return

    h = places[home]

    rule("Evenings")
    print(f"  {'day':>4} {'P(held)':>8} {'decision':>11} {'outcome':>14} {'kept':>6}")

    rng = random.Random(args.seed + 1)
    history, predictions = [], []
    prev_held = False
    counts = {"held": 0, "broken": 0, "missed": 0, "indeterminate": 0}
    arms = {True: [0, 0], False: [0, 0]}   # spoken-to -> [held, total]

    days = int(max(f.t for f in fixes) // 86400) + 1
    for day in range(days):
        result = evening(fixes, day, h.lat, h.lon, h.geofence_radius_m, prev_held)
        if result is None:
            continue
        context, outcome, fraction = result

        beta = fit(history, HAND_SET_PRIOR) if history else HAND_SET_PRIOR
        p = predict(beta, context)
        predictions.append(p)

        bands = DecisionBands.for_user(predictions[:-1])
        intended = decide(p, bands)

        # The holdout: on half the evenings where the app would have spoken,
        # it says nothing. Without this you cannot tell a model that predicts
        # misses from an app that prevents them.
        withheld = args.holdout and intended != "on_track" and rng.random() < 0.5
        state = SuppressionState(already_notified_this_session=withheld)
        final = resolve(p, bands, state)

        counts[outcome] += 1
        if outcome != "indeterminate":
            history.append((context, outcome == "held"))
            if intended != "on_track":
                spoken = final != "on_track"
                arms[spoken][1] += 1
                arms[spoken][0] += 1 if outcome == "held" else 0

        flag = " (withheld)" if withheld else ""
        print(f"  {day:>4} {p:8.3f} {final:>11} {outcome:>14} {fraction:6.2f}{flag}")
        prev_held = outcome == "held"

    rule("Summary")
    total = sum(counts.values())
    for name, n in counts.items():
        share = f"{100 * n / total:4.0f}%" if total else "   -"
        print(f"  {name:>14}: {n:3d}  {share}")

    if args.holdout:
        rule("Holdout")
        print("  Of the evenings where the app wanted to speak:")
        for spoken, label in ((True, "it spoke"), (False, "it was withheld")):
            held, n = arms[spoken]
            rate = f"{100 * held / n:4.0f}%" if n else "   -"
            print(f"    {label:>18}: {held:2d} held of {n:2d}   {rate}")
        a, b = arms[True], arms[False]
        if a[1] and b[1]:
            lift = (a[0] / a[1]) - (b[0] / b[1])
            print(f"\n  Difference: {100 * lift:+.0f} percentage points.")
            print("  On this synthetic trace the number means nothing — the data was not")
            print("  generated by anyone who responds to notifications. It is the shape of")
            print("  the phase-0 result, not the result.")


def rule(title: str) -> None:
    print(f"\n{title}\n" + "-" * 68)


if __name__ == "__main__":
    main()
