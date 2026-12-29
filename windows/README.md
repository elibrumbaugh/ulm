# Ulm for Windows (experimental)

This Win32 shell is experimental. The macOS AppKit shell is the primary app.
Layout, snapping, and skin rendering are covered by tests. Day-to-day Windows
playback is unfinished.

Native Win32 shell for the Ulm compact player. It is a sibling of the macOS
AppKit shell: the same 275×116 tower, Ulm Studio Bone and Charcoal, and the
same keyboard.

`Ulm.exe` is a single native binary. It links `ulm-ffi` and does not use
Electron, WebView2, or the .NET runtime. Compact windows are borderless
`WS_POPUP` windows. The chrome is painted in software and blitted with GDI.
System Media Transport Controls come from WinRT.

## What the shell does

- Main and equalizer are 275×116. The playlist opens at 275×232 and resizes on a 25×29 grid, never below 275×116.
- Shade collapses a window to 14 px. Dragging Main moves docked windows. Edges snap within 10 px, including the work area, and a docked stack draws one shared hairline.
- `Ctrl+D` toggles 1× / 2×. DPI uses per-monitor awareness v2; 150% and above choose 2× until you toggle by hand.
- `Z X C V B` and `Space` are transport. Arrows seek and change volume. `Alt+W`, `Alt+G`, and `Alt+E` show Main, the equalizer, and the playlist. `Ctrl+O` opens files, `Ctrl+L` a folder, `Ctrl+K` a skin.
- Drop audio, a folder, `.m3u` / `.m3u8` / `.pls`, or a `.wsz` / `ulm-skin`.
- Appearance is Ulm Studio (Bone), Ulm Studio (Charcoal), Auto (Match Windows), or a skin you supply. Auto reads `HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize\AppsUseLightTheme` and `WM_SETTINGCHANGE`.
- When local playback is stopped and "Follow external media when idle" is on, the aperture mirrors the current SMTC session: Spotify, YouTube Music (Chrome, Edge, Brave, Arc, or a PWA), or any other publisher. Local playback takes the readout back immediately. Hardware media keys go through Ulm's own System Media Transport Controls.

## Build

From the repository root, on Windows:

```powershell
windows\scripts\build-windows.ps1
.\target\release\Ulm.exe
```

A debug build is `cargo build -p ulm-windows` and `.\target\debug\Ulm.exe`.

Headless proofs, including on Linux:

```bash
cargo run -p ulm-windows -- --snapshot docs/renders/windows
```

Cross-check from Linux:

```bash
rustup target add x86_64-pc-windows-gnu
sudo apt-get install -y mingw-w64
cargo build -p ulm-windows --target x86_64-pc-windows-gnu
```

That produces `target/x86_64-pc-windows-gnu/debug/Ulm.exe`. Layout, snapping, companion selection, and the Ulm Studio renderer are covered by `cargo test -p ulm-windows` on any host. The Win32 window loop itself runs only on Windows.

Regenerate the icon after changing `macos/Resources/UlmIcon-1024.png` or
`design/icon/ulm-icon-small-1024.png`:

```bash
python3 windows/scripts/generate-ico.py
```

The script needs Pillow. It writes 16, 24, 32, 48, 64, and 256 px images,
using the heavier small cut at 16 and 24. `windows/resources/Ulm.ico` is
what the resource compiler embeds.
