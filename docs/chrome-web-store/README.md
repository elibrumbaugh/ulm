# Chrome Web Store kit

Everything Eli needs to submit **Ulm for YouTube Music**.

| File | Use |
| --- | --- |
| [`LISTING.md`](LISTING.md) | Copy-paste dashboard fields |
| [`SUBMIT.md`](SUBMIT.md) | Register, upload, submit, then update README and Settings |
| [`VALIDATION.md`](VALIDATION.md) | Manifest checks and warnings |
| [`assets/`](assets/) | Store icon, screenshots, promo tiles |

Privacy policy for the store form, once GitHub Pages is on:

```
https://elibrumbaugh.github.io/ulm/privacy/
```

Regenerate images on macOS after the popup changes:

```bash
python3 scripts/store_assets.py
```

Build the upload zip:

```bash
extensions/ytm-bridge/scripts/package.sh
```
