#!/usr/bin/env python3
"""Build windows/resources/Ulm.ico from the approved Ulm icon masters.

Requires Pillow. Sizes are 16, 24, 32, 48, 64, and 256. The heavier small
cut is used at 16 and 24 so the grille still reads in the taskbar.
"""

from io import BytesIO
from pathlib import Path
import struct

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
MASTER = ROOT / "macos" / "Resources" / "UlmIcon-1024.png"
SMALL = ROOT / "design" / "icon" / "ulm-icon-small-1024.png"
DEST = ROOT / "windows" / "resources" / "Ulm.ico"
SIZES = [16, 24, 32, 48, 64, 256]
SMALL_SIZES = {16, 24}


def png_bytes(image: Image.Image) -> bytes:
    buffer = BytesIO()
    image.save(buffer, format="PNG")
    return buffer.getvalue()


def write_ico(path: Path, frames: list[tuple[int, bytes]]) -> None:
    count = len(frames)
    offset = 6 + 16 * count
    entries = bytearray()
    payload = bytearray()
    for size, data in frames:
        width = 0 if size >= 256 else size
        entries += struct.pack(
            "<BBBBHHII",
            width,
            width,
            0,
            0,
            1,
            32,
            len(data),
            offset,
        )
        payload += data
        offset += len(data)
    path.write_bytes(struct.pack("<HHH", 0, 1, count) + entries + payload)


def main() -> None:
    master = Image.open(MASTER).convert("RGBA")
    small = Image.open(SMALL).convert("RGBA")
    frames: list[tuple[int, bytes]] = []
    for size in SIZES:
        source = small if size in SMALL_SIZES else master
        frames.append((size, png_bytes(source.resize((size, size), Image.Resampling.LANCZOS))))
    DEST.parent.mkdir(parents=True, exist_ok=True)
    write_ico(DEST, frames)
    header = DEST.read_bytes()[:6]
    count = int.from_bytes(header[4:6], "little")
    if header[:4] != b"\x00\x00\x01\x00" or count != len(SIZES):
        raise SystemExit(f"wrote an unexpected icon header: {header.hex()} count={count}")
    print(f"wrote {DEST.relative_to(ROOT)} ({DEST.stat().st_size} bytes, {count} images)")


if __name__ == "__main__":
    main()
