(() => {
  const BRIDGE = "http://127.0.0.1:43822";
  const statusEl = document.getElementById("status");
  const labelEl = document.getElementById("label");
  const hintEl = document.getElementById("hint");
  const trackEl = document.getElementById("track");
  const titleEl = document.getElementById("title");
  const artistEl = document.getElementById("artist");

  const STATES = {
    connected: {
      label: "Connected",
      hint: "Ulm is following YouTube Music.",
    },
    offline: {
      label: "Ulm not running",
      hint: "Start Ulm on this Mac.",
    },
    idle: {
      label: "Open YouTube Music",
      hint: "Open a music.youtube.com tab.",
    },
  };

  function setStatus(state) {
    const copy = STATES[state] || STATES.offline;
    statusEl.dataset.state = state;
    labelEl.textContent = copy.label;
    hintEl.textContent = copy.hint;
  }

  function setTrack(state) {
    const title = state && state.title ? String(state.title).trim() : "";
    if (!title) {
      trackEl.hidden = true;
      titleEl.textContent = "";
      artistEl.textContent = "";
      return;
    }
    trackEl.hidden = false;
    titleEl.textContent = title;
    artistEl.textContent = state.artist ? String(state.artist).trim() : "";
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
      return await chrome.tabs.query({ url: "https://music.youtube.com/*" });
    } catch (_error) {
      return [];
    }
  }

  async function trackFromTabs(tabs) {
    for (const tab of tabs) {
      if (!tab.id) continue;
      try {
        const state = await chrome.tabs.sendMessage(tab.id, { type: "getState" });
        if (state && state.title) return state;
      } catch (_error) {
        // Tab has no content script yet.
      }
    }
    return null;
  }

  async function trackFromWorker() {
    try {
      return await chrome.runtime.sendMessage({ type: "get-last-state" });
    } catch (_error) {
      return null;
    }
  }

  function applyPreview(preview) {
    if (preview === "connected" || preview === "1") {
      setStatus("connected");
      setTrack({ title: "Night Ferry", artist: "Ulm Ensemble" });
      return true;
    }
    if (preview === "offline") {
      setStatus("offline");
      setTrack(null);
      return true;
    }
    if (preview === "idle") {
      setStatus("idle");
      setTrack(null);
      return true;
    }
    return false;
  }

  async function refresh() {
    const preview = new URLSearchParams(location.search).get("preview");
    if (applyPreview(preview)) return;

    const connected = await ulmRunning();
    if (!connected) {
      setStatus("offline");
      setTrack(null);
      return;
    }

    const tabs = await youtubeMusicTabs();
    const live = (await trackFromTabs(tabs)) || (await trackFromWorker());
    if (live && live.title) {
      setStatus("connected");
      setTrack(live);
      return;
    }
    if (tabs.length > 0) {
      setStatus("connected");
      setTrack(null);
      return;
    }
    setStatus("idle");
    setTrack(null);
  }

  refresh();
})();
