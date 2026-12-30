# Contributing

Ulm is a compact local music player. The macOS AppKit shell is primary. The Windows Win32 shell is experimental.

## Before you change chrome

Read the design notes in `.cursor/skills/compact-player-design/SKILL.md` and `.cursor/skills/dieter-rams-swiftui/SKILL.md`. Compact windows are 275×116 at 1×. The macOS shell scales to 1×, 1.25×, 1.5×, or 2×. Classic skin pixels stay nearest-neighbour; studio chrome snaps fractional scales to the backing pixel grid.

Do not add commercial player trademarks, logos, mascot imagery, or bundled classic skins. Tests that need a classic skin must generate a synthetic archive.

## Build and test

```bash
cargo fmt --all --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
```

macOS shell:

```bash
cargo build -p ulm-ffi && macos/scripts/stage-ffi.sh debug && swift test --package-path macos
macos/scripts/build-app.sh
```

Linux needs `libasound2-dev` and `pkg-config`. Headless playback does not need a sound card.

Keep Symphonia on the 0.5 API and cpal on 0.15.

## Pull requests

Open a pull request against `main`. Describe the change in plain language. Include screenshots when chrome changes. Do not commit Spotify Client IDs, tokens, or personal paths.

By contributing, you agree that your work is licensed under MIT or Apache-2.0, at the user's option.
