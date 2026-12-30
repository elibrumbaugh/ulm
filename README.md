# Ulm

![Ulm Studio Bone and Charcoal towers](docs/renders/macos/hero-pair-2x.png)

[![CI](https://github.com/elibrumbaugh/ulm/actions/workflows/ci.yml/badge.svg)](https://github.com/elibrumbaugh/ulm/actions/workflows/ci.yml)

**What if Braun had made Winamp?** A tiny desktop music player for your files, Spotify, and YouTube Music. Rust core, native macOS shell.

A 275×116 main window, a 10-band equalizer, a playlist, and skins, stacked into one tower.

<a href="https://buymeacoffee.com/esb.ty"><img src="docs/badges/coffee.svg" height="44" alt="Support Ulm: buy me a coffee"></a>

## What it is

Ulm plays files on disk, and when you're listening in Spotify or YouTube Music it follows along and controls playback. The main window, equalizer, and playlist share one width so they stack into a single tower. The default look is original. Classic `.wsz` skins load only from files you already have.

The name comes from the Ulm School of Design. The macOS AppKit shell is the primary app. A Windows Win32 shell exists and is experimental. Linux and mobile shells are not in this release.

Ulm also has a companion mode. When local playback is idle, the same chrome can follow Spotify or YouTube Music that is already running.

## Features

### Main window

The main window is 275×116 at 1×. Time, spectrum, title, and format sit in one charcoal aperture. Seek, transport, volume, EQ, playlist, shuffle, and repeat sit on a recessed key deck. Play is the only vermilion control. On macOS the tower scales to 1×, 1.25×, 1.5×, or 2×. The first launch picks 1× below 1400 pt of visible width, 1.25× from 1400 to 2000 pt, and 1.5× above 2000 pt, then keeps that choice.

Ulm decodes MP3, FLAC, AAC/M4A, Ogg Vorbis, and WAV. Playback supports ReplayGain, gapless hand-off, and seek. Shade collapses a window to its title strip. Windows snap and dock, including to the screen edge. Finder can open those files with Ulm.

### Equalizer

The equalizer is a 10-band graphic EQ with preamp. Factory presets are Flat, Rock, Pop, Jazz, Classical, Bass, Treble, Vocal, Electronic, and Acoustic. The curve uses a 0 dB hairline and a vermilion preamp notch.

### Playlist

The playlist reads and writes m3u, m3u8, and pls. It supports shuffle, repeat, add, remove, and clear. The playing row carries a 2 pt vermilion index. Jump-to-Track (`J` or `⌘J`) finds a row by title. In companion mode the list shows the Spotify or YouTube Music playlist or album, and ADD / REM / CLR stay dim because they edit the local list only.

### Visualizer

Click the visualizer well to cycle spectrum, oscilloscope, and VU. On macOS 14.2 and later, companion mode can tap Spotify or browser audio so the same well follows the external player.

### Skins

Ulm Studio Bone is the default skin. Ulm Studio Charcoal is the dark sibling. Auto follows the system appearance. You can also load an original `ulm-skin` directory or `.ulmskin` archive, or a classic `.wsz` file you supply.

The repository does not bundle classic skins, third-party skins, or commercial player artwork. The original format is documented in [`docs/original-skin-format.md`](docs/original-skin-format.md).

### Mini player

View › Mini Player (`⇧⌘M`) collapses the tower into a floating Mini window. Tile is art only, with transport on hover or click. Deck stacks a Braun control strip under the art. Strip is a horizontal bar. Each layout has S, M, and L sizes. The expand key, a double-click on the art or background, `⇧⌘M`, and Show Full Player restore the tower. Mini remembers its place, layout, and size. Always on Top defaults to on.

![Ulm Mini player on a quiet desktop](docs/renders/macos/mini-on-desktop.png)

The Mini design board is [`docs/renders/macos/mini-board.png`](docs/renders/macos/mini-board.png).

### Keyboard-first control

Every transport action has a key. Pointer support is additive. The shortcut list is in [Keyboard shortcuts](#keyboard-shortcuts).

On macOS, Settings can show the Ulm icon in the menu bar, and optionally the current song. The title uses the system menu-bar font, stays within 220 pt, and does not scroll. Click the extra for Play, Next, Previous, Like, Show Ulm, Settings, and Quit.

### Spotify and YouTube Music companion mode

When local playback is stopped and “Follow Spotify & YouTube Music when idle” is on, Ulm mirrors Now Playing from apps that are already open. It does not launch those apps. Local playback takes the readout back immediately.

Shuffle and repeat follow the active source. The EQ key is dim in companion mode because the equalizer applies to local audio only. Stop pauses the source and seeks to 0 when that is supported. The control-by-source table is in [`docs/companion-controls.md`](docs/companion-controls.md).

With your own Spotify Client ID, companion mode can show Up Next, the current playlist or album, Jump-to-Track search, and like/save. YouTube Music can use Ulm for YouTube Music, with an AppleScript fallback if the extension is not installed. See [Spotify setup](#spotify-setup) and [Ulm for YouTube Music](#ulm-for-youtube-music).

## Design

Ulm takes its name and its measure from the Ulm School of Design: a small instrument, clear hierarchy, and no decoration that does not carry information. The compact chrome follows Dieter Rams-era Braun practice. Quiet surfaces stay quiet. One accent marks the active transport state. Numerals are tabular. Hairlines sit on the integer pixel grid.

Ulm Studio is two machined zones. A full-width charcoal aperture holds time, spectrum, title, and format. A recessed bone key deck holds seek, transport, volume, and toggles. Charcoal inverts the same structure: a dark chassis, a deeper aperture, and the same vermilion Play key.

The app icon is a flat bone squircle, a vermilion dot in the top-right, and a 7×5 speaker grille. The 16 px cut uses a heavier, simpler grille so the mark still reads in the Dock and on Windows. Masters and the generator live in [`design/icon/`](design/icon/).

macOS proofs:

- [`docs/renders/macos/tower-bone-2x.png`](docs/renders/macos/tower-bone-2x.png)
- [`docs/renders/macos/tower-charcoal-2x.png`](docs/renders/macos/tower-charcoal-2x.png)
- [`docs/renders/macos/tower-bone-1.25x.png`](docs/renders/macos/tower-bone-1.25x.png)
- [`docs/renders/macos/tower-charcoal-1.25x.png`](docs/renders/macos/tower-charcoal-1.25x.png)
- [`docs/renders/macos/main-2x.png`](docs/renders/macos/main-2x.png)
- [`docs/renders/macos/eq-2x.png`](docs/renders/macos/eq-2x.png)
- [`docs/renders/macos/playlist-2x.png`](docs/renders/macos/playlist-2x.png)
- [`docs/renders/macos/settings.png`](docs/renders/macos/settings.png)
- [`docs/renders/macos/menubar-title.png`](docs/renders/macos/menubar-title.png)
- [`docs/renders/macos/companion-spotify-2x.png`](docs/renders/macos/companion-spotify-2x.png)
- [`docs/renders/macos/mini-board.png`](docs/renders/macos/mini-board.png)
- [`docs/renders/macos/mini-on-desktop.png`](docs/renders/macos/mini-on-desktop.png)
- [`docs/renders/macos/dmg-preview.png`](docs/renders/macos/dmg-preview.png)
- [`docs/renders/macos/dmg-folder-icon.png`](docs/renders/macos/dmg-folder-icon.png)
- [`docs/renders/macos/dmg-pair-64-128.png`](docs/renders/macos/dmg-pair-64-128.png)

## Architecture

A shared Rust core owns decode, EQ, playlists, and skins. Native shells own windows, input, and DPI. The shells talk to the core through a C ABI.

```mermaid
flowchart LR
  subgraph shells["Native shells"]
    mac["macOS AppKit"]
    win["Windows Win32 experimental"]
  end
  ffi["ulm-ffi C ABI"]
  audio["ulm-audio"]
  dsp["ulm-dsp"]
  playlist["ulm-playlist"]
  skin["ulm-skin"]
  cli["ulm-cli"]

  mac --> ffi
  win --> ffi
  ffi --> audio
  audio --> dsp
  audio --> playlist
  cli --> audio
  cli --> skin
```

| Crate | Role |
| --- | --- |
| `ulm-dsp` | 10-band EQ, presets, spectrum, oscilloscope |
| `ulm-playlist` | Playlist model and parsers |
| `ulm-audio` | Decode, ReplayGain, gapless hand-off, seek, output |
| `ulm-skin` | Skin model, `.wsz` parser, original format, renderer |
| `ulm-ffi` | C ABI and generated header |
| `ulm-cli` | `ulm play`, `ulm render`, `ulm tone` |

The macOS shell is AppKit. SwiftUI is used only for Settings. The Windows shell is a native `Ulm.exe` with no Electron, WebView2, or .NET runtime. Details: [`macos/README.md`](macos/README.md), [`windows/README.md`](windows/README.md).

## How this was built

I set the product direction, the design, and the quality bar. I directed AI coding agents that wrote the code. Each change landed through a reviewed pull request.

## Install and build

### macOS

Download the latest disk image from [GitHub Releases](https://github.com/elibrumbaugh/ulm/releases). Open `Ulm-<version>-macOS-arm64.dmg` and drag Ulm to Applications. The DMG and the matching zip are Developer ID signed and notarized, so the app opens without Gatekeeper warnings. Ulm needs macOS 14 or later on Apple silicon.

Or install with [Homebrew](https://brew.sh):

```bash
brew install --cask elibrumbaugh/ulm/ulm
```

To build from source you need macOS 14 or later, the Xcode command line tools, and a current stable Rust toolchain.

```bash
git clone https://github.com/elibrumbaugh/ulm.git
cd ulm
macos/scripts/build-app.sh
open macos/dist/Ulm.app
```

`build-app.sh` builds `ulm-ffi`, compiles the Swift package, copies the Ulm Studio skins and Ulm for YouTube Music into the app bundle, and ad-hoc signs `Ulm.app` for local runs. Maintainer packaging, signing, and notarization are documented in [`macos/README.md`](macos/README.md).

Tests and proofs:

```bash
cargo test --workspace
cargo build -p ulm-ffi && macos/scripts/stage-ffi.sh debug && swift test --package-path macos
macos/dist/Ulm.app/Contents/MacOS/Ulm --snapshot docs/renders/macos
```

### Windows (experimental)

The Win32 shell is experimental. Layout, snapping, and skin rendering are tested in CI. Treat day-to-day playback on Windows as unfinished.

On Windows:

```powershell
windows\scripts\build-windows.ps1
.\target\release\Ulm.exe
```

See [`windows/README.md`](windows/README.md) for DPI, companion mode, and cross-compile notes.

### Command line and Linux

The core and CLI build on Linux. Install ALSA headers so cpal can link. Playback falls back to a silent sink when no device is present. Headless mode never opens an audio device.

```bash
sudo apt-get install -y libasound2-dev pkg-config
cargo test --workspace
cargo run -p ulm-cli -- tone /tmp/ulm-tone.wav
cargo run -p ulm-cli -- play /tmp/ulm-tone.wav --headless --preset Rock
cargo run -p ulm-cli -- render --skin skins/ulm-studio --out docs/renders
```

## Spotify setup

Companion Now Playing works from the local Spotify app without a login. Queue, search, likes, and the current playlist or album need a Spotify Developer app that you register.

1. Open the [Spotify Developer Dashboard](https://developer.spotify.com/dashboard) and create an app.
2. Add this redirect URI exactly: `http://127.0.0.1:43821/callback`
3. Copy the Client ID. Ulm does not ship a Client ID or a client secret. Login uses PKCE.
4. In Ulm, open Settings, paste the Client ID under Spotify Queue, and choose Connect Spotify.

Ulm asks for playback state, playback control, library read and modify, and private and collaborative playlist read. Tokens stay in the macOS Keychain.

## Ulm for YouTube Music

Ulm can follow a `music.youtube.com` tab through a Manifest V3 extension named **Ulm for YouTube Music**. The unpacked files live in [`extensions/ytm-bridge`](extensions/ytm-bridge) and are copied into `Ulm.app/Contents/Resources/extensions/ytm-bridge`. Install notes and the privacy statement are in [`extensions/ytm-bridge/README.md`](extensions/ytm-bridge/README.md).

1. In Ulm Settings, choose **Reveal Extension Folder** (or **Copy Path**).
2. Open `chrome://extensions`, `arc://extensions`, `brave://extensions`, or `edge://extensions`.
3. Turn on Developer mode.
4. Choose **Load unpacked** and select the revealed `ytm-bridge` folder.
5. Open YouTube Music. Ulm listens only on `127.0.0.1:43822`.

If the extension is not installed, Ulm keeps the AppleScript fallback. Settings shows a YouTube Music Bridge status row. The toolbar popup can play, pause, skip, seek, and like even when Ulm is not running. Popup proofs: [`docs/renders/extension-popup-playing.png`](docs/renders/extension-popup-playing.png), [`docs/renders/extension-popup-paused.png`](docs/renders/extension-popup-paused.png), [`docs/renders/extension-popup-no-tab.png`](docs/renders/extension-popup-no-tab.png), [`docs/renders/extension-popup-offline.png`](docs/renders/extension-popup-offline.png).

## Keyboard shortcuts

These apply to the macOS shell. The Windows shell uses the same transport keys; window and file chords are listed in [`windows/README.md`](windows/README.md).

| Key | Action |
| --- | --- |
| Space | Play / pause |
| Z X C V B | Previous, play, pause, stop, next |
| ← → | Seek ±5 seconds |
| ↑ ↓ | Volume |
| S / R | Shuffle / repeat for the active source |
| ⌥G / ⌥E | Equalizer / playlist. EQ is local audio only |
| J / ⌘J | Jump to track |
| L | Like / save current companion track |
| ⌘O | Open files |
| ⌘1 ⌘2 ⌘3 | Main, EQ, playlist |
| ⌘D | Cycle 1×, 1.25×, 1.5×, 2× scale |
| ⌥⌘T | Always on top |
| ⇧⌘M | Mini player |
| ⌘, | Settings |
| ⌘C ⌘V ⌘X ⌘A | Copy, paste, cut, select all in text fields |

Optional global hotkeys, with no Accessibility permission: ⌃⌥Space play/pause, ⌃⌥← previous, ⌃⌥→ next, ⌃⌥U show/hide, ⌃⌥J jump.

## Trademark

Ulm is an independent project. It is not affiliated with Winamp or Llama Group. It uses no Winamp artwork. Classic `.wsz` files load only from paths you supply.

## License

Dual-licensed under MIT or Apache-2.0, at your option. See [`LICENSE-MIT`](LICENSE-MIT) and [`LICENSE-APACHE`](LICENSE-APACHE).

Copyright (c) 2026 Eli Brumbaugh.
