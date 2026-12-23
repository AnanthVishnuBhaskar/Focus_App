"""Exercise the prototype's routes and check them against the reference core.

The API has to agree with focus_reference exactly: the prototype is only worth
looking at if the surface it shows is the one the real policy picked.

    python3 tools/reference/check_prototype.py
"""

from __future__ import annotations

import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "..", "web"))
sys.path.insert(0, HERE)

from app import app  # noqa: E402
from focus_reference import (  # noqa: E402
    HAND_SET_PRIOR,
    ContextSample,
    DecisionBands,
    DecisionContext,
    SuppressionState,
    classify_session,
    predict,
    resolve,
)

failures: list[str] = []


def check(label: str, got, want) -> None:
    if got == want:
        print(f"  pass  {label}")
    else:
        print(f"  FAIL  {label}: got {got!r}, want {want!r}")
        failures.append(label)


client = app.test_client()

# ---------------------------------------------------------------- the page

print("\nThe page")
page = client.get("/prototype")
check("GET /prototype", page.status_code, 200)
body = page.get_data(as_text=True)
for screen in ("main", "declare", "window", "close", "history", "nudge", "shield"):
    check(f"screen {screen} present", f'data-screen="{screen}"' in body, True)
check("no stray Jinja", "{{" not in body, True)

# ----------------------------------------------------------- the decision

print("\nThe decision, against the reference")

SCENARIOS = [
    # at home, still, twenty minutes out, last one held
    {"distance": "at", "motion": "still", "minutes_to_start": 20, "app_minutes_30": 0, "prev_held": True},
    # at home but was on the apps
    {"distance": "at", "motion": "still", "minutes_to_start": 20, "app_minutes_30": 25, "prev_held": False},
    # a few minutes out, walking
    {"distance": "near", "motion": "walking", "minutes_to_start": 20, "app_minutes_30": 0, "prev_held": False},
    # a long way out, driving
    {"distance": "far", "motion": "vehicle", "minutes_to_start": 20, "app_minutes_30": 0, "prev_held": False},
    # a long way out with the hour nearly here
    {"distance": "far", "motion": "vehicle", "minutes_to_start": 5, "app_minutes_30": 10, "prev_held": False},
    # no idea where or how
    {"distance": "near", "motion": "unknown", "minutes_to_start": 45, "app_minutes_30": 3, "prev_held": True},
]

for s in SCENARIOS:
    response = client.post("/api/decide", json=s)
    check(f"{s['distance']}/{s['motion']} status", response.status_code, 200)
    got = response.get_json()

    context = DecisionContext(
        at_place=s["distance"] == "at",
        distance=s["distance"],
        motion=s["motion"],
        app_minutes_30=float(s["app_minutes_30"]),
        prev_held=s["prev_held"],
        minutes_to_start=float(s["minutes_to_start"]),
    )
    want_p = predict(HAND_SET_PRIOR, context)
    bands = DecisionBands()
    want_d = resolve(want_p, bands, SuppressionState())

    check(f"{s['distance']}/{s['motion']} probability", got["probability"], round(want_p, 4))
    check(f"{s['distance']}/{s['motion']} decision", got["decision"], want_d)
    print(f"        p={got['probability']:.3f} -> {got['decision']}")

# Every decision branch has to be reachable, or the prototype can't show them.
reached = set()
for s in SCENARIOS:
    reached.add(client.post("/api/decide", json=s).get_json()["decision"])
check("all three branches reachable", reached, {"on_track", "nudge", "offer_move"})

print("\nSuppression")
loud = {"distance": "far", "motion": "vehicle", "minutes_to_start": 20,
        "app_minutes_30": 0, "prev_held": False}
quiet = dict(loud, suppression={"travelling": True})
spoke = client.post("/api/decide", json=loud).get_json()
hushed = client.post("/api/decide", json=quiet).get_json()
check("speaks up when nothing suppresses", spoke["decision"] != "on_track", True)
check("silent when travelling", hushed["decision"], "on_track")
check("records what it would have done", hushed["before_suppression"], spoke["decision"])
check("same probability either way", hushed["probability"], spoke["probability"])

print("\nQuantile bands after twenty sessions")
past = [i / 100 for i in range(5, 85, 4)]  # 20 values
with_history = client.post("/api/decide", json=dict(loud, past_predictions=past)).get_json()
want_bands = DecisionBands.for_user(past)
check("switched to quantiles", with_history["quantile_bands"], True)
check("nudge floor", with_history["bands"]["nudge_floor"], round(want_bands.nudge_floor, 4))
check("on-track floor", with_history["bands"]["on_track_floor"], round(want_bands.on_track_floor, 4))

print("\nBad input")
check("not an object", client.post("/api/decide", json=[1, 2]).status_code, 400)
check("bad distance", client.post("/api/decide", json={"distance": "elsewhere"}).status_code, 400)
check("bad motion", client.post("/api/decide", json={"motion": "teleport"}).status_code, 400)
check("bad number", client.post("/api/decide", json={"app_minutes_30": "lots"}).status_code, 400)

# ------------------------------------------------------------ the scoring

print("\nScoring, against the reference")


# There is no place to be at any more, so at_place is true for every minute and
# a kept minute is one spent out of the apps you put away. True in these
# patterns means "left them alone".


def minutes(left_alone):
    return [
        {"at_place": True, "shielded_app": not ok, "unknown": False} for ok in left_alone
    ]


def expected(left_alone, bypassed=False, window=60):
    return classify_session(
        [ContextSample(i, True, not ok, False) for i, ok in enumerate(left_alone)],
        bypassed,
        window,
    )


CASES = {
    "left them alone all hour": [True] * 60,
    "two minutes of slipping": [i not in (30, 31) for i in range(60)],
    "in them the whole hour": [False] * 60,
    "reached for one at forty": [i < 40 for i in range(60)],
    "reached for one at twenty": [i < 20 for i in range(60)],
}

for label, present in CASES.items():
    response = client.post("/api/score", json={"minutes": minutes(present), "shield_bypassed": False})
    check(f"{label} status", response.status_code, 200)
    got = response.get_json()
    want_outcome, want_fraction = expected(present)
    check(f"{label} outcome", got["outcome"], want_outcome)
    check(f"{label} fraction", got["held_fraction"], round(want_fraction, 4))
    print(f"        {got['kept']}/60 -> {got['outcome']}")

print("\nPushing past the shield ends it however much was kept")
perfect = [True] * 60
pushed = client.post(
    "/api/score", json={"minutes": minutes(perfect), "shield_bypassed": True}
).get_json()
want_outcome, _ = expected(perfect, bypassed=True)
check("a clean hour, bypassed", pushed["outcome"], want_outcome)
check("still counts what was kept", pushed["kept"], 60)

print("\nMissed is unreachable without a place to be")
check("nothing scores missed", {outcome for outcome in (
    client.post("/api/score", json={"minutes": minutes(p)}).get_json()["outcome"]
    for p in CASES.values()
)} & {"missed"}, set())

print("\nA flat battery is not a failure")
half_dark = [
    {"at_place": True, "shielded_app": False, "unknown": i >= 30} for i in range(60)
]
dark = client.post("/api/score", json={"minutes": half_dark}).get_json()
check("held on the usable half", dark["outcome"], "held")
check("unknown minutes excluded", dark["usable"], 30)

print("\nSessions are not all an hour")

for length, reached in ((45, 0), (90, 10), (30, 12), (150, 20)):
    present = [i >= reached for i in range(length)]
    response = client.post(
        "/api/score",
        json={"minutes": minutes(present), "window_minutes": length},
    )
    check(f"{length}-minute session status", response.status_code, 200)
    got = response.get_json()
    want_outcome, want_fraction = expected(present, window=length)
    check(f"{length}-minute outcome", got["outcome"], want_outcome)
    check(f"{length}-minute fraction", got["held_fraction"], round(want_fraction, 4))
    print(f"        {got['kept']}/{length} -> {got['outcome']}")

check("zero length", client.post("/api/score", json={"minutes": minutes([True]), "window_minutes": 0}).status_code, 400)
check("longer than four hours", client.post("/api/score", json={"minutes": minutes([True]), "window_minutes": 241}).status_code, 400)
check(
    "more minutes than the window",
    client.post("/api/score", json={"minutes": minutes([True] * 50), "window_minutes": 45}).status_code,
    400,
)
check("window_minutes not a number", client.post("/api/score", json={"minutes": minutes([True]), "window_minutes": "an hour"}).status_code, 400)

print("\nBad input")
check("no minutes", client.post("/api/score", json={"minutes": []}).status_code, 400)
check("too many minutes", client.post("/api/score", json={"minutes": minutes([True] * 61)}).status_code, 400)
check("minutes not objects", client.post("/api/score", json={"minutes": [1, 2]}).status_code, 400)

# ------------------------------------------------------------------ done

print()
if failures:
    print(f"{len(failures)} failed: " + ", ".join(failures))
    sys.exit(1)
print("All checks passed.")
