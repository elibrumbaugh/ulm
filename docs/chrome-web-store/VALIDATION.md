# Manifest validation

Checked against Chrome Web Store requirements on 30 December 2026.
Re-run the packaging script before you upload; it repeats the machine
checks.

```bash
extensions/ytm-bridge/scripts/package.sh
```

## Result

The current package is **submittable**, with the warnings below. None of
the warnings require a manifest change before a first upload. Two of them
are review risks Eli should know about.

## Passes

| Check | Result |
| --- | --- |
| Manifest V3 | `manifest_version` is 3 |
| Name length | `Ulm for YouTube Music` is 21 characters (limit 75) |
| Description length | 86 characters (limit 132) |
| Description matches listing summary | Yes |
| Icons | 16, 32, 48, and 128 px PNG files are present |
| Toolbar icon | `action.default_icon` points at those files |
| Minimum permissions | `permissions` is empty. Host access is only `https://music.youtube.com/*` and `http://127.0.0.1:43822/*` |
| Content script match | Only `https://music.youtube.com/*` |
| Remote code | No remote script tags, no `eval`, no `new Function`. Loopback `fetch` carries JSON only |
| Service worker | `background.service_worker` is `background.js` |
| Homepage | `https://github.com/elibrumbaugh/ulm` |

`chrome.tabs.query` and `chrome.tabs.sendMessage` work with the
`music.youtube.com` host permission. A separate `tabs` permission is not
required. `chrome.storage.session` does not need the `storage` permission.

## Warnings

### 1. Store icon padding

`icons/icon-128.png` is a circular mark that fills about 124 px of the
128 px canvas. The store icon upload is
`docs/chrome-web-store/assets/store-icon-128.png`: 128×128 with about
96 px of artwork and transparent padding. The zip keeps the tighter
toolbar icon.

### 2. Version 0.1.1 has no git tag

`manifest.json` is `0.1.1`. The only tag in the repository is `v0.1.0`.
The packaging script warns and still writes the zip. Tag `v0.1.1` before
release, or accept the mismatch.

### 3. Loopback HTTP

Chrome’s User Data FAQ asks for encrypted transmission of user data. This
extension posts playback JSON to `http://127.0.0.1:43822`. The traffic
never leaves the Mac, and Ulm binds loopback only. Reviewers sometimes
still ask about plain HTTP. If they do, answer that the host is loopback
only and that HTTPS is not available on that local port.

### 4. Prominent disclosure in the product UI

The User Data FAQ asks for a disclosure in the product UI before handling
user data. The popup footer has a quiet **Privacy** link to
`https://elibrumbaugh.github.io/ulm/privacy/`. The store listing and the
privacy policy carry the full statement.

### 5. Setup help link

**Setup help** in the popup opens
`https://github.com/elibrumbaugh/ulm/blob/main/extensions/ytm-bridge/README.md`.
The store zip omits `README.md`, so the link has to be a hosted page.

### 6. GitHub Pages is off

`https://elibrumbaugh.github.io/ulm/privacy/` will 404 until Pages is
enabled for `main` `/docs`. Enable it before submit.

### 7. Companion proofs in the repo show Spotify

`docs/renders/macos/companion-spotify-2x.png` is a Spotify session, with
Radiohead titles. Store screenshots do not use that file. Screenshot 3
uses the full bone tower from `docs/renders/macos/tower-bone-2x.png`
(clock 00:01, LOCAL, `study-no-4`) as the Mac player the extension talks
to. It does not claim that window is a YouTube Music session.
`main-2x.png` is unused because its clock reads 00:00.
Popup shots use the real preview track `Night Ferry` / `Ulm Ensemble`.

### 8. Popup proofs after a chrome change

If the popup HTML, CSS, or JS changes after these screenshots were
committed, run `python3 scripts/store_assets.py` and replace the uploaded
images.

## Files the zip must contain

```
manifest.json
background.js
content.js
popup.html
popup.css
popup.js
icons/icon-16.png
icons/icon-32.png
icons/icon-48.png
icons/icon-128.png
```

The zip must not contain `scripts/`, `README.md`, or source maps.
