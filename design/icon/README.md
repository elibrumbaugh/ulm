# Ulm app icon

Final D is a flat bone squircle, a vermilion dot in the top-right, and a
7×5 grille of dark speaker dots.

| File | Role |
| --- | --- |
| `generate_icons.py` | Draws the master and the heavier small cut from the base silhouette |
| `ulm-icon-base.png` | Approved squircle silhouette and shadow |
| `ulm-icon-small-1024.png` | Heavier cut used at 16 px on macOS and at 16 / 24 px on Windows |

The 1024 px master lives at `macos/Resources/UlmIcon-1024.png`. Rebuild the
macOS `.icns` with `macos/scripts/generate-icon.sh` or
`macos/scripts/build-app.sh --regenerate-icon`. Rebuild the Windows `.ico`
with `python3 windows/scripts/generate-ico.py`.

```bash
python3 design/icon/generate_icons.py
cp design/icon/ulm-icon-1024.png macos/Resources/UlmIcon-1024.png
macos/scripts/generate-icon.sh macos/Resources
python3 windows/scripts/generate-ico.py
```

`generate_icons.py` needs Pillow and NumPy.
