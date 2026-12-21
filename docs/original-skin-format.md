# Ulm skin format 0.1

This is the original skin format for Ulm. It is independent of any classic
`.wsz` archive. Classic skins remain a compatibility path: users may load
files they already own. The repository never bundles those files.

## Package

An original skin is either:

- a directory containing `skin.toml`, or
- a ZIP archive with the extension `.ulmskin` whose root (or a single
  subdirectory) contains `skin.toml`.

Optional sprite sheets may be added later. Version 0.1 is token-driven: the
renderer draws the compact windows from palette, metrics, and layout rather
than from bitmaps. That keeps the default skin small and integer-scalable.

## `skin.toml`

```toml
format = "ulm-skin"
version = "0.1"

[meta]
name = "Ulm Studio"
author = "Ulm"
description = "Short human summary."

[metrics]
main_width = 275
main_height = 116
eq_width = 275
eq_height = 116
playlist_width = 275
playlist_height = 116
scale = "integer"

[palette]
canvas = "#C8C3B8"
panel  = "#B7B2A8"
ink    = "#2A2926"
muted  = "#6B675F"
line   = "#9C978D"
accent = "#D9782E"
ok     = "#3D8A58"
vis_bg = "#242320"

[playlist]
normal = "#C8C4BA"
current = "#FFFFFF"
normal_bg = "#1E1E1C"
selected_bg = "#3D8A58"
font = "Ulm Sans"
```

### Required keys

| Key | Meaning |
| --- | --- |
| `format` | Must be `ulm-skin` when present. |
| `meta.name` | Display name. |
| `palette.*` | Eight `#RRGGBB` tokens listed above. |

`metrics` documents the classic compact sizes. The 0.1 renderer always draws
275×116 windows and then applies integer scale. Future versions may honour
other metric values.

### Palette roles

- `canvas` — window fill
- `panel` — recessed controls and title strip
- `ink` — primary type and 1 px structure
- `muted` — secondary labels
- `line` — hairlines
- `accent` — play / active (warm orange)
- `ok` — meters, time, enabled toggles (green)
- `vis_bg` — visualizer well

Orange and green are functional, not decorative. Do not use them as large
fills.

## Scaling

Skins are authored at 1×. The renderer scales by integer factors with
nearest-neighbour sampling. Do not include pre-blurred 2× art.

## What this format is not

It is not a clone of any commercial skin format. Classic `.wsz` files are
parsed separately and mapped onto the same internal `Skin` model so the
renderer can paint either source.
