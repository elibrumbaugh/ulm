#!/usr/bin/env python3
"""Check ytm-bridge/manifest.json against Chrome Web Store basics."""
from __future__ import annotations

import json
import sys
from pathlib import Path

EXT = Path(__file__).resolve().parent.parent
MANIFEST = EXT / "manifest.json"

REQUIRED_ICONS = ("16", "32", "48", "128")
ALLOWED_HOSTS = {
    "https://music.youtube.com/*",
    "http://127.0.0.1:43822/*",
}
REMOTE_MARKERS = (
    "https://cdn.",
    "http://cdn.",
    "eval(",
    "new Function",
    "importScripts(\"http",
    "importScripts('http",
)


def fail(message: str) -> None:
    print(f"error: {message}", file=sys.stderr)
    raise SystemExit(1)


def warn(message: str) -> None:
    print(f"warning: {message}")


def main() -> None:
    try:
        data = json.loads(MANIFEST.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        fail(f"manifest.json is not valid JSON: {exc}")

    if data.get("manifest_version") != 3:
        fail("manifest_version must be 3")

    name = data.get("name") or ""
    if not name or len(name) > 75:
        fail(f"name must be 1–75 characters, got {len(name)}")

    description = data.get("description") or ""
    if not description or len(description) > 132:
        fail(f"description must be 1–132 characters, got {len(description)}")

    icons = data.get("icons") or {}
    for size in REQUIRED_ICONS:
        rel = icons.get(size)
        if not rel:
            fail(f"icons.{size} is missing")
        path = EXT / rel
        if not path.is_file():
            fail(f"icon file missing: {rel}")

    action_icons = ((data.get("action") or {}).get("default_icon")) or {}
    for size in REQUIRED_ICONS:
        if size not in action_icons:
            fail(f"action.default_icon.{size} is missing")

    permissions = data.get("permissions") or []
    if permissions:
        warn(f"API permissions declared: {permissions}")

    hosts = data.get("host_permissions") or []
    extra = [host for host in hosts if host not in ALLOWED_HOSTS]
    missing = [host for host in ALLOWED_HOSTS if host not in hosts]
    if extra:
        fail(f"unexpected host_permissions: {extra}")
    if missing:
        fail(f"missing host_permissions: {missing}")

    matches = []
    for script in data.get("content_scripts") or []:
        matches.extend(script.get("matches") or [])
    if matches != ["https://music.youtube.com/*"]:
        fail(f"content_scripts matches should be only music.youtube.com, got {matches}")

    worker = ((data.get("background") or {}).get("service_worker"))
    if worker != "background.js":
        fail("background.service_worker must be background.js")

    for rel in ("background.js", "content.js", "popup.js", "popup.html"):
        text = (EXT / rel).read_text(encoding="utf-8")
        for marker in REMOTE_MARKERS:
            if marker in text:
                fail(f"{rel} looks like it loads remote code ({marker})")
        if "<script src=\"http" in text or "<script src='http" in text:
            fail(f"{rel} loads a remote script")

    version = data.get("version") or ""
    if not version:
        fail("version is missing")

    print(f"manifest ok  name={name!r}  version={version}  description={len(description)} chars")


if __name__ == "__main__":
    main()
