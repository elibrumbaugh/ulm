---
name: dieter-rams-swiftui
description: Apply Dieter Rams / Braun industrial-design craft to Ulm's SwiftUI settings and compact AppKit chrome. Use when changing Ulm Studio layout, tokens, type, keys, apertures, or Settings.
---

# Dieter Rams SwiftUI

North star: **"Weniger, aber besser"** — *less, but better*. Quiet chrome,
unmistakable hierarchy, zero decoration, precision down to the last pixel.

## SK 4 / RT 20 — Two-tone zones

Separate quiet control surfaces from the instrument.

- Recessed / muted control surface: `#EAE7E0`
- Primary display / instrument aperture: `#141414` / `#0E0E0E`
- Divide zones with a hairline `0.5pt` rule or a clean inset
- Do not scatter loose text and sub-boxes across the bone faceplate

## ET 66 — Tactile key deck

- Inset the readout into one crisp aperture
- Group controls into compact, evenly pitched keys
- Use short labels
- Subtle functional color caps only
- Never more than one accent per control group

Play is the single vermilion cap. EQ, PL, shuffle, and repeat communicate
state with a quiet charcoal active key, not extra badges.

## AB 1 / DN 40 — Instrument legibility

- Uniform optical stroke weight across all numerals
- Tabular `.monospacedDigit()`
- Generous breathing room around tick marks
- Time, counts, and sample rates never reflow the chrome

## T 1000 — Dense hierarchy

High information density through alignment, tabular numerals, and
**3 text tiers max**:

1. Primary ink
2. Secondary ink
3. Tertiary ink

Never colored boxes or redundant status badges. If a key already shows
state, do not repeat that state as a word or a green dot.

## Tokens

| Token | Value |
| --- | --- |
| `boneSurface` | `#F3F1EC` |
| `boneRecessed` | `#EAE7E0` |
| `charcoalSurface` | `#141414` |
| `charcoalRecessed` | `#0E0E0E` |

- `0.5pt` hairline borders
- No drop shadows or heavy outlines
- Continuous corners
- 4 / 8 / 12 pt grid
- Purposeful `0.15s–0.20s` ease-out transitions
- Zero animation on keyboard shortcuts

## Ulm Studio application

Main is two machined zones:

1. One full-width charcoal aperture for time, spectrum, title, and format
2. One recessed bone key deck for seek, transport, volume, and toggles

EQ keeps calibrated ticks, a `0 dB` hairline, and a vermilion preamp notch.
Playlist uses the same charcoal aperture, a 2 pt vermilion index on the
playing row, and the same bottom key-deck grid as Main.

Classic `.wsz` skins stay on the nearest-neighbour bitmap path.

## Review checklist

- Can a control or label be removed without losing meaning?
- Is there only one accent in each control group?
- Are numerals tabular and unclipped at 1× and 2×?
- Do Main, EQ, Playlist, Shade, and Settings share the same tokens?
