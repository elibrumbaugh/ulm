---
name: original-skin-format
description: Author or load Ulm's original skin format. Use when editing skins/ulm-studio, writing skin.toml, or extending the ulm-skin spec.
---

# Original skin format

Read `docs/original-skin-format.md` before changing the format. Version 0.1
is token-driven: `skin.toml` supplies palette and playlist colours; the
renderer draws the compact windows. No sprite sheet is required.

## Package

- Directory with `skin.toml`, or
- ZIP with extension `.ulmskin` containing `skin.toml`

`format` must be `ulm-skin` when present.

## Palette roles

| Token | Use |
| --- | --- |
| `canvas` | Window fill |
| `panel` | Title strip and recessed controls |
| `ink` | Primary type and 1 px structure |
| `muted` | Secondary labels |
| `line` | Hairlines |
| `accent` | Play / active only |
| `ok` | Meters, time, enabled toggles |
| `vis_bg` | Visualizer well |

Orange and green are signals, not decoration. Do not flood the window with
either colour.

## Default skin

`skins/ulm-studio/skin.toml` is the shipped default. Keep it original. Do not
rename it after a commercial audio brand. Do not add trademarked product
names to `[meta]`.

## Renderer contract

- Author at 1×, 275×116 for main, EQ, and playlist
- Scale by integer factors with nearest-neighbour sampling
- Proofs live in `docs/renders/{main,eq,playlist}-{1x,2x}.png`
- After a visual change, rerun `cargo run -p ulm-cli -- render`

## Extending the format

Add keys in a backward-compatible way. Unknown keys should be ignored.
If you add sprites later, keep the token path working so Ulm Studio still
loads without bitmaps.
