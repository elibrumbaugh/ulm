---
name: compact-player-design
description: Design and implement Ulm's compact player chrome. Use when changing layout, type, controls, keyboard behaviour, or visual polish of the main, EQ, or playlist windows.
---

# Compact player design

Ulm is a small instrument, not a media library. The main window is 275×116
at 1×. EQ and playlist share that width so the three windows stack and dock.

## Pixel precision

- Draw on the integer grid. No half-pixel strokes, no blurred 2× assets.
- Hairlines are 1 px at 1× and scale by integer factors.
- Hit targets may be larger than the painted control, but the painted
  control stays on the grid.
- Time, spectrum, and transport occupy fixed wells. Do not let labels
  reflow the chrome.

## Hierarchy

1. Time and title — what is playing
2. Transport — what you can do now
3. Seek, volume, EQ/PL — secondary
4. Shuffle, repeat, format — status

Orange (`accent`) marks the active transport state. Green (`ok`) marks
meters, time, and enabled toggles. Everything else stays warm grey and
charcoal.

## Honest controls

- A button looks like a button: fill, 1 px edge, clear pressed/active state.
- Sliders show the track, the fill from centre for EQ, and a distinct knob.
- Do not fake brushed metal, glass, or drop shadows.
- Labels are short and uppercase in the compact chrome: `EQ`, `PL`, `VOL`.

## Keyboard first

Every transport action has a key. Pointer support is additive.

| Key | Action |
| --- | --- |
| Space | Play / pause |
| V / C | Stop / pause |
| Z / B | Previous / next |
| Left / Right | Seek |
| Up / Down | Volume |
| S | Shuffle |
| R | Repeat cycle |
| Alt+G | EQ window |
| Alt+E | Playlist window |

Show focus. Do not require a mouse to reach EQ or playlist.

## Motion

Keep motion short and mechanical. Prefer instant state changes for toggles.
If you animate a meter, decay it; do not bounce it. Emil Kowalski-style
polish here means timing and easing that feel physical, not decorative
flourishes.

## Review checklist

- Does the 1× window still read at a glance?
- Are orange and green used only as signals?
- Can the same action be done from the keyboard?
- Do 2× proofs still look like integer pixels?
