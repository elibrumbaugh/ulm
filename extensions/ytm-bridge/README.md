# Ulm for YouTube Music

Manifest V3 extension that lets Ulm follow a `music.youtube.com` tab. Ulm
listens only on `127.0.0.1:43822`. The extension posts playback state there
and reads transport commands from the same loopback port.

The toolbar popup can also drive YouTube Music on its own: previous, play
or pause, next, like, and click-to-seek. Those commands go straight to the
YouTube Music tab, so they work when Ulm is not running.

The same folder is copied into
`Ulm.app/Contents/Resources/extensions/ytm-bridge`.

## Install

1. Open `chrome://extensions`, `arc://extensions`, `brave://extensions`, or
   `edge://extensions`.
2. Turn on **Developer mode**.
3. Choose **Load unpacked** and select this folder (`extensions/ytm-bridge`).
4. Open YouTube Music. The toolbar icon opens the popup.

If the extension is not installed, Ulm keeps the AppleScript fallback.

## Popup

The popup is a small Ulm faceplate: round mark, connection status, a
charcoal now-playing well, and a bone key deck.

- **Connected** — solid ink dot. Ulm is following the tab.
- **Ulm not running** — hollow ring. Status only; the keys still work.
- **Open YouTube Music** — hollow ring, plus an **Open** key that focuses
  an existing `music.youtube.com` tab or opens one.
- Tab open, nothing playing — dimmed keys except Play.
- Liked — vermilion filled heart. Unliked stays an ink outline.

Space toggles play while the popup is focused. Left and Right skip.
Click the progress line to seek. Proofs:
[`docs/renders/extension-popup-playing.png`](../../docs/renders/extension-popup-playing.png),
[`docs/renders/extension-popup-paused.png`](../../docs/renders/extension-popup-paused.png),
[`docs/renders/extension-popup-no-tab.png`](../../docs/renders/extension-popup-no-tab.png),
[`docs/renders/extension-popup-offline.png`](../../docs/renders/extension-popup-offline.png).

## Privacy

This extension talks only to Ulm on this Mac, at `127.0.0.1`, and to the
YouTube Music tab already open in the browser. It reads the player bar so
Ulm can show the current track and send play, pause, skip, seek, volume,
and like. The popup uses the same player-bar commands. It does not send
playback data to any remote server, and it does not add analytics.

Host access is limited to `https://music.youtube.com/*` and
`http://127.0.0.1:43822/*`. That host permission is enough to find the
YouTube Music tab, read its state, and send transport commands. The
extension does not request the `tabs` permission.

The public policy is [`docs/privacy.md`](../../docs/privacy.md). After
GitHub Pages is enabled from `/docs` on `main`, it is also at
<https://elibrumbaugh.github.io/ulm/privacy/>.

## Chrome Web Store

Listing copy, screenshots, and the upload zip are in
[`docs/chrome-web-store/`](../../docs/chrome-web-store/).

```bash
python3 scripts/store_assets.py
extensions/ytm-bridge/scripts/package.sh
```

## Icons

Toolbar and store icons come from the Ulm master in `design/icon/`. The 16, 32, and 48 px cuts are pixel-aligned so the grille stays crisp:

```bash
python3 extensions/ytm-bridge/scripts/generate_icons.py
```

## Popup proofs

Headless Chrome captures the four popup states. Pillow mounts each shot
on the dark field used by the other renders:

```bash
python3 extensions/ytm-bridge/scripts/render_docs.py
```
