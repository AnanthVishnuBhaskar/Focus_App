"""Assert the hosted page's scorer agrees with the reference implementation.

hosted/index.html carries its own copy of classify_session so it can run with
no server behind it. A second implementation is a second thing to be wrong, so
this drives both over the same generated cases and fails on any disagreement.

    python3 tools/reference/check_hosted.py
"""

from __future__ import annotations

import json
import os
import random
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..", "..")
sys.path.insert(0, HERE)

from focus_reference import ContextSample, classify_session  # noqa: E402

PAGE = os.path.join(ROOT, "hosted", "index.html")
CHROME = "/usr/bin/google-chrome"


def cases() -> list[dict]:
    """Every shape the rule distinguishes, plus a lot of random ones."""
    out: list[dict] = []

    def add(label, minutes, bypassed, window):
        out.append({"label": label, "minutes": minutes, "bypassed": bypassed, "window": window})

    # kept = left the put-away apps alone
    def plain(pattern):
        return [{"atPlace": True, "shieldedApp": not ok, "unknown": False} for ok in pattern]

    add("clean hour", plain([True] * 60), False, 60)
    add("clean hour, bypassed", plain([True] * 60), True, 60)
    add("two minutes of slipping", plain([i not in (30, 31) for i in range(60)]), False, 60)
    add("exactly at the threshold", plain([i >= 12 for i in range(60)]), False, 60)
    add("one minute under", plain([i >= 13 for i in range(60)]), False, 60)
    add("in them the whole time", plain([False] * 60), False, 60)
    add("45-minute session", plain([True] * 45), False, 45)
    add("90-minute session, 10 lost", plain([i >= 10 for i in range(90)]), False, 90)
    add("stopped a third in", plain([True] * 30 + [False] * 60), False, 90)
    add("single minute", plain([True]), False, 1)

    # unknown minutes: excluded from both sides until too many
    add(
        "half dark",
        [{"atPlace": True, "shieldedApp": False, "unknown": i >= 30} for i in range(60)],
        False,
        60,
    )
    add(
        "mostly dark",
        [{"atPlace": True, "shieldedApp": False, "unknown": i >= 20} for i in range(60)],
        False,
        60,
    )
    add(
        "exactly half dark",
        [{"atPlace": True, "shieldedApp": False, "unknown": i % 2 == 0} for i in range(60)],
        False,
        60,
    )

    # the arrival grace, which only location could ever trip -- kept so the
    # port stays faithful even where the app can no longer produce it
    add(
        "never in place",
        [{"atPlace": False, "shieldedApp": False, "unknown": False} for _ in range(60)],
        False,
        60,
    )
    add(
        "arrives after the grace",
        [{"atPlace": i >= 15, "shieldedApp": False, "unknown": False} for i in range(60)],
        False,
        60,
    )

    rng = random.Random(4242)
    for n in range(400):
        window = rng.choice([1, 15, 30, 45, 60, 90, 120, 240])
        length = rng.randint(1, window)
        minutes = [
            {
                "atPlace": rng.random() < 0.85,
                "shieldedApp": rng.random() < 0.25,
                "unknown": rng.random() < 0.2,
            }
            for _ in range(length)
        ]
        add(f"random {n}", minutes, rng.random() < 0.1, window)

    return out


def reference(case: dict) -> tuple[str, float]:
    samples = [
        ContextSample(i, m["atPlace"], m["shieldedApp"], m["unknown"])
        for i, m in enumerate(case["minutes"])
    ]
    return classify_session(samples, case["bypassed"], case["window"])


def in_the_page(all_cases: list[dict]) -> list[dict]:
    """Run the page's own copy, in the browser, over the same cases."""
    script = """
      const cases = %s;
      const out = cases.map(c => {
        const samples = c.minutes.map((m, i) => ({
          offset: i, atPlace: m.atPlace, shieldedApp: m.shieldedApp, unknown: m.unknown
        }));
        const r = window.__classifySession(samples, c.bypassed, c.window);
        return { outcome: r.outcome, heldFraction: r.heldFraction };
      });
      document.title = "RESULT" + JSON.stringify(out);
    """ % json.dumps(all_cases)

    with tempfile.TemporaryDirectory() as tmp:
        driver = os.path.join(tmp, "run.py")
        with open(driver, "w") as f:
            f.write(
                "from playwright.sync_api import sync_playwright\n"
                "import os, json, sys\n"
                "os.environ.setdefault('NO_PROXY','127.0.0.1,localhost')\n"
                "script = open(%r).read()\n" % os.path.join(tmp, "script.js")
                + "with sync_playwright() as pw:\n"
                "    b = pw.chromium.launch(executable_path=%r, args=['--no-sandbox','--disable-dev-shm-usage'])\n" % CHROME
                + "    pg = b.new_page()\n"
                "    errs = []\n"
                "    pg.on('pageerror', lambda e: errs.append(str(e)))\n"
                "    pg.goto('file://' + %r)\n" % os.path.abspath(PAGE)
                + "    pg.wait_for_timeout(600)\n"
                "    pg.evaluate(script)\n"
                "    title = pg.title()\n"
                "    b.close()\n"
                "if errs:\n"
                "    sys.stderr.write('page errors: ' + repr(errs[:3]) + '\\n')\n"
                "sys.stdout.write(title[len('RESULT'):])\n"
            )
        with open(os.path.join(tmp, "script.js"), "w") as f:
            f.write(script)

        done = subprocess.run([sys.executable, driver], capture_output=True, text=True)
        if done.returncode != 0 or not done.stdout.strip():
            sys.exit("could not run the page:\n" + done.stderr[-2000:])
        if done.stderr.strip():
            print(done.stderr.strip())
        return json.loads(done.stdout)


def main() -> None:
    all_cases = cases()
    print(f"{len(all_cases)} cases")

    got = in_the_page(all_cases)
    if len(got) != len(all_cases):
        sys.exit(f"the page returned {len(got)} results for {len(all_cases)} cases")

    failures = []
    for case, mine in zip(all_cases, got):
        want_outcome, want_fraction = reference(case)
        if mine["outcome"] != want_outcome or abs(mine["heldFraction"] - want_fraction) > 1e-9:
            failures.append(
                f"{case['label']}: page said {mine['outcome']} {mine['heldFraction']:.4f}, "
                f"reference says {want_outcome} {want_fraction:.4f}"
            )

    seen = {}
    for case, mine in zip(all_cases, got):
        seen[mine["outcome"]] = seen.get(mine["outcome"], 0) + 1
    print("outcomes exercised:", seen)

    for outcome in ("held", "broken", "indeterminate", "missed"):
        if not seen.get(outcome):
            failures.append(f"no case produced {outcome}; the check is not covering it")

    if failures:
        print(f"\n{len(failures)} disagreements:")
        for line in failures[:20]:
            print("  " + line)
        sys.exit(1)

    print("The hosted page scores exactly as the reference does.")


if __name__ == "__main__":
    main()
