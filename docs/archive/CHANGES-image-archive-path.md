# Fix: Bundle image archive path (image/)

## Problem

Chromium and WebUI prepare scripts (and shared seed helpers) still wrote:

```text
artifacts/ravios-apps/<app>/image.tar
```

while the Bundle architecture expects:

```text
artifacts/ravios-apps/<app>/image/image.tar
```

This was **not** a special runtime branch only for those two apps. Runtime
`find_bundle_image_archive` already prefers `image/*` and falls back to legacy
root `image.tar`. The **build/seed pipeline** was still producing the legacy path.

## Files updated

| File | Change |
|------|--------|
| `docker/chromium/prepare-image.ps1` | Output → `image/image.tar` |
| `docker/webui/prepare-image.ps1` | Output → `image/image.tar` |
| `scripts/make-image-tar.ps1` | Output → `image/image.tar` |
| `scripts/make-image-tar.sh` | Output → `image/image.tar` |
| `buildroot-external/board/ravios/x86_64/post-image.sh` | Migrate root `image.tar` into `image/`; seed under `image/` |
| `README.md` | Document new path |

## What you should do locally

1. Move existing archives if present:
   ```text
   move artifacts\ravios-apps\chromium\image.tar artifacts\ravios-apps\chromium\image\image.tar
   move artifacts\ravios-apps\webui\image.tar   artifacts\ravios-apps\webui\image\image.tar
   ```
2. Re-run prepare scripts or rebuild so new tars land under `image/`.
3. Runtime already searches `image/` first — no ravi change required for this fix.
