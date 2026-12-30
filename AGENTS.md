# Ulm agent notes

Ulm is a compact local music player. This repo is the Rust foundation, the
v1 macOS AppKit shell under `macos/`, and the v1 Win32 shell under `windows/`.

## Hard rules

- Do not add commercial player trademarks, logos, mascot imagery, or any
  bundled classic or third-party skins. Classic `.wsz` files are loaded only
  from paths the user supplies.
- Tests that need a classic skin must generate synthetic archives. See
  `ulm_skin` unit tests.
- Keep Symphonia on the 0.5 API and cpal on 0.15. Do not chase newer major
  versions in this foundation.
- Audio output must stay feature-gated or graceful when no device exists.
  Headless Linux CI has no sound card.
- Integer scaling only. Do not blur skin pixels.

## Layout

| Path | Purpose |
| --- | --- |
| `crates/ulm-dsp` | EQ, presets, spectrum, oscilloscope |
| `crates/ulm-playlist` | m3u / m3u8 / pls, shuffle, repeat |
| `crates/ulm-audio` | Decode, ReplayGain, gapless, seek, output |
| `crates/ulm-skin` | Skin model, parsers, headless renderer |
| `crates/ulm-ffi` | C ABI; header in `include/ulm.h` |
| `crates/ulm-cli` | `ulm` binary |
| `windows/` | Win32 shell, `Ulm.exe` |
| `skins/ulm-studio` | Original default skin |
| `skins/ulm-studio-dark` | Charcoal sibling of Ulm Studio |
| `docs/renders` | Committed PNG proofs |

## Commands

```bash
cargo fmt --all --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
cargo run -p ulm-cli -- play track.flac --headless --preset Rock
cargo run -p ulm-cli -- render --skin skins/ulm-studio --out docs/renders
cargo build -p ulm-ffi && macos/scripts/stage-ffi.sh debug && swift test --package-path macos
macos/scripts/build-app.sh
cargo build -p ulm-windows --target x86_64-pc-windows-gnu
```

Linux builds need `libasound2-dev` and `pkg-config` because cpal links ALSA.
Playback itself falls back to headless when no device is present.

## Skills

- `.cursor/skills/classic-skin-format/SKILL.md`
- `.cursor/skills/original-skin-format/SKILL.md`
- `.cursor/skills/compact-player-design/SKILL.md`
- `.cursor/skills/cross-platform-windowing/SKILL.md`
- `.cursor/skills/dieter-rams-swiftui/SKILL.md`

## Design posture

Compact windows are 275×116 at 1×. Keyboard comes first. The default visual
language is Ulm Studio: bone faceplate, charcoal instruments, vermilion for
Play. See the compact-player-design and dieter-rams-swiftui skills before
changing chrome.
