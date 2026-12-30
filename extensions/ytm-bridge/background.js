// Manifest V3 service worker. Content scripts talk to Ulm directly on localhost.
let lastState = null;

chrome.runtime.onInstalled.addListener(() => {
  // No persistent state; the content script owns the live session.
});

function remember(state) {
  lastState = state && state.title ? state : lastState;
  if (lastState && chrome.storage && chrome.storage.session) {
    chrome.storage.session.set({ lastState });
  }
}

chrome.runtime.onMessage.addListener((message, _sender, sendResponse) => {
  if (!message || !message.type) return;
  if (message.type === "ytm-state") {
    remember(message.state);
    return;
  }
  if (message.type === "get-last-state") {
    if (lastState) {
      sendResponse(lastState);
      return true;
    }
    if (chrome.storage && chrome.storage.session) {
      chrome.storage.session.get("lastState").then((stored) => {
        sendResponse(stored.lastState || null);
      });
      return true;
    }
    sendResponse(null);
    return true;
  }
});
