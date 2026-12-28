// Manifest V3 service worker. Content scripts talk to Ulm directly on localhost.
chrome.runtime.onInstalled.addListener(() => {
  // No persistent state; the content script owns the live session.
});
