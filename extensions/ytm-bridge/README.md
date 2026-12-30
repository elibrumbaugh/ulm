# Ulm for YouTube Music

Manifest V3 extension that lets Ulm follow a `music.youtube.com` tab. Ulm
listens only on `127.0.0.1:43822`. The extension posts playback state there
and reads transport commands from the same loopback port.

The same folder is copied into
`Ulm.app/Contents/Resources/extensions/ytm-bridge`.

## Install

1. Open `chrome://extensions`, `arc://extensions`, `brave://extensions`, or
   `edge://extensions`.
2. Turn on **Developer mode**.
3. Choose **Load unpacked** and select this folder (`extensions/ytm-bridge`).
4. Open YouTube Music. The toolbar icon opens a small status popup.

If the extension is not installed, Ulm keeps the AppleScript fallback.

## Privacy

This extension talks only to Ulm on this Mac, at `127.0.0.1`. It reads the
YouTube Music player bar so Ulm can show the current track and send play,
pause, skip, seek, volume, and like. It does not send playback data to any
remote server, and it does not add analytics.

Host access is limited to `https://music.youtube.com/*` and
`http://127.0.0.1:43822/*`.

## Icons

Toolbar and store icons come from the Ulm master in `design/icon/`. The 16, 32, and 48 px cuts are pixel-aligned so the grille stays crisp:

```bash
python3 extensions/ytm-bridge/scripts/generate_icons.py
```
