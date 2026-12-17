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

from flask import Flask, render_template, request

sys.path.insert(
    0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools", "reference")
)

from focus_reference import (  # noqa: E402
    HAND_SET_PRIOR,
    ContextSample,
    DecisionBands,
    DecisionContext,
    classify_session,
    decide,
    fit,
    predict,
)
from place_reference import (  # noqa: E402
    Fix,
    cluster_places,
    detect_stay_points,
    haversine_m,
    home_index,
)

app = Flask(__name__)
app.config["MAX_CONTENT_LENGTH"] = 64 * 1024 * 1024

WINDOW_MINUTES = 60
DECISION_LEAD_MIN = 20


# --------------------------------------------------------------------------
# Parsing
# --------------------------------------------------------------------------

class ParseError(Exception):
    pass


def to_day_seconds(dt: datetime, epoch: datetime) -> float:
    """Seconds from local midnight on the first day seen.

    The whole model works in this frame, so a trace carries no timezone and no
    calendar past this point.
    """
    return (dt - epoch).total_seconds() + epoch.hour * 3600 + epoch.minute * 60 + epoch.second


def parse(data: bytes, filename: str) -> list[Fix]:
    name = filename.lower()
    if name.endswith(".gpx"):
        points = _parse_gpx(data)
    elif name.endswith(".json"):
        points = _parse_json(data)
    else:
        raise ParseError("Give me a .gpx or .json file.")

    if not points:
        raise ParseError("No location points found in that file.")

    points.sort(key=lambda p: p[0])
    first = points[0][0]
    epoch = first.replace(hour=0, minute=0, second=0, microsecond=0)
    return [Fix(round((dt - epoch).total_seconds(), 3), lat, lon) for dt, lat, lon in points]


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
            f = nearest_fix(fixes, start + minute * 60)
            here = bool(f) and haversine_m(f.lat, f.lon, h.lat, h.lon) <= h.geofence_radius_m
            lit.append(here)
            samples.append(ContextSample(minute, here, False, False))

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

    try:
        fixes = parse(upload.read(), upload.filename)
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


if __name__ == "__main__":
    app.run(host="127.0.0.1", port=int(os.environ.get("PORT", 5000)), debug=False)
