# Privacy policy for Ulm for YouTube Music

Last updated: 30 December 2026

This policy covers the Chrome extension **Ulm for YouTube Music**. The public
copy is published at
<https://elibrumbaugh.github.io/ulm/privacy/>.

Ulm for YouTube Music is a Manifest V3 extension. It lets the Ulm app on the
same Mac show and control playback in a `music.youtube.com` tab.

## What the extension reads

On `https://music.youtube.com` the extension reads playback information that
YouTube Music already shows in the page:

- Track title, artist, and album
- Elapsed time, duration, playing or paused, and volume
- Like state
- Shuffle and repeat
- Queue titles, artists, durations, and the current index
- Playlist or queue title when the page shows one

It also notes whether a YouTube Music tab is open, so the toolbar popup can
ask you to open one.

## Where that information goes

The extension sends that playback state only to the Ulm app on the same
computer, at `http://127.0.0.1:43822`. Ulm listens on the loopback interface
only. The extension also reads transport commands from that same local port
(play, pause, skip, seek, volume, shuffle, repeat, like, and play a queue
row) and applies them in the YouTube Music tab.

Nothing is sent to the developer. Nothing is sent to any other server.

## What the extension does not do

- It does not collect, sell, or share personal information.
- It does not transmit playback data to third parties.
- It does not use analytics, advertising, or tracking.
- It does not load or run remote code.
- It does not read cookies, passwords, or account details.
- It does not run on sites other than `music.youtube.com`.
- It does not keep a browsing history.

The service worker may keep the latest track title in Chrome’s in-memory
session storage so the popup can show it. That store is cleared when the
browser session ends. The extension does not write a persistent profile.

## Permissions

- `https://music.youtube.com/*` — read the player and apply playback commands
  in the YouTube Music tab.
- `http://127.0.0.1:43822/*` — talk to Ulm on this computer.

No other host or API permissions are requested.

## Limited Use

The use of information received from Google APIs will adhere to the
[Chrome Web Store User Data Policy](https://developer.chrome.com/docs/webstore/program-policies/user-data-faq),
including the Limited Use requirements.

## Contact

Questions about this policy:
[GitHub issues](https://github.com/elibrumbaugh/ulm/issues).

Ulm for YouTube Music is not affiliated with or endorsed by YouTube or
Google. YouTube Music is a trademark of Google LLC.
