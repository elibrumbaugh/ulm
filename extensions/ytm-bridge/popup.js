(() => {
  const BRIDGE = "http://127.0.0.1:43822";
  const YTM = "https://music.youtube.com/*";
  const POLL_MS = 500;

  const statusEl = document.getElementById("status");
  const labelEl = document.getElementById("label");
  const hintEl = document.getElementById("hint");
  const deckEl = document.getElementById("deck");
  const emptyEl = document.getElementById("empty");
  const trackEl = document.getElementById("track");
  const titleEl = document.getElementById("title");
  const artistEl = document.getElementById("artist");
  const elapsedEl = document.getElementById("elapsed");
  const durationEl = document.getElementById("duration");
  const railEl = document.getElementById("rail");
  const fillEl = document.getElementById("fill");
  const prevEl = document.getElementById("prev");
  const playEl = document.getElementById("play");
  const nextEl = document.getElementById("next");
  const likeEl = document.getElementById("like");
  const openEl = document.getElementById("open-ytm");

  const STATES = {
    connected: {
      label: "Connected",
      hint: "Ulm is following YouTube Music.",
    },
    offline: {
      label: "Ulm not running",
      hint: "Controls still work. Start Ulm to follow.",
    },
    idle: {
      label: "Open YouTube Music",
      hint: "Open a music.youtube.com tab.",
    },
  };

  let tabId = null;
  let live = null;
  let seeking = false;
  let preview = false;

  function setStatus(state) {
    const copy = STATES[state] || STATES.offline;
    statusEl.dataset.state = state;
    labelEl.textContent = copy.label;
    hintEl.textContent = copy.hint;
  }

  function clock(seconds) {
    if (!Number.isFinite(seconds) || seconds < 0) return "0:00";
    const total = Math.floor(seconds);
    const m = Math.floor(total / 60);
    const s = total % 60;
    return m + ":" + String(s).padStart(2, "0");
  }

  function hasTrack(state) {
    return Boolean(state && String(state.title || "").trim());
  }

  function setIdleDeck() {
    deckEl.hidden = false;
    emptyEl.hidden = true;
    trackEl.dataset.idle = "true";
    titleEl.textContent = "Nothing playing";
    artistEl.textContent = "";
    elapsedEl.textContent = "0:00";
    durationEl.textContent = "0:00";
    fillEl.style.width = "0%";
    railEl.setAttribute("aria-disabled", "true");
    railEl.setAttribute("aria-valuemin", "0");
    railEl.setAttribute("aria-valuemax", "0");
    railEl.setAttribute("aria-valuenow", "0");
    railEl.tabIndex = -1;
    prevEl.disabled = true;
    nextEl.disabled = true;
    likeEl.disabled = true;
    playEl.disabled = false;
    setPlaying(false);
    setLiked(false);
  }

  function setPlaying(playing) {
    playEl.dataset.playing = playing ? "true" : "false";
    playEl.setAttribute("aria-label", playing ? "Pause" : "Play");
  }

  function setLiked(liked) {
    likeEl.setAttribute("aria-pressed", liked ? "true" : "false");
    likeEl.setAttribute("aria-label", liked ? "Unlike" : "Like");
  }

  function setTrack(state) {
    if (!hasTrack(state)) {
      setIdleDeck();
      return;
    }
    deckEl.hidden = false;
    emptyEl.hidden = true;
    trackEl.dataset.idle = "false";
    titleEl.textContent = String(state.title).trim();
    artistEl.textContent = state.artist ? String(state.artist).trim() : "";
    const elapsed = Number(state.elapsed);
    const duration = Number(state.duration);
    elapsedEl.textContent = clock(elapsed);
    durationEl.textContent = clock(duration);
    const max = Number.isFinite(duration) && duration > 0 ? duration : 0;
    const now = Number.isFinite(elapsed) ? Math.max(0, elapsed) : 0;
    const ratio = max > 0 ? Math.min(now / max, 1) : 0;
    if (!seeking) fillEl.style.width = ratio * 100 + "%";
    railEl.removeAttribute("aria-disabled");
    railEl.tabIndex = 0;
    railEl.setAttribute("aria-valuemin", "0");
    railEl.setAttribute("aria-valuemax", String(Math.round(max)));
    railEl.setAttribute("aria-valuenow", String(Math.round(now)));
    prevEl.disabled = false;
    nextEl.disabled = false;
    likeEl.disabled = false;
    playEl.disabled = false;
    setPlaying(Boolean(state.playing));
    setLiked(Boolean(state.liked));
  }

  function showNoTab() {
    deckEl.hidden = true;
    emptyEl.hidden = false;
    live = null;
    tabId = null;
  }

  async function ulmRunning() {
    try {
      const response = await fetch(BRIDGE + "/health", { cache: "no-store" });
      return response.ok;
    } catch (_error) {
      return false;
    }
  }

  async function youtubeMusicTabs() {
    if (!chrome.tabs || !chrome.tabs.query) return [];
    try {
      return await chrome.tabs.query({ url: YTM });
    } catch (_error) {
      return [];
    }
  }

  function pickTab(tabs) {
    if (!tabs.length) return null;
    return tabs.find((tab) => tab.audible) || tabs.find((tab) => tab.active) || tabs[0];
  }

  async function readTab(id) {
    if (!id || !chrome.tabs || !chrome.tabs.sendMessage) return null;
    try {
      return await chrome.tabs.sendMessage(id, { type: "getState" });
    } catch (_error) {
      return null;
    }
  }

  async function sendCommand(action, extra) {
    if (preview || !tabId) return null;
    try {
      const state = await chrome.tabs.sendMessage(tabId, {
        type: "command",
        action,
        ...(extra || {}),
      });
      if (state) {
        live = state;
        setTrack(state);
      }
      return state;
    } catch (_error) {
      return null;
    }
  }

  async function openYouTubeMusic() {
    if (preview) return;
    const tabs = await youtubeMusicTabs();
    const tab = pickTab(tabs);
    if (tab && tab.id) {
      try {
        await chrome.tabs.update(tab.id, { active: true });
        if (tab.windowId != null && chrome.windows && chrome.windows.update) {
          await chrome.windows.update(tab.windowId, { focused: true });
        }
      } catch (_error) {
        // Fall through to creating a tab.
      }
      return;
    }
    if (chrome.tabs && chrome.tabs.create) {
      await chrome.tabs.create({ url: "https://music.youtube.com/" });
    }
  }

  function applyPreview(name) {
    const track = {
      title: "Night Ferry",
      artist: "Ulm Ensemble",
      elapsed: 84,
      duration: 214,
      liked: true,
    };
    if (name === "playing" || name === "connected" || name === "1") {
      preview = true;
      setStatus("connected");
      setTrack({ ...track, playing: true });
      return true;
    }
    if (name === "paused") {
      preview = true;
      setStatus("connected");
      setTrack({ ...track, playing: false, liked: false, elapsed: 84 });
      return true;
    }
    if (name === "offline") {
      preview = true;
      setStatus("offline");
      setTrack({ ...track, playing: true, liked: false });
      return true;
    }
    if (name === "idle" || name === "no-tab") {
      preview = true;
      setStatus("idle");
      showNoTab();
      return true;
    }
    if (name === "nothing") {
      preview = true;
      setStatus("connected");
      setIdleDeck();
      return true;
    }
    return false;
  }

  async function refresh() {
    if (preview) return;
    const params = new URLSearchParams(location.search).get("preview");
    if (applyPreview(params)) return;

    const [connected, tabs] = await Promise.all([ulmRunning(), youtubeMusicTabs()]);
    const tab = pickTab(tabs);
    if (!tab || !tab.id) {
      setStatus("idle");
      showNoTab();
      return;
    }

    tabId = tab.id;
    const state = (await readTab(tab.id)) || live;
    live = state;
    setStatus(connected ? "connected" : "offline");
    setTrack(state);
  }

  function seekFromEvent(event) {
    if (railEl.getAttribute("aria-disabled") === "true") return;
    const duration = Number(live && live.duration);
    if (!Number.isFinite(duration) || duration <= 0) return;
    const rect = railEl.getBoundingClientRect();
    const ratio = Math.min(Math.max((event.clientX - rect.left) / rect.width, 0), 1);
    const position = ratio * duration;
    fillEl.style.width = ratio * 100 + "%";
    elapsedEl.textContent = clock(position);
    railEl.setAttribute("aria-valuenow", String(Math.round(position)));
    if (live) live = { ...live, elapsed: position };
    sendCommand("seek", { position });
  }

  prevEl.addEventListener("click", () => sendCommand("previous"));
  nextEl.addEventListener("click", () => sendCommand("next"));
  playEl.addEventListener("click", () => sendCommand("playPause"));
  likeEl.addEventListener("click", () => sendCommand("like"));
  openEl.addEventListener("click", () => openYouTubeMusic());

  railEl.addEventListener("pointerdown", (event) => {
    if (railEl.getAttribute("aria-disabled") === "true") return;
    seeking = true;
    railEl.setPointerCapture(event.pointerId);
    seekFromEvent(event);
  });
  railEl.addEventListener("pointermove", (event) => {
    if (!seeking) return;
    seekFromEvent(event);
  });
  railEl.addEventListener("pointerup", () => {
    seeking = false;
  });
  railEl.addEventListener("pointercancel", () => {
    seeking = false;
  });

  document.addEventListener("keydown", (event) => {
    if (event.metaKey || event.ctrlKey || event.altKey) return;
    if (event.key === " " || event.code === "Space") {
      if (deckEl.hidden || playEl.disabled) return;
      event.preventDefault();
      sendCommand("playPause");
      return;
    }
    if (event.key === "ArrowLeft") {
      if (prevEl.disabled) return;
      event.preventDefault();
      sendCommand("previous");
      return;
    }
    if (event.key === "ArrowRight") {
      if (nextEl.disabled) return;
      event.preventDefault();
      sendCommand("next");
    }
  });

  refresh();
  setInterval(refresh, POLL_MS);
})();
