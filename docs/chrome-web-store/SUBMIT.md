# Submit Ulm for YouTube Music

Eli registers the developer account and submits the item. This page is the
checklist. Listing copy is in [`LISTING.md`](LISTING.md).

Do this **after** pull request #14 (round toolbar icon and popup controls)
is on `main`, and after this store kit is on `main`.

## 0. Prepare the repository

1. Confirm `main` has `docs/privacy/index.html` and
   `docs/chrome-web-store/assets/`.
2. If the popup changed after the committed screenshots, regenerate:

   ```bash
   python3 scripts/store_assets.py
   Run that on macOS so the store art uses the system font.
   ```

3. Enable GitHub Pages:
   - GitHub → `elibrumbaugh/ulm` → **Settings** → **Pages**
   - Source: **Deploy from a branch**
   - Branch: **main**
   - Folder: **/docs**
   - Save
4. Wait until this URL loads the privacy policy:

   ```
   https://elibrumbaugh.github.io/ulm/privacy/
   ```

   The store form needs a public privacy URL. Do not submit before this
   page is live.

## 1. Register the developer account

1. Open [Chrome Web Store Developer Dashboard](https://chrome.google.com/webstore/devconsole).
2. Sign in with the Google account that should own the item. The account
   email cannot be changed later. Use an address you check often.
3. Accept the developer agreement.
4. Pay the **one-time $5** registration fee.

## 2. Package the zip

From the repository root, on the commit you intend to ship:

```bash
extensions/ytm-bridge/scripts/package.sh
```

The script writes:

```
extensions/ytm-bridge/dist-store/ulm-for-youtube-music-<version>.zip
```

It validates `manifest.json`, checks the version against git tags, and
lists the zip contents. Runtime files only: manifest, JS, HTML, CSS, icons.

If the script warns that `0.1.1` has no matching tag, decide whether to
tag `v0.1.1` first or ship the current manifest version. See
[`VALIDATION.md`](VALIDATION.md).

## 3. Create the item and upload the zip

1. In the dashboard, choose **Add new item** (or **New item**).
2. Upload `ulm-for-youtube-music-<version>.zip`.
3. Wait for the package to process. If Chrome rejects the zip, read the
   error, fix the package, and upload again. Do not upload the unpacked
   folder.

## 4. Store listing tab

Paste from [`LISTING.md`](LISTING.md):

1. Confirm the name and summary match the manifest.
2. Paste the detailed description.
3. Category: **Productivity → Tools**.
4. Language: **English**.
5. Upload `assets/store-icon-128.png`.
6. Upload the four screenshots in order:
   `screenshot-1-hero.png`, `screenshot-2-offline.png`,
   `screenshot-3-player.png`, `screenshot-4-privacy.png`.
7. Upload `assets/promo-small-440x280.png`.
8. Optionally upload `assets/promo-marquee-1400x560.png`.
9. Homepage: `https://github.com/elibrumbaugh/ulm`
10. Support: `https://github.com/elibrumbaugh/ulm/issues`
11. Mature content: off.

## 5. Privacy practices tab

1. Paste the single-purpose statement.
2. Paste each host-permission justification.
3. Remote code: **No**.
4. Data usage: tick **Website content**. Leave the other data types
   unticked unless you decided otherwise in `LISTING.md`.
5. Tick all three Limited Use certifications.
6. Privacy policy:

   ```
   https://elibrumbaugh.github.io/ulm/privacy/
   ```

## 6. Distribution tab

Public, all regions, free.

## 7. Submit for review

1. Review every tab. The dashboard will not submit while a required field
   is empty.
2. Choose **Submit for review**.
3. Wait for email. Review often takes a few days. If Chrome asks a
   question, answer from `LISTING.md` and `VALIDATION.md`.

## 8. After approval

1. Copy the public listing URL:

   ```
   https://chromewebstore.google.com/detail/<extension-id>
   ```

2. Update the root [`README.md`](../../README.md) section **Ulm for
   YouTube Music**:
   - Say the extension is on the Chrome Web Store.
   - Link the listing URL.
   - Keep Load unpacked as a developer fallback.

3. Update [`extensions/ytm-bridge/README.md`](../../extensions/ytm-bridge/README.md)
   the same way.

4. Update Ulm Settings in
   [`macos/Sources/UlmApp/SettingsWindow.swift`](../../macos/Sources/UlmApp/SettingsWindow.swift):
   - Replace the Load unpacked steps with “Install Ulm for YouTube Music
     from the Chrome Web Store” and the listing URL.
   - Keep Reveal Extension Folder for local builds if you still ship the
     unpacked copy inside `Ulm.app`.

5. Ship a Ulm release if Settings changed.

Do not point users at the store until the listing is public.
