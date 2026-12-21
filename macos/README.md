# macOS shell (planned)

v1 ships a thin AppKit shell. SwiftUI is reserved for settings.

The shell will:

- Host the compact main, EQ, and playlist windows at 275×116 logical pixels
- Snap and dock those windows, including shade mode
- Integer-scale for HiDPI rather than resampling skin pixels
- Drive playback through `ulm-ffi` (`crates/ulm-ffi/include/ulm.h`)
- Keep keyboard-first transport: space, arrows, and the classic letter keys

This folder is intentionally empty of application code. The Rust core is the
source of truth until the shell lands.
