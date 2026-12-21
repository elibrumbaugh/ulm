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
canvas = "#F3F1EC"
panel  = "#EAE7E0"
ink    = "#1A1A1A"
muted  = "#5C5953"
line   = "#CFCAC0"
accent = "#D9541E"
ok     = "#2F7D57"
vis_bg = "#141414"

[playlist]
normal = "#C8C4BA"
current = "#F3F1EC"
normal_bg = "#0E0E0E"
selected_bg = "#2A2A2A"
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
- `ink` — primary type
- `muted` — secondary labels
- `line` — hairlines
- `accent` — Play only (vermilion)
- `ok` — quiet enabled indicator
- `vis_bg` — visualizer well

Optional keys `frame`, `tertiary`, `key`, `key_line`, `pressed`, `vis_fg`,
and `amber` refine the Ulm Studio faceplate. Unknown keys are ignored.

Vermilion is reserved for Play. Do not flood the window with accent colour.

## Scaling

Skins are authored at 1×. The renderer scales by integer factors with
nearest-neighbour sampling. Do not include pre-blurred 2× art.

## What this format is not

It is not a clone of any commercial skin format. Classic `.wsz` files are
parsed separately and mapped onto the same internal `Skin` model so the
renderer can paint either source.
