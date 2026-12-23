"""Focus — analysis over a real location history.

    pip install flask
    python3 web/app.py
    open http://127.0.0.1:5000

Feed it a location history and it runs the same inference the app would: finds
your places, picks home, then replays each evening against a declared window —
context twenty minutes before, prediction, decision, and how the hour scored.

The point is to find out whether any of this works on a real life before
building a phone app on top of it. If it can't find your home, nothing
downstream is worth writing.

Reads GPX, Google Takeout location history, and the project's own JSON.
Nothing is stored: the file is parsed in memory and dropped.
"""

from __future__ import annotations

import json
import os
import sys
import xml.etree.ElementTree as ET
from dataclasses import dataclass
from datetime import datetime, timezone
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from flask import Flask, jsonify, render_template, request

sys.path.insert(
    0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools", "reference")
)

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
    MAX_FIX_GAP_S,
    Fix,
    cluster_places,
    detect_stay_points,
    haversine_m,
    home_index,
)

app = Flask(__name__)
app.config["MAX_CONTENT_LENGTH"] = 64 * 1024 * 1024

# This is a local tool you edit while it runs, so pick up template changes
# without a restart. Jinja otherwise compiles once and caches for the process.
app.config["TEMPLATES_AUTO_RELOAD"] = True

WINDOW_MINUTES = 60          # the default a session gets if it names no length
MAX_WINDOW_MINUTES = 240     # a session longer than four hours is not a session
DECISION_LEAD_MIN = 20


# --------------------------------------------------------------------------
# Parsing
# --------------------------------------------------------------------------

class ParseError(Exception):
    pass


def parse(data: bytes, filename: str, timezone_name: str = "UTC") -> list[Fix]:
    """Read a trace into the model's frame: seconds from local midnight, day one.

    Timestamps in a location history are in UTC, whatever clock the person was
    reading at the time. The hour someone protects is a wall-clock hour, so the
    trace has to be moved into their zone before anything is measured against
    it -- otherwise "seven in the evening" in Santa Barbara is scored against
    three in the morning, and every window reads as missed.
    """
    name = filename.lower()
    if name.endswith(".gpx"):
        points = _parse_gpx(data)
    elif name.endswith(".json"):
        points = _parse_json(data)
    else:
        raise ParseError("Give me a .gpx or .json file.")

    if not points:
        raise ParseError("No location points found in that file.")

    try:
        zone = ZoneInfo(timezone_name)
    except (ZoneInfoNotFoundError, ValueError):
        raise ParseError(f"Don't know the time zone {timezone_name!r}.") from None

    # Each point arrives as naive UTC. Attach UTC, convert to the person's
    # zone, then drop the offset again: from here on the numbers are local
    # wall-clock, and DST is already accounted for per-day rather than by one
    # fixed offset across the whole history.
    local = [
        (dt.replace(tzinfo=timezone.utc).astimezone(zone).replace(tzinfo=None), lat, lon)
        for dt, lat, lon in points
    ]

    local.sort(key=lambda p: p[0])
    first = local[0][0]
    epoch = first.replace(hour=0, minute=0, second=0, microsecond=0)
    return [Fix(round((dt - epoch).total_seconds(), 3), lat, lon) for dt, lat, lon in local]


def _parse_gpx(data: bytes):
    try:
        root = ET.fromstring(data)
    except ET.ParseError as exc:
        raise ParseError(f"That GPX would not parse: {exc}") from None

    out = []
    for point in root.iter():
        if not point.tag.endswith("trkpt") and not point.tag.endswith("wpt"):
            continue
        lat, lon = point.get("lat"), point.get("lon")
        if lat is None or lon is None:
            continue
        stamp = next((c.text for c in point if c.tag.endswith("time")), None)
        if not stamp:
            continue
        try:
            dt = datetime.fromisoformat(stamp.replace("Z", "+00:00")).astimezone(timezone.utc)
        except ValueError:
            continue
        out.append((dt.replace(tzinfo=None), float(lat), float(lon)))
    return out


def _parse_json(data: bytes):
    try:
        blob = json.loads(data)
    except json.JSONDecodeError as exc:
        raise ParseError(f"That JSON would not parse: {exc}") from None

    # This project's own shape: t is seconds from midnight on day zero, so any
    # base date will do — the frame is relative either way.
    if isinstance(blob, dict) and "fixes" in blob:
        base = datetime(2000, 1, 1)
        return [
            (_from_offset(base, f["t"]), float(f["lat"]), float(f["lon"]))
            for f in blob["fixes"]
        ]

    # Google Takeout: {"locations": [{timestampMs|timestamp, latitudeE7, longitudeE7}]}
    if isinstance(blob, dict) and "locations" in blob:
        out = []
        for row in blob["locations"]:
            lat, lon = row.get("latitudeE7"), row.get("longitudeE7")
            if lat is None or lon is None:
                continue
            stamp = row.get("timestamp") or row.get("timestampMs")
            try:
                if isinstance(stamp, str):
                    dt = datetime.fromisoformat(stamp.replace("Z", "+00:00")).astimezone(timezone.utc).replace(tzinfo=None)
                else:
                    dt = datetime.utcfromtimestamp(int(stamp) / 1000)
            except (TypeError, ValueError):
                continue
            out.append((dt, lat / 1e7, lon / 1e7))
        return out

    raise ParseError("Unrecognised JSON. Expected a GPX file, Google Takeout, or {\"fixes\": [...]}.")


def _from_offset(base: datetime, seconds: float) -> datetime:
    from datetime import timedelta
    return base + timedelta(seconds=float(seconds))


# --------------------------------------------------------------------------
# Analysis
# --------------------------------------------------------------------------

@dataclass
class Evening:
    day: int
    probability: float
    decision: str
    outcome: str
    kept: int
    lit: list[bool]


def nearest_fix(fixes, t):
    best = None
    for f in fixes:
        if f.t <= t and (best is None or f.t > best.t):
            best = f
    return best


def analyse(fixes: list[Fix], start_hour: float):
    stays = detect_stay_points(fixes)
    places = cluster_places(stays)
    home = home_index(places)
    if home is None:
        return stays, places, None, []

    h = places[home]
    evenings: list[Evening] = []
    history, predictions = [], []
    prev_held = False

    days = int(max(f.t for f in fixes) // 86400) + 1
    for day in range(days):
        start = day * 86400 + start_hour * 3600
        at_decision = nearest_fix(fixes, start - DECISION_LEAD_MIN * 60)
        if at_decision is None:
            continue

        distance = haversine_m(at_decision.lat, at_decision.lon, h.lat, h.lon)
        is_at = distance <= h.geofence_radius_m
        bucket = "at" if is_at else ("near" if distance < 3000 else "far")
        motion = "still" if is_at else ("walking" if bucket == "near" else "vehicle")

        context = DecisionContext(is_at, bucket, motion, 0.0, prev_held, float(DECISION_LEAD_MIN))

        lit = []
        samples = []
        for minute in range(WINDOW_MINUTES):
            at = start + minute * 60
            f = nearest_fix(fixes, at)

            # A fix older than the gap rule is not evidence about this minute.
            # Without this a phone that was off all evening reads as having sat
            # wherever it last was, and a flat battery scores as a failure
            # instead of as nothing known.
            stale = f is None or (at - f.t) > MAX_FIX_GAP_S
            here = not stale and haversine_m(f.lat, f.lon, h.lat, h.lon) <= h.geofence_radius_m

            lit.append(here)
            samples.append(ContextSample(minute, here, False, stale))

        outcome, _ = classify_session(samples, False, WINDOW_MINUTES)

        beta = fit(history, HAND_SET_PRIOR) if history else HAND_SET_PRIOR
        p = predict(beta, context)
        bands = DecisionBands.for_user(predictions)
        predictions.append(p)

        evenings.append(
            Evening(day, p, decide(p, bands), outcome, sum(lit), lit)
        )

        if outcome != "indeterminate":
            history.append((context, outcome == "held"))
        prev_held = outcome == "held"

    return stays, places, home, evenings


# --------------------------------------------------------------------------
# Routes
# --------------------------------------------------------------------------

@app.get("/")
def index():
    return render_template("index.html")


@app.post("/analyse")
def run():
    upload = request.files.get("trace")
    if upload is None or not upload.filename:
        return render_template("index.html", error="Choose a file first."), 400

    try:
        start_hour = float(request.form.get("start_hour", 19))
    except ValueError:
        start_hour = 19.0

    zone = (request.form.get("timezone") or "UTC").strip() or "UTC"

    try:
        fixes = parse(upload.read(), upload.filename, zone)
    except ParseError as exc:
        return render_template("index.html", error=str(exc)), 400

    stays, places, home, evenings = analyse(fixes, start_hour)

    held = sum(1 for e in evenings if e.outcome == "held")
    return render_template(
        "result.html",
        fixes=len(fixes),
        stays=len(stays),
        places=places,
        home=home,
        evenings=evenings,
        held=held,
        start_hour=int(start_hour),
        end_hour=int(start_hour) + 1,
    )


# --------------------------------------------------------------------------
# Prototype
#
# The screens from the design, driven by the model rather than by fixed states.
# Every surface the prototype shows was chosen by the same code the phone app
# would run, so moving a slider is a test of the policy, not of the mockup.
# --------------------------------------------------------------------------

DISTANCES = ("at", "near", "far")
MOTIONS = ("still", "walking", "vehicle", "unknown")

# Which columns of the encoded feature vector each control feeds, so the
# prototype can tell which of its inputs the current coefficients actually use.
FEATURE_COLUMNS = {
    "distance": (1, 2, 3),
    "motion": (4, 5, 6),
    "app_minutes_30": (7,),
    "prev_held": (8,),
    "minutes_to_start": (9,),
}

SUPPRESSION_REASONS = (
    "already_notified_this_session",
    "window_already_open",
    "travelling",
    "public_holiday",
    "calendar_event_overlaps",
    "quiet_hours",
)


@app.get("/prototype")
def prototype():
    return render_template("prototype.html", window_minutes=WINDOW_MINUTES)


@app.post("/api/decide")
def api_decide():
    """What the app would do twenty minutes before a window opens."""
    body = request.get_json(silent=True)
    if not isinstance(body, dict):
        return jsonify(error="Send a JSON object."), 400

    distance = body.get("distance", "at")
    motion = body.get("motion", "still")
    if distance not in DISTANCES:
        return jsonify(error=f"distance must be one of {DISTANCES}"), 400
    if motion not in MOTIONS:
        return jsonify(error=f"motion must be one of {MOTIONS}"), 400

    try:
        app_minutes = float(body.get("app_minutes_30", 0.0))
        minutes_to_start = float(body.get("minutes_to_start", DECISION_LEAD_MIN))
    except (TypeError, ValueError):
        return jsonify(error="app_minutes_30 and minutes_to_start must be numbers."), 400

    context = DecisionContext(
        at_place=distance == "at",
        distance=distance,
        motion=motion,
        app_minutes_30=app_minutes,
        prev_held=bool(body.get("prev_held", False)),
        minutes_to_start=minutes_to_start,
    )

    # No fitted history in the prototype: the hand-set prior is what a new
    # install actually decides with, which is the case worth looking at.
    past = [float(p) for p in body.get("past_predictions", []) if isinstance(p, (int, float))]
    bands = DecisionBands.for_user(past)
    probability = predict(HAND_SET_PRIOR, context)

    asked = body.get("suppression") or {}
    state = SuppressionState(**{r: bool(asked.get(r, False)) for r in SUPPRESSION_REASONS})

    # Which inputs can move the answer at all. A fresh install carries the
    # hand-set prior, which weighs location and nothing else, so saying so is
    # more honest than offering controls that quietly do nothing.
    live = {
        name: any(HAND_SET_PRIOR[c] != 0.0 for c in columns)
        for name, columns in FEATURE_COLUMNS.items()
    }

    return jsonify(
        live_inputs=live,
        probability=round(probability, 4),
        decision=resolve(probability, bands, state),
        before_suppression=decide(probability, bands),
        suppressed=state.suppresses(),
        bands={
            "nudge_floor": round(bands.nudge_floor, 4),
            "on_track_floor": round(bands.on_track_floor, 4),
        },
        quantile_bands=len(past) >= 20,
    )


@app.post("/api/score")
def api_score():
    """How an hour scored, from the minute-by-minute record the band draws."""
    body = request.get_json(silent=True)
    if not isinstance(body, dict):
        return jsonify(error="Send a JSON object."), 400

    # A session is as long as it is: yoga at forty-five minutes and a gym hour
    # and a half are both normal, so the window length comes with the request.
    try:
        window = int(body.get("window_minutes", WINDOW_MINUTES))
    except (TypeError, ValueError):
        return jsonify(error="window_minutes must be a whole number."), 400
    if not 1 <= window <= MAX_WINDOW_MINUTES:
        return jsonify(error=f"window_minutes must be 1 to {MAX_WINDOW_MINUTES}."), 400

    minutes = body.get("minutes")
    if not isinstance(minutes, list) or not minutes:
        return jsonify(error="minutes must be a non-empty list."), 400
    if len(minutes) > window:
        return jsonify(error=f"At most {window} minutes for this window."), 400

    samples = []
    for i, minute in enumerate(minutes):
        if not isinstance(minute, dict):
            return jsonify(error="Each minute must be an object."), 400
        samples.append(
            ContextSample(
                offset_min=i,
                at_declared_place=bool(minute.get("at_place", False)),
                shielded_app_foreground=bool(minute.get("shielded_app", False)),
                unknown=bool(minute.get("unknown", False)),
            )
        )

    outcome, held_fraction = classify_session(
        samples, bool(body.get("shield_bypassed", False)), window
    )
    return jsonify(
        outcome=outcome,
        held_fraction=round(held_fraction, 4),
        # The same definition classify_session scores on: a minute is kept
        # only if it was both in place and clear of a shielded app. Counting
        # at_declared_place alone reads every minute as kept once place stops
        # being a signal.
        kept=sum(
            1
            for s in samples
            if s.at_declared_place and not s.shielded_app_foreground and not s.unknown
        ),
        usable=sum(1 for s in samples if not s.unknown),
    )


if __name__ == "__main__":
    app.run(host="127.0.0.1", port=int(os.environ.get("PORT", 5000)), debug=False)
