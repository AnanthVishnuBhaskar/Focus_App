"""Write a synthetic fortnight of location history as GPX.

Not a substitute for a real trace -- it cannot tell you whether the model works
on a real life, because the life was written to suit the model. What it is good
for is exercising the whole pipeline end to end before you go looking for your
own data: place detection, home by night occupancy, the pre-window decision and
the completion rule, with enough variety that none of them is trivially right.

    python3 tools/reference/make_sample_gpx.py > sample-fortnight.gpx

Two weeks in Santa Barbara, Pacific time, with timestamps carrying a real
-08:00 offset so the time-zone handling is exercised rather than sidestepped.
"""

from __future__ import annotations

import math
import random
import sys
from datetime import datetime, timedelta, timezone

PACIFIC = timezone(timedelta(hours=-8))
START = datetime(2026, 11, 30, 0, 0, tzinfo=PACIFIC)  # a Monday

HOME = (34.4285, -119.7180)
WORK = (34.4000, -119.6700)      # about 5 km out: the "far" bucket
CAFE = (34.4250, -119.7050)      # about 1.2 km out: the "near" bucket

# Visited twice in the fortnight, which is under the three-visit floor, so it
# should never become a place. If it shows up in the output, the filter broke.
PLACES = {"home": HOME, "work": WORK, "cafe": CAFE}


def minutes(h: float, m: float = 0) -> int:
    return int(h * 60 + m)


# Each day is a list of (from_minute, to_minute, where). "move" segments
# interpolate, so stay detection sees travel rather than a teleport.
def weekday(evening: list[tuple[int, int, str]]) -> list[tuple[int, int, str]]:
    return [
        (0, minutes(7, 30), "home"),
        (minutes(7, 30), minutes(8), "move:home:work"),
        (minutes(8), minutes(17, 30), "work"),
    ] + evening


def weekend(day: list[tuple[int, int, str]]) -> list[tuple[int, int, str]]:
    return day


# The fortnight, written so each outcome the scorer can produce actually turns
# up: held, broken, missed and indeterminate.
DAYS: list[list[tuple[int, int, str]]] = [
    # Mon: straight home, whole hour kept
    weekday([(minutes(17, 30), minutes(18, 20), "move:work:home"), (minutes(18, 20), 1440, "home")]),
    # Tue: home later, still comfortably inside
    weekday([(minutes(17, 30), minutes(18, 50), "move:work:home"), (minutes(18, 50), 1440, "home")]),
    # Wed: café until well past seven -- never arrives in the grace period
    weekday([
        (minutes(17, 30), minutes(18), "move:work:cafe"),
        (minutes(18), minutes(19, 25), "cafe"),
        (minutes(19, 25), minutes(19, 35), "move:cafe:home"),
        (minutes(19, 35), 1440, "home"),
    ]),
    # Thu: home early, steps out for two minutes at the half hour
    weekday([
        (minutes(17, 30), minutes(18, 30), "move:work:home"),
        (minutes(18, 30), minutes(19, 30), "home"),
        (minutes(19, 30), minutes(19, 32), "move:home:cafe"),
        (minutes(19, 32), 1440, "home"),
    ]),
    # Fri
    weekday([(minutes(17, 30), minutes(18, 40), "move:work:home"), (minutes(18, 40), 1440, "home")]),
    # Sat: in all evening
    weekend([(0, 1440, "home")]),
    # Sun: out the whole evening
    weekend([
        (0, minutes(16), "home"),
        (minutes(16), minutes(16, 30), "move:home:work"),
        (minutes(16, 30), minutes(22), "work"),
        (minutes(22), minutes(22, 30), "move:work:home"),
        (minutes(22, 30), 1440, "home"),
    ]),
    # Mon
    weekday([(minutes(17, 30), minutes(18, 15), "move:work:home"), (minutes(18, 15), 1440, "home")]),
    # Tue: phone off from lunch until half eight -- nothing to score
    [
        (0, minutes(7, 30), "home"),
        (minutes(7, 30), minutes(8), "move:home:work"),
        (minutes(8), minutes(12), "work"),
        (minutes(20, 30), 1440, "home"),
    ],
    # Wed
    weekday([(minutes(17, 30), minutes(18, 35), "move:work:home"), (minutes(18, 35), 1440, "home")]),
    # Thu: kept late at work, home long after seven
    weekday([
        (minutes(17, 30), minutes(19, 30), "work"),
        (minutes(19, 30), minutes(19, 55), "move:work:home"),
        (minutes(19, 55), 1440, "home"),
    ]),
    # Fri: home in good time, leaves ten minutes before the end
    weekday([
        (minutes(17, 30), minutes(18, 45), "move:work:home"),
        (minutes(18, 45), minutes(19, 50), "home"),
        (minutes(19, 50), minutes(21), "cafe"),
        (minutes(21), 1440, "home"),
    ]),
    # Sat: second and last café visit, home just too late
    weekend([
        (0, minutes(17), "home"),
        (minutes(17), minutes(19), "move:home:cafe"),
        (minutes(19), minutes(19, 5), "cafe"),
        (minutes(19, 5), minutes(19, 12), "move:cafe:home"),
        (minutes(19, 12), 1440, "home"),
    ]),
    # Sun
    weekend([(0, 1440, "home")]),
]


def jitter(point: tuple[float, float], metres: float, rng: random.Random) -> tuple[float, float]:
    """Scatter a fix the way a real one scatters: a few tens of metres."""
    lat, lon = point
    dlat = rng.gauss(0, metres) / 111_320
    dlon = rng.gauss(0, metres) / (111_320 * math.cos(math.radians(lat)))
    return (lat + dlat, lon + dlon)


def sample_every(minute: int) -> int:
    """Dense around the window, sparse overnight. A real phone does the same."""
    if minutes(18) <= minute < minutes(21):
        return 1          # the decision and the hour itself
    if minutes(5) <= minute < minutes(24):
        return 5
    return 15             # overnight, still often enough to hold a stay together


def position(segment: tuple[int, int, str], minute: int, rng: random.Random):
    start, end, where = segment
    if not where.startswith("move:"):
        return jitter(PLACES[where], 25, rng)

    _, origin, destination = where.split(":")
    a, b = PLACES[origin], PLACES[destination]
    span = max(end - start, 1)
    t = (minute - start) / span
    moving = (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)
    return jitter(moving, 40, rng)


def build() -> list[tuple[datetime, float, float]]:
    rng = random.Random(20261130)   # fixed, so the file is reproducible
    points: list[tuple[datetime, float, float]] = []

    for day, segments in enumerate(DAYS):
        midnight = START + timedelta(days=day)
        for segment in segments:
            start, end, _ = segment
            minute = start
            while minute < end:
                lat, lon = position(segment, minute, rng)
                points.append((midnight + timedelta(minutes=minute), lat, lon))
                minute += sample_every(minute)

    points.sort(key=lambda p: p[0])
    return points


def main() -> None:
    points = build()
    out = sys.stdout

    out.write('<?xml version="1.0" encoding="UTF-8"?>\n')
    out.write('<gpx version="1.1" creator="focus-sample" xmlns="http://www.topografix.com/GPX/1/1">\n')
    out.write("  <trk>\n    <name>Synthetic fortnight, Santa Barbara</name>\n    <trkseg>\n")
    for when, lat, lon in points:
        out.write(
            f'      <trkpt lat="{lat:.6f}" lon="{lon:.6f}">'
            f"<time>{when.isoformat()}</time></trkpt>\n"
        )
    out.write("    </trkseg>\n  </trk>\n</gpx>\n")

    days = len(DAYS)
    print(f"{len(points)} points over {days} days", file=sys.stderr)


if __name__ == "__main__":
    main()
