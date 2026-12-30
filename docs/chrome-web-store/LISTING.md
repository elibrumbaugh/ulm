# Chrome Web Store listing

Ready-to-paste fields for **Ulm for YouTube Music**. Fill the dashboard from
this file. Step-by-step submission is in [`SUBMIT.md`](SUBMIT.md). Manifest
checks are in [`VALIDATION.md`](VALIDATION.md).

Privacy policy URL (after GitHub Pages is on):

```
https://elibrumbaugh.github.io/ulm/privacy/
```

That URL is `docs/privacy/index.html`, served from the `/docs` folder on
`main`. Until Pages is enabled, the same text is in
[`docs/privacy.md`](../privacy.md).

## Store listing tab

### Name

From the manifest. 21 characters (limit 75).

```
Ulm for YouTube Music
```

Use the name descriptively. Do not add “official”, “Google”, or the YouTube
logo. Do not upload YouTube or Google artwork.

### Summary

From the manifest `description`. 86 characters (limit 132). Paste this
exactly; the store summary is the manifest string.

```
Lets the local Ulm app show and control YouTube Music. Talks only to Ulm on 127.0.0.1.
```

### Detailed description

Plain text. Paste as-is.

```
Ulm for YouTube Music lets the Ulm player on your Mac show and control a YouTube Music tab.

Ulm is a compact desktop music player. This extension is the bridge between a music.youtube.com tab and Ulm on the same computer. It reads the current track from the page and talks only to Ulm at 127.0.0.1.

The toolbar popup can also play, pause, skip, seek, and like on its own. Those controls still work when Ulm is not running.

Features
• Toolbar popup: previous, play or pause, next, like, and click-to-seek
• Popup shows whether Ulm is following the tab, or that Ulm is not running
• Ulm can show title, artist, album, time, and queue from the YouTube Music tab
• Play, pause, skip, seek, volume, shuffle, repeat, and like from Ulm
• If the extension is not installed, Ulm keeps its AppleScript fallback

Setup
1. Install Ulm for macOS from https://github.com/elibrumbaugh/ulm/releases
2. Install this extension
3. Open Ulm
4. Open music.youtube.com and start playback

Privacy
The extension reads playback information from the YouTube Music page and sends it only to Ulm on this computer. Nothing is sent to the developer or to any other server. There are no analytics. Full policy: https://elibrumbaugh.github.io/ulm/privacy/

Open source
https://github.com/elibrumbaugh/ulm

YouTube Music is a trademark of Google LLC. Ulm for YouTube Music is not affiliated with or endorsed by YouTube or Google.
```

### Category

Checked 30 December 2026. The Chrome Web Store has 18 extension categories
in three groups. There is **no Music category**, and **Fun** is now
**Lifestyle → Just for Fun**. Closest fits:

| Choice | Dashboard label | Why |
| --- | --- | --- |
| **Recommended** | Productivity → Tools | A utility that connects a desktop player to a browser tab |
| Alternate | Lifestyle → Entertainment | Music listening sits near other media extensions |

Pick **Productivity → Tools**.

### Language

```
English
```

The extension has no `_locales` folders. One English listing is enough.

### Graphic assets

Upload from [`assets/`](assets/):

| Dashboard field | File | Size |
| --- | --- | --- |
| Store icon | `assets/store-icon-128.png` | 128×128, circular artwork 96 px, transparent padding |
| Screenshot 1 | `assets/screenshot-1-hero.png` | 1280×800. Popup playing, liked heart. “Control YouTube Music from your toolbar.” |
| Screenshot 2 | `assets/screenshot-2-offline.png` | 1280×800. Popup with Ulm not running. “Works on its own.” |
| Screenshot 3 | `assets/screenshot-3-player.png` | 1280×800. Full Ulm tower from `docs/renders/macos/tower-bone-2x.png`, clock 00:01 |
| Screenshot 4 | `assets/screenshot-4-privacy.png` | 1280×800. “Talks only to Ulm on 127.0.0.1. No accounts, no analytics.” |
| Small promo tile | `assets/promo-small-440x280.png` | 440×280. Round icon, wordmark, “Play, skip, and like from your toolbar.” |
| Marquee (optional) | `assets/promo-marquee-1400x560.png` | 1400×560. Same lockup |

Regenerate after popup changes:

```bash
python3 scripts/store_assets.py
```

Promo tiles only, leaving screenshots 1–4 unchanged:

```bash
python3 scripts/store_assets.py --promos-only
```

The zip still contains `icons/icon-128.png` for the toolbar. The store icon
upload is the padded file above: 128×128 with about 96 px of circular
artwork and transparent padding.

### Homepage URL

```
https://github.com/elibrumbaugh/ulm
```

### Support URL

```
https://github.com/elibrumbaugh/ulm/issues
```

### Official URL

Leave blank unless you have verified `elibrumbaugh.github.io` or
`github.com/elibrumbaugh/ulm` in Search Console. Verification is optional.

### Mature content

Off.

### Promo video

Leave blank.

## Privacy practices tab

### Single purpose

```
Lets the local Ulm app show and control playback in a YouTube Music tab on the same computer.
```

### Permission justifications

The manifest declares **no API permissions**. The dashboard lists **host
permissions**. Justify each one.

**Host permission `https://music.youtube.com/*`**

```
The content script runs only on music.youtube.com. It reads the player bar and queue so Ulm can show the current track, and it applies play, pause, skip, seek, volume, shuffle, repeat, and like when Ulm asks. The popup uses the same host access to find the YouTube Music tab and to send those transport commands, including when Ulm is not running. The extension does not run on other sites.
```

**Host permission `http://127.0.0.1:43822/*`**

```
Ulm listens only on 127.0.0.1 port 43822. The extension posts playback state to that local port and reads transport commands from it. No other host is contacted.
```

If the dashboard also shows **remote code**, choose:

```
No, I am not using remote code.
```

All logic is in the package: `background.js`, `content.js`, `popup.js`,
`popup.html`, `popup.css`, and the icons. The loopback requests carry JSON
state and commands, not scripts.

### Data usage certification

The extension handles website content on the user’s machine and sends it
only to Ulm on loopback. Chrome asks you to disclose handling even when
data stays local.

**What user data do you plan to collect from users now or in the future?**

| Checkbox | Tick? | Why |
| --- | --- | --- |
| Personally identifiable information | No | No name, email, or account id |
| Health information | No | |
| Financial and payment information | No | |
| Authentication information | No | Does not read cookies or passwords |
| Personal communications | No | |
| Location | No | |
| Web history | No | Runs only on music.youtube.com; does not record a history of pages |
| User activity | No | Does not collect clicks, keystrokes, or scrolling |
| Website content | **Yes** | Reads track metadata, playback state, like state, and queue text from the YouTube Music page |

If a reviewer treats “a YouTube Music tab is open” as web history, tick
**Web history** as well and keep the privacy policy in sync. The
recommended first submission ticks **Website content** only.

**Certifications** — tick all three:

- I do not sell or transfer user data to third parties, outside of the approved use cases
- I do not use or transfer user data for purposes that are unrelated to my item's single purpose
- I do not use or transfer user data to determine creditworthiness or for lending purposes

Sending playback state to Ulm on the same Mac is the product, not a
third-party transfer.

### Privacy policy URL

```
https://elibrumbaugh.github.io/ulm/privacy/
```

Enable GitHub Pages first (see [`SUBMIT.md`](SUBMIT.md)). The live page
must match this listing and the dashboard answers.

## Distribution tab

- Visibility: Public
- Regions: all regions
- Pricing: free

## Trademark

- Name the item **Ulm for YouTube Music**. The word “for” describes
  compatibility.
- Do not use the YouTube logo, the YouTube Music logo, or Google logos.
- Keep this line in the detailed description:

```
Ulm for YouTube Music is not affiliated with or endorsed by YouTube or Google.
```

- Google’s branding notes also ask for the ™ mark and an attribution line
  when you name a Google product. The description already includes:

```
YouTube Music is a trademark of Google LLC.
```

## After approval

The store listing URL looks like:

```
https://chromewebstore.google.com/detail/<extension-id>
```

Then update the root README and Ulm Settings so they point at that page
instead of Load unpacked. Those edits are listed at the end of
[`SUBMIT.md`](SUBMIT.md). Do not make them before the listing is public.
