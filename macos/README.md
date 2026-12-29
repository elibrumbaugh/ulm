# macOS shell

v1 AppKit shell for Ulm. This is the primary app. SwiftUI is used only for Settings.

The shell:

- Hosts the compact main, EQ, and playlist windows at 275×116 logical pixels
- Snaps and docks those windows, including shade mode
- Scales 1× / 1.5× / 2×, snapping window frames to whole points
- Drives playback through `ulm-ffi` (`crates/ulm-ffi/include/ulm.h`)
- Loads Ulm Studio (Bone), Ulm Studio (Charcoal), Auto appearance, or a user-supplied `.wsz` / `ulm-skin` path
- Collapses docked window borders into a single 0.5 pt seam
- Publishes Now Playing info and handles hardware media keys
- Follows Spotify and YouTube Music when local playback is idle, without launching those apps
- Taps companion audio on macOS 14.2+ so the Main visualizer can follow Spotify or YouTube Music
- Optionally shows the Spotify Up Next queue after a PKCE login
- Jump-to-Track (`J` / `⌘J`), like/save (`L`), source pill, global hotkeys, and an optional menu bar icon
- YouTube Music Bridge extension in `extensions/ytm-bridge`, talking to Ulm on `127.0.0.1:43822`
- Standard Edit menu so Settings text fields accept ⌘V / ⌘C / ⌘X / ⌘A

## Build

```bash
macos/scripts/build-app.sh
open macos/dist/Ulm.app
```

`build-app.sh` reuses the committed `macos/Resources/Ulm.icns`. Pass
`--regenerate-icon` only when you need to rebuild the icon from
`UlmIcon-1024.png` and the 16 px cut in `design/icon/`. The script ad-hoc
signs `Ulm.app` for local runs.

```bash
cargo build -p ulm-ffi
swift test --package-path macos
```

Snapshots of the AppKit views:

```bash
macos/dist/Ulm.app/Contents/MacOS/Ulm --snapshot docs/renders/macos
```

Classic `.wsz` files are loaded only from paths you supply. The app does not
bundle third-party skins.
