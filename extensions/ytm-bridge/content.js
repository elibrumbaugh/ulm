(() => {
  const BRIDGE = "http://127.0.0.1:43822";

  function text(node) {
    return (node && node.textContent ? node.textContent : "").trim();
  }

  function parseClock(value) {
    const parts = String(value || "")
      .split(":")
      .map((part) => Number(part.trim()))
      .filter((part) => Number.isFinite(part));
    if (parts.length === 2) return parts[0] * 60 + parts[1];
    if (parts.length === 3) return parts[0] * 3600 + parts[1] * 60 + parts[2];
    return null;
  }

  function playerBar() {
    return document.querySelector("ytmusic-player-bar");
  }

  function video() {
    return document.querySelector("video");
  }

  function readQueue() {
    const rows = [];
    const items = document.querySelectorAll(
      "ytmusic-player-queue-item, ytmusic-player-queue ytmusic-responsive-list-item-renderer"
    );
    items.forEach((item) => {
      const title = text(
        item.querySelector(".song-title, .title, yt-formatted-string.title")
      );
      if (!title) return;
      const artist = text(
        item.querySelector(".byline, .secondary-flex-columns, yt-formatted-string.byline")
      ).split("•")[0].trim();
      const duration = parseClock(text(item.querySelector(".duration, .time-info")));
      const videoId =
        item.getAttribute("video-id") ||
        item.querySelector("[video-id]")?.getAttribute("video-id") ||
        "";
      rows.push({ title, artist, duration, videoId });
    });
    return rows;
  }

  function currentQueueIndex(rows) {
    const selected = document.querySelector(
      "ytmusic-player-queue-item[selected], ytmusic-player-queue-item[play-button-state='playing'], ytmusic-player-queue .style-scope.ytmusic-player-queue-item[selected]"
    );
    if (selected) {
      const items = Array.from(
        document.querySelectorAll(
          "ytmusic-player-queue-item, ytmusic-player-queue ytmusic-responsive-list-item-renderer"
        )
      );
      const index = items.indexOf(selected);
      if (index >= 0) return index;
    }
    const title = text(playerBar() && playerBar().querySelector(".title"));
    return rows.findIndex((row) => row.title === title);
  }

  function playlistTitle() {
    const candidates = [
      text(document.querySelector("ytmusic-player-page .content-info-wrapper .title")),
      text(document.querySelector("ytmusic-player-queue .title")),
      text(document.querySelector("ytmusic-player-bar .subtitle")),
    ];
    for (const candidate of candidates) {
      if (candidate && !isChromeCaption(candidate)) return candidate;
    }
    return "";
  }

  function isChromeCaption(value) {
    const folded = String(value || "").trim().toLowerCase();
    return (
      !folded ||
      folded === "autoplay is on" ||
      folded === "autoplay is off" ||
      folded === "autoplay" ||
      folded === "up next" ||
      folded === "queue" ||
      folded.startsWith("autoplay")
    );
  }

  function currentVideoId() {
    const selected = document.querySelector(
      "ytmusic-player-queue-item[selected], ytmusic-player-queue-item[play-button-state='playing']"
    );
    const fromQueue =
      selected?.getAttribute("video-id") ||
      selected?.querySelector("[video-id]")?.getAttribute("video-id") ||
      "";
    if (fromQueue) return fromQueue;
    try {
      const params = new URLSearchParams(location.search);
      return params.get("v") || "";
    } catch (_error) {
      return "";
    }
  }

  function upgradeThumbnail(raw, videoId) {
    const src = String(raw || "").trim();
    const idFromURL = (() => {
      const markers = ["/vi/", "/vi_webp/"];
      for (const marker of markers) {
        const index = src.indexOf(marker);
        if (index >= 0) {
          const rest = src.slice(index + marker.length);
          const id = rest.split("/")[0];
          if (id && id.length >= 8) return id;
        }
      }
      return "";
    })();
    const id = idFromURL || videoId;
    if (id) return "https://i.ytimg.com/vi/" + id + "/maxresdefault.jpg";
    if (src.includes("googleusercontent.com") || src.includes("ggpht.com")) {
      const eq = src.lastIndexOf("=");
      if (eq >= 0) return src.slice(0, eq) + "=w720-h720-l90-rj";
    }
    return src;
  }

  function thumbnailURL() {
    const bar = playerBar();
    const img =
      (bar && bar.querySelector(".image img, img.image, yt-img-shadow img, .thumbnail img")) ||
      document.querySelector("ytmusic-player-bar img");
    const src = (img && (img.currentSrc || img.src || img.getAttribute("src"))) || "";
    return upgradeThumbnail(src, currentVideoId());
  }

  function shuffleButton() {
    return document.querySelector(
      "ytmusic-player-bar .shuffle, ytmusic-player-bar #right-controls [aria-label*='huffle'], ytmusic-player-bar [aria-label*='huffle'], ytmusic-player-bar [title*='huffle']"
    );
  }

  function repeatButton() {
    return document.querySelector(
      "ytmusic-player-bar .repeat, ytmusic-player-bar #right-controls [aria-label*='epeat'], ytmusic-player-bar [aria-label*='epeat'], ytmusic-player-bar [title*='epeat']"
    );
  }

  function shuffleOn() {
    const node = shuffleButton();
    if (!node) return false;
    const pressed = node.getAttribute("aria-pressed") || node.querySelector("[aria-pressed]")?.getAttribute("aria-pressed");
    if (pressed === "true") return true;
    if (pressed === "false") return false;
    const label = (
      node.getAttribute("aria-label") ||
      node.getAttribute("title") ||
      node.querySelector("[aria-label]")?.getAttribute("aria-label") ||
      ""
    ).toLowerCase();
    return label.includes("unshuffle") || label.includes("shuffle on") || node.hasAttribute("shuffle-on") || node.classList.contains("style-scope-active");
  }

  function repeatMode() {
    const node = repeatButton();
    if (!node) return "off";
    const label = (
      node.getAttribute("aria-label") ||
      node.getAttribute("title") ||
      node.querySelector("[aria-label]")?.getAttribute("aria-label") ||
      node.getAttribute("repeat-mode") ||
      ""
    ).toLowerCase();
    if (label.includes("one") || label.includes("single")) return "one";
    if (label.includes("all") || label.includes("on") || node.getAttribute("aria-pressed") === "true") return "all";
    return "off";
  }

  function readState() {
    const bar = playerBar();
    const media = video();
    const title = text(bar && bar.querySelector(".title"));
    const byline = text(bar && bar.querySelector(".byline"));
    const bits = byline.split("•").map((part) => part.trim()).filter(Boolean);
    const artist = bits[0] || "";
    const album = bits[1] || "";
    const time = text(bar && bar.querySelector(".time-info"));
    const clocks = time.split("/").map((part) => part.trim());
    const elapsed = media && Number.isFinite(media.currentTime)
      ? media.currentTime
      : parseClock(clocks[0]);
    const duration = media && Number.isFinite(media.duration)
      ? media.duration
      : parseClock(clocks[1]);
    const playing = media ? !media.paused : false;
    const volume = media && Number.isFinite(media.volume) ? media.volume : null;
    const like = document.querySelector(
      "ytmusic-like-button-renderer #button-shape-like button, ytmusic-like-button-renderer button[aria-pressed]"
    );
    const liked = like
      ? like.getAttribute("aria-pressed") === "true" ||
        like.getAttribute("aria-label")?.toLowerCase().includes("undo")
      : false;
    const queue = readQueue();
    const queueRoot = document.querySelector("ytmusic-player-queue");
    const listUnavailable = !queueRoot || queue.length === 0;
    return {
      type: "state",
      title,
      artist,
      album,
      duration,
      elapsed,
      playing,
      volume,
      liked,
      queue,
      currentIndex: currentQueueIndex(queue),
      playlistTitle: playlistTitle(),
      listUnavailable,
      shuffle: shuffleOn(),
      repeat: repeatMode(),
      thumbnail: thumbnailURL(),
    };
  }

  // YouTube Music wraps its controls in custom elements (yt-icon-button,
  // yt-button-shape). Clicking the host often does nothing; the real handler
  // is on the inner <button>. Press that, with a full pointer sequence.
  function press(node) {
    if (!node) return false;
    const target = node.matches("button") ? node : node.querySelector("button") || node;
    const opts = { bubbles: true, cancelable: true, composed: true, view: window };
    target.dispatchEvent(new PointerEvent("pointerdown", opts));
    target.dispatchEvent(new MouseEvent("mousedown", opts));
    target.dispatchEvent(new PointerEvent("pointerup", opts));
    target.dispatchEvent(new MouseEvent("mouseup", opts));
    target.click();
    return true;
  }

  function click(selector) {
    return press(document.querySelector(selector));
  }

  function applyCommand(command) {
    if (!command || !command.action) return;
    const media = video();
    switch (command.action) {
      case "playPause":
        click("#play-pause-button, .play-pause-button, ytmusic-player-bar #play-pause-button");
        break;
      case "pause":
        if (media && !media.paused) {
          click("#play-pause-button, .play-pause-button, ytmusic-player-bar #play-pause-button");
        }
        break;
      case "stop":
        if (media) {
          media.pause();
          media.currentTime = 0;
        } else {
          click("#play-pause-button, .play-pause-button, ytmusic-player-bar #play-pause-button");
        }
        break;
      case "shuffle":
        if (!press(shuffleButton())) console.warn("[Ulm] YouTube Music shuffle button not found");
        break;
      case "repeat":
        if (!press(repeatButton())) console.warn("[Ulm] YouTube Music repeat button not found");
        break;
      case "next":
        click(".next-button, ytmusic-player-bar .next-button");
        break;
      case "previous":
        click(".previous-button, ytmusic-player-bar .previous-button");
        break;
      case "seek":
        if (media && Number.isFinite(command.position)) {
          media.currentTime = Math.max(0, command.position);
        }
        break;
      case "volume":
        if (media && Number.isFinite(command.volume)) {
          media.volume = Math.min(Math.max(command.volume, 0), 1);
        }
        break;
      case "like":
        click(
          "ytmusic-like-button-renderer #button-shape-like button, ytmusic-like-button-renderer button"
        );
        break;
      case "playQueue": {
        const items = document.querySelectorAll(
          "ytmusic-player-queue-item, ytmusic-player-queue ytmusic-responsive-list-item-renderer"
        );
        const item = items[command.index];
        if (item) {
          const play = item.querySelector("#play-button, .ytmusic-play-button-renderer, ytmusic-play-button-renderer") || item;
          press(play);
        }
        break;
      }
      default:
        break;
    }
  }

  function publishState(state) {
    try {
      chrome.runtime.sendMessage({ type: "ytm-state", state }, () => {
        void chrome.runtime.lastError;
      });
    } catch (_error) {
      // Popup and worker may be asleep.
    }
  }

  async function postState() {
    const state = readState();
    if (!state.title) return;
    publishState(state);
    try {
      await fetch(BRIDGE + "/state", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(state),
      });
    } catch (_error) {
      // Ulm is not running, or the bridge is idle.
    }
  }

  async function pollCommand() {
    try {
      const response = await fetch(BRIDGE + "/command");
      if (response.status === 204) return;
      if (!response.ok) return;
      const command = await response.json();
      applyCommand(command);
    } catch (_error) {
      // Bridge offline.
    }
  }

  chrome.runtime.onMessage.addListener((message, _sender, sendResponse) => {
    if (!message || !message.type) return;
    if (message.type === "getState") {
      sendResponse(readState());
      return;
    }
    if (message.type === "command") {
      applyCommand({
        action: message.action,
        position: message.position,
        volume: message.volume,
        index: message.index,
      });
      // YouTube Music updates aria and the video element after the click.
      setTimeout(() => sendResponse(readState()), 80);
      return true;
    }
  });

  setInterval(postState, 500);
  setInterval(pollCommand, 350);
  postState();
})();
