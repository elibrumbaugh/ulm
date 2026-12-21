---
name: classic-skin-format
description: Parse and render user-supplied classic .wsz skins. Use when loading a .wsz/.zip archive, reading BMP sprite sheets, or debugging region.txt, pledit.txt, or viscolor.txt.
---

# Classic skin format

Classic skins are ZIP archives with a `.wsz` extension. Ulm never ships them.
Load only files the user provides. Tests must build synthetic archives with
flat-colour BMPs and original text sidecars.

## Archive rules

- Treat the file as ZIP. Ignore directory prefixes; match names case-insensitively.
- Required sheet: `main.bmp` (275×116). Missing `main.bmp` is a hard error.
- Optional sheets: `cbuttons.bmp`, `titlebar.bmp`, `shufrep.bmp`, `posbar.bmp`,
  `volume.bmp`, `balance.bmp`, `monoster.bmp`, `playpaus.bmp`, `numbers.bmp`,
  `nums_ex.bmp`, `text.bmp`, `eqmain.bmp`, `eq_ex.bmp`, `pledit.bmp`.
- Decode BMPs to RGBA. Magenta (`#FF00FF`) is the classic colour key; treat it
  as transparent when compositing if you add that path.

## Sidecars

`pledit.txt` is an INI-like `[Text]` block:

```
Normal=#RRGGBB
Current=#RRGGBB
NormalBG=#RRGGBB
SelectedBG=#RRGGBB
Font=Name
```

`viscolor.txt` is 24 lines of `R,G,B`. Index 0 is the visualizer background,
2–17 are spectrum bins from low to high, 18–23 are peak/oscilloscope colours.
Ignore `//` comments.

`region.txt` describes non-rectangular windows:

```
[Normal]
NumPoints=4
PointList=0,0,275,0,275,116,0,116
```

Sections include `Normal`, `WindowShade`, `Equalizer`, `EqualizerWS`. A
section may contain several `NumPoints`/`PointList` pairs; each pair is one
polygon.

## Mapping into Ulm

`ulm_skin::load_skin` returns the shared `Skin` model. Classic loads fill
`sprites`, `playlist`, `vis`, and `regions`. The renderer blits sheets when
present and falls back to palette colours when a sheet is missing.

## Do not

- Commit a real `.wsz` or extracted commercial skin
- Trace or redraw third-party skin art into the repo
- Assume every archive contains every optional sheet
