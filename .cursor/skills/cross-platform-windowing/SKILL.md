---
name: cross-platform-windowing
description: Plan or implement Ulm's native windows. Use when working on snapping, docking, shade mode, integer scaling, or HiDPI on AppKit or Win32.
---

# Cross-platform windowing

v1 shells are AppKit on macOS and Win32 (WinUI only if settings need it) on
Windows. Both shells consume `ulm-ffi`. The core owns playback and skins;
the shell owns windows, input, and DPI.

## Window set

Three compact windows:

- Main, 275×116 logical
- EQ, 275×116 logical
- Playlist, 275×116 logical minimum, grow in 25 px steps later

They snap to each other and to screen edges. Docked windows move as a group.
A 8–12 px snap threshold is enough; do not magnetise across the whole screen.

## Shade mode

Shade collapses a window to its title strip (14 px at 1×). Remember the
expanded frame. Shade is per window. Keyboard and the title-bar control
both toggle it.

## Integer scaling and HiDPI

- Skin pixels are authored at 1×.
- Choose an integer scale from the window's backing scale: 1× or 2× for v1.
  If the OS scale is 1.5, render 2× and let the compositor downsample rather
  than inventing a 1.5× skin.
- On AppKit, set the window's content size in points and draw into a
  backing layer whose `contentsScale` matches the integer factor.
- On Win32, handle `WM_DPICHANGED`, resize to `logical * integer_scale`,
  and blit with nearest-neighbour. Do not use bilinear filtering on skin
  surfaces.

## AppKit notes

- Use `NSWindow` with a titled, closable, miniaturizable style. Hide the
  standard title bar chrome if the skin draws its own strip, but keep
  accessibility roles.
- SwiftUI is for settings only. The player windows stay AppKit so they can
  snap, shade, and stay tiny.
- Borderless windows still need a drag region on the title strip.

## Win32 notes

- Use `WS_POPUP` or a custom non-client area for skinned chrome.
- Per-monitor DPI awareness v2. Recompute integer scale when the window
  moves between monitors.
- Snap using the current window rects, not client-area guesses.

## FFI

Link `ulm-ffi` and include `crates/ulm-ffi/include/ulm.h`. Create the engine
once per process. Do not call decode from the UI thread if a device callback
is running; the engine already serialises render and control.

## Do not

- Implement Linux or mobile shells in v1
- Use fractional skin scaling
- Put playback state only in the shell — the core is the source of truth
