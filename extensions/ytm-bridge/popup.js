(() => {
  const BRIDGE = "http://127.0.0.1:43822";
  const statusEl = document.getElementById("status");
  const trackEl = document.getElementById("track");
  const titleEl = document.getElementById("title");
  const artistEl = document.getElementById("artist");

  function setStatus(connected) {
    statusEl.dataset.state = connected ? "connected" : "offline";
    statusEl.textContent = connected ? "Connected" : "Ulm not running";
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

  async function trackFromTabs() {
    if (!chrome.tabs || !chrome.tabs.query) return null;
    let tabs = [];
    try {
      tabs = await chrome.tabs.query({ url: "https://music.youtube.com/*" });
    } catch (_error) {
      return null;
    }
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

  async function refresh() {
    const preview = new URLSearchParams(location.search).get("preview");
    if (preview === "1") {
      setStatus(true);
      setTrack({ title: "Night Ferry", artist: "Ulm Ensemble" });
      return;
    }
    const connected = await ulmRunning();
    setStatus(connected);
    const live = (await trackFromTabs()) || (await trackFromWorker());
    setTrack(live);
  }

  refresh();
})();
