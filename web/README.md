# Analysis and prototype

Two front ends over the reference implementation. Neither is the product — the
product needs background geofencing and app shielding, which a browser cannot
do — but between them they answer the questions that come before writing one.

- `/` — **the analysis tool.** Does any of this work on a real life?
- `/prototype` — **the screens, driven by the model.** Is this the right thing
  to build, and does the policy behave the way the design assumes?

## Analysis over a real location history

For answering one question before any phone app exists: does this work on a
real life?

Feed it a location history and it runs the same inference the app would —
finds your places, picks home, replays each evening against a declared window,
and shows what the app would have done.

If it cannot find your home, nothing downstream is worth building.

## Running it

```sh
pip install -r web/requirements.txt
python3 web/app.py
```

Then open http://127.0.0.1:5000.

Or in Docker, from the repository root:

```sh
docker build -f web/Dockerfile -t focus-analysis .
docker run --rm -p 8080:8080 focus-analysis
```

## What it accepts

- **GPX** — any tracker that exports it
- **Google Takeout** location history JSON
- **This project's own shape**, `{"fixes": [{"t", "lat", "lon"}, …]}`, with `t`
  in seconds from local midnight on day zero

## What it does with the file

Parses it in memory and drops it. Nothing is written to disk, nothing is
logged, there is no database and no session. Run it locally and the data never
leaves the machine.

That is deliberate rather than incidental: a location history is among the most
revealing files a person has, and an analysis tool has no business keeping one.

## What it does not tell you

Whether a nudge changes behaviour. The decisions shown are what the app would
have done, replayed against a history where nobody was nudged. Only a holdout
with real people can answer that, and it is the one question that decides
whether the product is worth building.

## The prototype

`/prototype` is the eight screens from the design, at 390×844, with the
pre-window surface chosen by the model rather than by a switch. Move a control
and `/api/decide` runs the same prediction and the same bands the phone would;
run the hour and `/api/score` applies the same completion rule.

Two things it is built to make visible rather than hide:

- **Only location moves the answer.** A fresh install carries the hand-set
  prior, which weighs location and gives motion, app minutes, minutes-to-start
  and last night's outcome a coefficient of zero. The inert controls are dimmed
  and labelled rather than quietly doing nothing.
- **The shield cannot be built as drawn.** A Screen Time `ShieldConfiguration`
  takes a title, a subtitle, an icon and two button labels. The minute band on
  that artboard has nowhere to live, and the screen says so.

```sh
python3 web/app.py            # then open /prototype
python3 tools/reference/check_prototype.py
```

The check asserts that every route agrees with `focus_reference` exactly. The
prototype is only worth looking at if the surface it shows is the one the real
policy picked.

## Shared logic

`tools/reference/` is the single implementation of the numerics, shared by this
app, the test-vector generator and — through those vectors — the Swift in
`Sources/FocusCore`. There is no second copy to drift.
