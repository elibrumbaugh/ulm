# macOS shell

v1 AppKit shell for Ulm. SwiftUI is used only for Settings.

The shell:

- Hosts the compact main, EQ, and playlist windows at 275×116 logical pixels
- Snaps and docks those windows, including shade mode
- Integer-scales 1× / 2× with nearest-neighbour filtering
- Drives playback through `ulm-ffi` (`crates/ulm-ffi/include/ulm.h`)
- Loads the bundled Ulm Studio skin, or a user-supplied `.wsz` / `ulm-skin` path

## Build

```bash
macos/scripts/build-app.sh
open macos/dist/Ulm.app
```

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
