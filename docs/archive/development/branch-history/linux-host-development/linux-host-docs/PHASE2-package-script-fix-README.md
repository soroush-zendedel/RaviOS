# Phase 2 fix — package-install-payload.sh (symlink-safe rootfs copy)

**Date:** 2026-12-06  
**Problem:** First packaging run copied only ~1.5 KB because `rootfs.ext4` inside the build container is a symlink to `rootfs.ext2`. `docker cp` followed the path as a symlink stub, not the full image. Packaging then failed during `sha256sum` / before writing `manifest.json`.

## Fix

`scripts/package-install-payload.sh` now:

1. Resolves the real file with `readlink -f` (prefers `rootfs.ext2`, then `rootfs.ext4`).
2. Rejects any candidate smaller than 1 MiB.
3. Copies the resolved path.
4. Aborts if the host copy is still &lt; 1 MiB.
5. Only then writes `SHA256SUMS` and `manifest.json`.

`validate-install-payload.sh` is unchanged.

## Apply

```bash
cd ~/Desktop/RaviOS
# Replace scripts/package-install-payload.sh with the fixed file from this zip
chmod +x scripts/package-install-payload.sh

# Optional: remove the broken partial payload
rm -rf artifacts/install-payload-20261206-043346-1777809

./scripts/package-install-payload.sh
./scripts/validate-install-payload.sh artifacts/install-payload-*
```

Expect `rootfs.ext4` on the order of **~1.3 GiB** (not 1.5 KB).

## Safety

Still no physical-disk access; only reads from the `ravios-dev` container and writes under `artifacts/`.
