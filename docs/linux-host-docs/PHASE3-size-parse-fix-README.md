# Phase 3 micro-fix — accept `--size 32G`

**Problem:** Size parser required a trailing `B` (`32GB` / `32GiB`), so `--size 32G` failed with `bad size`.

**Fix:** Unit may be `G`, `GB`, or `GiB` (same for M/K/T).

```bash
chmod +x scripts/discover-disks.sh
./scripts/discover-disks.sh plan /dev/nvme0n1 --size 32G
# Expected on your full NVMe: ERROR — no extent large enough / cannot plan without resizing
```

Free-space detection from the previous safety fix is unchanged and correct on your machine (~1.3 MiB free on nvme0n1, ~0.7 MiB on sda).
