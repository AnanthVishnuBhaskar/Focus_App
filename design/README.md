# Visual system

The screens live on a [design canvas](https://claude.ai/artifact/BV3cJKmqNsr9YBQgHquHtv).
This file is the part the implementation needs: the tokens and the rules behind
them. The canvas is the picture; this is the specification.

## Direction

A night instrument. The app's moment is seven in the evening in a dim room, and
its job is to measure whether conditions held — so it is dark-first because of
when it is used, and built like a single-purpose gauge rather than a dashboard.

## The hour band

The one recurring object, and the thing to get right first.

An hour is sixty minute-ticks. A lit tick is a minute the declared conditions
held. The same band appears unlit on Today before the window starts, filling
live while it runs, finished at the close, and stacked ten deep in History —
where the whole record reads before you reach a single number.

It is not decoration. It is `heldFraction` from `CompletionRule`, drawn.

At 40px and taller, draw real ticks: the gaps make it read as a measure. Below
that the ticks go sub-pixel, so draw one shape with hard colour stops instead.

## Colour

One accent. There is deliberately no green and no red: an hour is lit or it is
not, which differs in lightness as well as hue, so it survives colourblindness
and does not moralise about a missed evening.

| Token | Hex | Use |
| --- | --- | --- |
| `ground` | `#17150F` | App background |
| `groundDeep` | `#0E0D0A` | Lock screen and shield, which sit over other apps |
| `surface` | `#211E17` | Raised blocks inside the app |
| `surfaceLock` | `#1C1A14` | A notification on the lock screen |
| `rule` | `#2C2820` | Hairlines, and an unlit minute |
| `border` | `#3A352A` | Control outlines |
| `text` | `#F2EEE4` | Primary |
| `textSecondary` | `#C8C2B4` | Notification body |
| `textMuted` | `#8C8577` | Labels, secondary values |
| `textDim` | `#6E6859` | Axis marks, inactive |
| `textFaint` | `#55503F` | Footnotes on the lock screen |
| `accent` | `#E8A33D` | A kept minute, the primary action, the app mark |

Accent on ground passes AA comfortably. `textDim` is for 12px and up on
`ground`; never put it on `surface`.

## Type

IBM Plex Sans for everything read as language, weights 400, 500 and 600.
IBM Plex Mono for everything measured — times, counts, durations, dates, ratios.
That split is the rule: if it is a quantity, it is Mono.

An engineering family rather than a neutral default, chosen because the app is
an instrument.

| Role | Size | Weight |
| --- | --- | --- |
| Screen title | 28–30 | 600 |
| Section head | 18–20 | 500/600 |
| Body | 15–16 | 400 |
| Label | 13–14 | 400 |
| Measured value, large | 54–72 Mono | 300/400 |
| Measured value, inline | 11–14 Mono | 400 |

Letter-spacing: `-0.4px` on screen titles, `-2px` to `-3px` on the large Mono
numerals. Everything else default.

## Rules

- **No all-caps eyebrow labels.** A section gets a sentence-case heading or
  nothing.
- **Radius 6px, on controls only.** Lock-screen notifications take 18px because
  the OS draws them that way. Nothing else is rounded; bands and rules are
  square.
- **Structure with rules and bands, not boxes.** A 1px `rule` hairline separates
  sections. Cards are for things that are genuinely objects.
- **Touch targets 44px minimum**, buttons 46–52px tall.
- **Silence is a state worth designing.** Today's default is mostly empty on
  purpose: the app succeeds by not being opened.

## Copy

Plain sentence case. Times in 24-hour form, matching the Mono numerals.

The interface never claims to know whether the work happened — "the hour held",
never "you wrote for an hour". The close screen says so outright, and the
shield offers "Open it anyway" rather than fighting the user, because a bypass
is recorded rather than punished.
