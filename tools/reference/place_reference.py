"""Reference implementation of place inference.

The app never asks where you are in so many words. It takes a sparse, irregular
trickle of location fixes and works out, over weeks, that there are perhaps four
places in your life — then registers a geofence on each so the OS does the
waking from then on.

Three stages, matching the spec:
  1. stay points   -- runs of fixes that did not go anywhere, for long enough
  2. clustering    -- stay points on different days that are the same place
  3. labelling     -- which cluster is home

Time is seconds from local midnight on day zero, so the hour of day is a
modulus and no calendar or time zone is involved. The app converts with
Calendar; the arithmetic under test stays pure.

No third-party dependencies.
"""

from __future__ import annotations

import math
from dataclasses import dataclass
from typing import Sequence

EARTH_RADIUS_M = 6_371_000.0

# A stay point is a run of fixes whose spread stays under this, for at least
# this long. 100 m is about the accuracy of a cell-tower-driven fix indoors;
# 10 minutes keeps a traffic light from registering as a place.
STAY_RADIUS_M = 100.0
MIN_DWELL_S = 600.0

# A run also ends when the fixes themselves stop. Without this, two visits to
# the same place on different days with nothing recorded in between read as one
# continuous stay — and a phone that was off all afternoon reads as having sat
# still all afternoon. Absence of evidence is not evidence of presence, so the
# gap ends the run and whatever follows starts a new one.
MAX_FIX_GAP_S = 1800.0

# Clustering. Three visits before somewhere counts as a place in your life:
# two could be a coincidence.
CLUSTER_EPS_M = 100.0
MIN_VISITS = 3

# Home is the cluster you are at in the small hours.
NIGHT_START_H = 2
NIGHT_END_H = 5

# A cluster's measured radius is often a few metres, or zero when every visit
# lands on the same spot. Registering a geofence that tight would mean missing
# the exit entirely: iOS region monitoring wants something nearer 200 m to fire
# reliably. So the measured radius describes the place, and this describes the
# fence drawn around it.
MIN_GEOFENCE_RADIUS_M = 150.0

SECONDS_PER_DAY = 86_400.0


@dataclass(frozen=True)
class Fix:
    """One location sample. `t` is seconds from local midnight on day zero."""

    t: float
    lat: float
    lon: float


@dataclass(frozen=True)
class StayPoint:
    arrival: float
    departure: float
    lat: float
    lon: float

    @property
    def duration(self) -> float:
        return self.departure - self.arrival


@dataclass(frozen=True)
class Place:
    index: int
    lat: float
    lon: float
    radius_m: float
    visits: int
    night_seconds: float

    @property
    def geofence_radius_m(self) -> float:
        """What to hand the OS, as opposed to what was measured."""
        return max(self.radius_m, MIN_GEOFENCE_RADIUS_M)


def haversine_m(a_lat: float, a_lon: float, b_lat: float, b_lon: float) -> float:
    p1, p2 = math.radians(a_lat), math.radians(b_lat)
    dp = p2 - p1
    dl = math.radians(b_lon - a_lon)
    h = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * EARTH_RADIUS_M * math.asin(min(1.0, math.sqrt(h)))


# --------------------------------------------------------------------------
# 1. Stay points
# --------------------------------------------------------------------------

def detect_stay_points(
    fixes: Sequence[Fix],
    radius_m: float = STAY_RADIUS_M,
    min_dwell_s: float = MIN_DWELL_S,
    max_gap_s: float = MAX_FIX_GAP_S,
) -> list[StayPoint]:
    """Forward scan: hold an anchor, extend while everything stays near it.

    Anything that is not a stay point is, by elimination, transit. That matters
    downstream: the app never has to detect movement, only its absence.

    A run ends on distance or on a gap in the fixes, whichever comes first.
    """
    points: list[StayPoint] = []
    n = len(fixes)
    i = 0

    while i < n:
        j = i + 1
        while (
            j < n
            and haversine_m(fixes[i].lat, fixes[i].lon, fixes[j].lat, fixes[j].lon) <= radius_m
            and (fixes[j].t - fixes[j - 1].t) <= max_gap_s
        ):
            j += 1

        # fixes[i:j] all sit within radius_m of the anchor.
        last = j - 1
        if last > i and (fixes[last].t - fixes[i].t) >= min_dwell_s:
            run = fixes[i:j]
            points.append(
                StayPoint(
                    arrival=fixes[i].t,
                    departure=fixes[last].t,
                    lat=sum(f.lat for f in run) / len(run),
                    lon=sum(f.lon for f in run) / len(run),
                )
            )
            i = j
        else:
            i += 1

    return points


# --------------------------------------------------------------------------
# 2. Clustering
# --------------------------------------------------------------------------

def cluster_places(
    stay_points: Sequence[StayPoint],
    eps_m: float = CLUSTER_EPS_M,
    min_visits: int = MIN_VISITS,
) -> list[Place]:
    """Single-link clustering over stay points, then a visit-count floor.

    DBSCAN with min_samples=1 reduces to exactly this, and single-link is
    easier to reason about: two stay points within eps are the same place, and
    sameness is transitive. The visit floor is what keeps a one-off errand from
    becoming a place.
    """
    n = len(stay_points)
    parent = list(range(n))

    def find(x: int) -> int:
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x

    def union(a: int, b: int) -> None:
        ra, rb = find(a), find(b)
        if ra != rb:
            parent[max(ra, rb)] = min(ra, rb)

    for a in range(n):
        for b in range(a + 1, n):
            d = haversine_m(
                stay_points[a].lat, stay_points[a].lon,
                stay_points[b].lat, stay_points[b].lon,
            )
            if d <= eps_m:
                union(a, b)

    groups: dict[int, list[int]] = {}
    for i in range(n):
        groups.setdefault(find(i), []).append(i)

    places: list[Place] = []
    # Ordered by first appearance, so a place's index is stable across runs.
    for root in sorted(groups, key=lambda r: min(groups[r])):
        members = [stay_points[i] for i in groups[root]]
        if len(members) < min_visits:
            continue

        lat = sum(m.lat for m in members) / len(members)
        lon = sum(m.lon for m in members) / len(members)
        radius = max(
            (haversine_m(lat, lon, m.lat, m.lon) for m in members), default=0.0
        )
        places.append(
            Place(
                index=len(places),
                lat=lat,
                lon=lon,
                radius_m=radius,
                visits=len(members),
                night_seconds=sum(night_overlap(m) for m in members),
            )
        )

    return places


def night_overlap(stay: StayPoint) -> float:
    """Seconds of a stay that fall between 02:00 and 05:00, any day."""
    total = 0.0
    first_day = int(stay.arrival // SECONDS_PER_DAY)
    last_day = int(stay.departure // SECONDS_PER_DAY)

    for day in range(first_day, last_day + 1):
        base = day * SECONDS_PER_DAY
        window_start = base + NIGHT_START_H * 3600
        window_end = base + NIGHT_END_H * 3600
        overlap = min(stay.departure, window_end) - max(stay.arrival, window_start)
        if overlap > 0:
            total += overlap

    return total


# --------------------------------------------------------------------------
# 3. Labelling
# --------------------------------------------------------------------------

def home_index(places: Sequence[Place]) -> int | None:
    """The cluster with the most 02:00-05:00 occupancy.

    Close to deterministic for anyone on a normal sleep schedule, and wrong for
    night-shift workers — which is why the user is asked to confirm it with one
    tap rather than being told.

    Returns None when no place has any night occupancy at all, rather than
    guessing. A wrong home label poisons every judgement downstream.
    """
    best = None
    for place in places:
        if place.night_seconds <= 0:
            continue
        if best is None or place.night_seconds > best.night_seconds:
            best = place
    return None if best is None else best.index
