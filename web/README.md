# Analysis over a real location history

A front end over the reference implementation, for answering one question
before any phone app exists: does this work on a real life?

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

## Shared logic

`tools/reference/` is the single implementation of the numerics, shared by this
app, the test-vector generator and — through those vectors — the Swift in
`Sources/FocusCore`. There is no second copy to drift.
