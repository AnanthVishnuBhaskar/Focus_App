# Focus app

A focus app that knows whether your session is actually going to happen.

You declare one intention — *write, 19:00–20:00, weekdays, at home*. The app reads
passive context from the phone, judges twenty minutes ahead whether tonight's
session will hold, speaks only when it predicts a miss, starts the window by
itself, and records what happened. Over weeks it learns which conditions produce
a finished session for you, and proposes windows that fit your actual life.

The differentiator is context, not enforcement. Timer-and-block apps already
exist and are free on both platforms. None of them knows you are still twenty
minutes from home, or that Thursdays reliably fail.

## What's here

| Path | What it is |
| --- | --- |
| `Sources/FocusCore/` | The domain core. Pure Swift, no platform imports. |
| `Sources/FocusUI/` | SwiftUI screens and the hour band. |
| `Sources/FocusDemo/` | A Mac window showing the screens. Scaffolding, not product. |
| `Tests/FocusCoreTests/` | Tests asserting against generated vectors. |
| `tools/reference/` | Python reference implementation and the vector generator. |
| `design/` | The visual system: tokens, type scale, and the rules behind them. |

## Seeing it

On a Mac:

```sh
swift run FocusDemo
```

Three phone-sized screens side by side — Today, the window, and the close —
with a button that runs the hour so the band fills a minute at a time. The
screens also carry `#Preview`, so Xcode's canvas shows them individually.

There is no iOS app target yet. `FocusUI` is a library, so the screens compile
and preview without one; adding an app shell in Xcode and importing the package
is the next step, and the Screen Time work after that needs a physical iPhone —
`FamilyControls` does not function in the simulator.

`FocusCore` holds the three pieces of logic worth getting right before any UI
exists:

- **`CompletionRule`** — decides how a window ended: Held, Broken, Missed or
  Indeterminate. Scores the conditions the user declared, never whether the work
  happened, because the sensors cannot see reading or writing.
- **`LogisticModel`** — predicts the probability a session will be Held from the
  context twenty minutes before it opens. L2-penalised logistic regression with
  the penalty centred on a population prior rather than zero.
- **`DecisionPolicy`** — turns that probability into silence, a nudge, or an
  offer to move the window, then applies every reason to stay quiet.

## The reference implementation

`tools/reference/focus_reference.py` is an executable specification of the same
three pieces. It exists for two reasons.

It generates the test vectors. `tools/reference/generate_vectors.py` runs the
reference over fixed inputs and writes `Tests/FocusCoreTests/Vectors.json`; the
Swift tests then assert against numbers that were computed rather than chosen.
When the two implementations disagree, the diff says which one moved.

And it is where the population prior will be fitted from pilot data, before any
of it ships in the app bundle.

```sh
python3 tools/reference/generate_vectors.py   # regenerates the vectors
swift test                                    # checks Swift against them
```

CI runs both, and fails if the committed vectors are not what the reference
currently produces.

## Design decisions worth knowing before you read the code

**A session is judged on conditions kept, not work done.** Held means the
declared context held for at least 80% of the window with no shielded app
opened. Not 100%: a bathroom break or an incoming call would otherwise mark
almost every window broken.

**A missing signal is never a negative signal.** Wi-Fi off, a tunnel, a flat
battery — these produce `unknown` samples, which are excluded from the
completion arithmetic entirely rather than counted against the user. A window
that is mostly unknown resolves as Indeterminate and is excluded from training,
so a week of flat battery teaches the model nothing.

**The model starts life as a rule.** The shipped prior encodes exactly the
phase-1 heuristic — strongly positive at the place, strongly negative far away,
nothing else — and the fit shrinks toward it at `n / (n + 20)`. After twenty
real sessions the coefficients have barely moved, which is the designed
behaviour, not a bug. One daily intention produces five sessions a week, so ten
parameters is the entire budget at two months.

**Weekday is deliberately not a feature.** Seven levels means six dummies for an
effect that lives on perhaps two days. Weekday patterns are used by the
slot-proposal logic instead, which can simply count: six failures in eight
Thursdays needs no model.

**Nothing is sent after the window opens.** A lost session is past saving, and
saying so only costs trust.

## Status

Early. The domain core and its tests exist; there is no app around them yet.

The Swift here has not been compiled — it was written in an environment without
a Swift toolchain, and its logic was verified against the Python reference
rather than by running it. CI on `macos-14` is the first real compile. Expect to
fix something on the first green run.

## Next

- [ ] Get CI green — first actual compile of `FocusCore`
- [ ] Place layer: stay-point detection, clustering, geofence registration
- [ ] `DeviceActivitySchedule` + `ManagedSettings` for the self-starting window
- [ ] Request the Family Controls distribution entitlement — it gates the shield
      and the approval time is not under our control
- [ ] The phase-0 holdout: does a context-aware nudge change whether the session
      happens? Nothing downstream is worth building until that reports.
