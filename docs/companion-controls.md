# Companion control matrix

Companion mode means Ulm is following Spotify or YouTube Music instead of playing local files. Keys light from the **source** state. A control that the active source cannot honour is drawn dim and does nothing.

| Control | Local | Spotify | YouTube Music |
| --- | --- | --- | --- |
| Play / Pause, X / C, Space | Local engine | Source play/pause | Source play/pause |
| Stop, V | Stop and seek to 0 | Pause and seek to 0 | Pause and seek to 0 when the bridge or tab JavaScript is available |
| Previous / Next, Z / B | Local engine | Source skip | Source skip |
| Seek, ← → | Local engine | Web API, else AppleScript | Bridge seek; dim if the bridge is offline |
| Volume, ↑ ↓ | Local engine | Web API, else AppleScript | Bridge volume; dim if the bridge is offline |
| Shuffle, S | Local playlist | Web API `PUT /me/player/shuffle`, else AppleScript `shuffling` | Bridge `shuffle` click; dim if neither the bridge nor tab JavaScript is available |
| Repeat, R | Off → all → one | Web API `off` / `context` / `track`; AppleScript fallback is on/off | Bridge `repeat` click cycles YouTube Music’s own control |
| EQ, ⌥G | Opens the EQ window | Dim. EQ applies to local audio only | Dim. EQ applies to local audio only |
| PL, ⌥E | Opens the playlist | Opens LIST / QUEUE | Opens LIST / QUEUE |
| OPEN, ⌘O, drop files | Load and play locally | Switches to local and plays the files | Switches to local and plays the files |
| Like, L | Dim | Dim until Spotify Queue is connected | Dim until the bridge is connected |
| Visualizer click | Cycles spectrum, oscilloscope, VU | Same; live meters follow the companion tap when it is on | Same |
| ADD / REM / CLR, Delete | Edit the local playlist | Dim and flat. Playlist editing is for local files; YouTube Music/Spotify lists are read-only | Dim and flat. Same tooltip |
| Source pill | Cycles LOCAL / SPOTIFY / YTM | Same | Same |
| Title click | — | Brings Spotify forward | Brings the YouTube Music tab forward |

Spotify shuffle and repeat need the existing `user-modify-playback-state` scope. If the Web API is not connected, Ulm falls back to AppleScript.

YouTube Music shuffle and repeat click the player’s own controls through the unpacked bridge on `127.0.0.1:43822`. The bridge state payload reports `shuffle` (bool) and `repeat` (`off` / `all` / `one`).
