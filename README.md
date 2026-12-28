# Ulm

Ulm is an original, open-source, cross-platform local music player. It takes
the compact-player idea seriously: a small main window, a 10-band equalizer,
a playlist editor, visualizers, skins, keyboard-first control, a tiny
footprint, and instant startup.

The name refers to the Ulm School of Design. The default skin, **Ulm Studio**,
is an original Rams-minded layout: bone faceplate, charcoal instruments,
vermilion reserved for Play. **Ulm Studio (Charcoal)** is the dark sibling.

![Ulm Studio Bone and Charcoal towers](docs/renders/macos/hero-pair-2x.png)

This repository is the shared Rust core, the v1 macOS AppKit shell, and the
v1 Windows Win32 shell. Linux and mobile are later.

## What works today

- Decode MP3, FLAC, AAC/M4A, Ogg Vorbis, and WAV
- Headless playback with the EQ on, plus spectrum printing
- 10-band EQ with preamp and factory presets
- m3u / m3u8 / pls playlists, shuffle, and repeat
- Classic `.wsz` parsing from files **you** supply
- Original `ulm-skin` format and the Ulm Studio default skin
- Headless PNG proofs of the three compact windows
- C ABI for native shells
- macOS AppKit shell with Main, EQ, Playlist, and Settings
- Companion mode for Spotify and YouTube Music, including Jump-to-Track, likes, the full current playlist or album, and an optional YouTube Music browser bridge
- Windows Win32 shell (`Ulm.exe`) with the same tower, DPI scaling, and SMTC companion mode

Ulm does not bundle classic skins, third-party skins, or any commercial
player artwork.

## Architecture

```mermaid
flowchart LR
  subgraph shells["Native shells"]
    mac["macOS AppKit"]
    win["Windows Win32"]
  end
  ffi["ulm-ffi\nC ABI"]
  audio["ulm-audio\nSymphonia + cpal"]
  dsp["ulm-dsp\nEQ + analysis"]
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

## Build

```bash
# Linux needs ALSA headers to compile cpal. Runtime without a device is fine.
sudo apt-get install -y libasound2-dev pkg-config

cargo test --workspace
cargo run -p ulm-cli -- tone /tmp/ulm-tone.wav
cargo run -p ulm-cli -- play /tmp/ulm-tone.wav --headless --preset Rock
cargo run -p ulm-cli -- render --skin skins/ulm-studio --out docs/renders

# macOS shell
macos/scripts/build-app.sh
open macos/dist/Ulm.app

# Refresh AppKit proofs, including the stacked towers
macos/dist/Ulm.app/Contents/MacOS/Ulm --snapshot docs/renders/macos

# Windows shell
windows/scripts/build-windows.ps1
./target/release/Ulm.exe

# Windows tower proof (also runs on Linux)
cargo run -p ulm-windows -- --snapshot docs/renders/windows
```

Headless mode never opens an audio device. Device output uses cpal 0.15 and
falls back to a silent sink when no device is present.

## Renders

Proofs of Ulm Studio at classic compact size:

- [`docs/renders/main-1x.png`](docs/renders/main-1x.png)
- [`docs/renders/main-2x.png`](docs/renders/main-2x.png)
- [`docs/renders/eq-1x.png`](docs/renders/eq-1x.png)
- [`docs/renders/eq-2x.png`](docs/renders/eq-2x.png)
- [`docs/renders/playlist-1x.png`](docs/renders/playlist-1x.png)
- [`docs/renders/playlist-2x.png`](docs/renders/playlist-2x.png)

macOS AppKit proofs:

- [`docs/renders/macos/main.png`](docs/renders/macos/main.png)
- [`docs/renders/macos/main-2x.png`](docs/renders/macos/main-2x.png)
- [`docs/renders/macos/main-shade.png`](docs/renders/macos/main-shade.png)
- [`docs/renders/macos/main-shade-2x.png`](docs/renders/macos/main-shade-2x.png)
- [`docs/renders/macos/eq.png`](docs/renders/macos/eq.png)
- [`docs/renders/macos/eq-2x.png`](docs/renders/macos/eq-2x.png)
- [`docs/renders/macos/playlist.png`](docs/renders/macos/playlist.png)
- [`docs/renders/macos/playlist-2x.png`](docs/renders/macos/playlist-2x.png)
- [`docs/renders/macos/settings.png`](docs/renders/macos/settings.png)
- [`docs/renders/macos/tower-bone-2x.png`](docs/renders/macos/tower-bone-2x.png)
- [`docs/renders/macos/tower-charcoal-2x.png`](docs/renders/macos/tower-charcoal-2x.png)
- [`docs/renders/macos/hero-pair-2x.png`](docs/renders/macos/hero-pair-2x.png)
- [`docs/renders/macos/icon-preview.png`](docs/renders/macos/icon-preview.png)

The app icon masters and generator live in [`design/icon/`](design/icon/).

Windows Win32 proof:

- [`docs/renders/windows/ulm-windows-preview.png`](docs/renders/windows/ulm-windows-preview.png)

## Skins

- Original format: [`docs/original-skin-format.md`](docs/original-skin-format.md)
- Default skin: [`skins/ulm-studio/skin.toml`](skins/ulm-studio/skin.toml)
- Charcoal sibling: [`skins/ulm-studio-dark/skin.toml`](skins/ulm-studio-dark/skin.toml)
- ## YouTube Music Bridge

Ulm can follow a `music.youtube.com` tab through a small Manifest V3 extension.
The unpacked files live in [`extensions/ytm-bridge`](extensions/ytm-bridge) and
are copied into `Ulm.app/Contents/Resources/extensions/ytm-bridge`.

1. Open `chrome://extensions`, `arc://extensions`, `brave://extensions`, or `edge://extensions`
2. Turn on Developer mode
3. Choose **Load unpacked** and select the `ytm-bridge` folder
4. Open YouTube Music. Ulm listens only on `127.0.0.1:43822`

If the extension is not installed, Ulm keeps the existing AppleScript fallback.
Settings shows a **YouTube Music Bridge** status row.

Classic `.wsz` files are loaded only from paths the user provides
- Design skills: `compact-player-design`, `cross-platform-windowing`,
  `dieter-rams-swiftui`, `original-skin-format`, `classic-skin-format`

## License

Dual-licensed under MIT or Apache-2.0.
