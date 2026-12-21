#!/usr/bin/env python3
"""Build windows/resources/Ulm.ico from the approved 1024 px Ulm icon.

Requires Pillow. Sizes are 16, 24, 32, 48, 64, 128, and 256.
"""

from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "macos" / "Resources" / "UlmIcon-1024.png"
DEST = ROOT / "windows" / "resources" / "Ulm.ico"
SIZES = [16, 24, 32, 48, 64, 128, 256]


def main() -> None:
    image = Image.open(SOURCE).convert("RGBA")
    DEST.parent.mkdir(parents=True, exist_ok=True)
    image.save(DEST, format="ICO", sizes=[(size, size) for size in SIZES])
    header = DEST.read_bytes()[:6]
    count = int.from_bytes(header[4:6], "little")
    if header[:4] != b"\x00\x00\x01\x00" or count != len(SIZES):
        raise SystemExit(f"wrote an unexpected icon header: {header.hex()} count={count}")
    print(f"wrote {DEST.relative_to(ROOT)} ({DEST.stat().st_size} bytes, {count} images)")


if __name__ == "__main__":
    main()
