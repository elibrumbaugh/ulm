# Windows shell (planned)

v1 ships a thin Win32 shell. WinUI is an option for settings, not for the
compact player chrome.

The shell will:

- Host the compact main, EQ, and playlist windows at 275×116 logical pixels
- Snap and dock those windows, including shade mode
- Integer-scale for per-monitor DPI
- Drive playback through `ulm-ffi` (`crates/ulm-ffi/include/ulm.h`)
- Keep keyboard-first transport

This folder is intentionally empty of application code. The Rust core is the
source of truth until the shell lands.
