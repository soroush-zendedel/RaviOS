# RaviOS Docker Data — architecture, boot failure analysis, and fix

**Date:** 2026-12-07  
**Status:** Root cause identified and fixed in overlay + install path

---

## 1. Intended architecture (bare-metal)

Docker Engine must **never** use the immutable RootFS for `/var/lib/docker`.

| Component | Role |
|-----------|------|
| GPT partition | Dedicated data volume, created by `create-ravios-partitions.sh` |
| PARTLABEL | `RAVIOS-<id8>-DOCKER` |
| FS LABEL | `RAVIOS-DOCKER` |
| FS UUID | **Random at install time** (not fixed) |
| Mount point | `/var/lib/docker` |
| Boot order | `S50docker-data` (discover + mount) → `S60dockerd` (gate + start) |
| Optional conf | `/etc/ravios/docker-data.conf` with `DISK_ID=` / `PARTUUID=` written by `install-ravios-payload.sh` |

Discovery priority:

1. Explicit selection from `docker-data.conf` (PARTUUID + disk), if present  
2. Else scan candidates: PARTLABEL `RAVIOS-*-DOCKER` or LABEL `RAVIOS-DOCKER`  
3. Prefer candidate on the boot disk; reject ambiguity  
4. Fail closed if nothing valid  

Legacy images that still use UUID `66666666-…` and label `revayat` remain accepted as a compatibility path only.

---

## 2. What the boot photos showed

### Earlier failure
```text
Checking Docker Data: UNAVAILABLE (not found: no_valid_candidate)
```
Discovery still looked for the **legacy** fixed UUID/label while the installer had created `RAVIOS-*-DOCKER`.

### Later failure (after partial fix)
```text
Checking Docker Data: OK          # S50: discover + mount of nvme0n1p9 succeeded
…
Checking Docker Data: FAIL (invalid filesystem)
Refusing to start Docker without valid Docker Data.
```

`S50docker-data` mounted the correct partition.  
`S60dockerd` then **re-validated** the volume with the old rules:

```sh
DATA_UUID="66666666-6666-6666-6666-666666666666"
DATA_LABEL="revayat"
# required ACTUAL_UUID and ACTUAL_LABEL to match those exactly
```

Installer volumes have LABEL `RAVIOS-DOCKER` and a random UUID → **invalid filesystem** → dockerd refused to start.

Client-side `docker` binary was present (`docker --version` worked); the daemon socket was not.

---

## 3. Fix applied

| File | Change |
|------|--------|
| `rootfs-overlay/usr/sbin/ravios-docker-data` | Discover by PARTLABEL/LABEL (and conf); hardened boot-disk resolution |
| `rootfs-overlay/etc/init.d/S60dockerd` | **Same validation policy** as discover — no mandatory fixed UUID |
| `scripts/install-ravios-payload.sh` | Writes `docker-data.conf` into RootFS slots after image write |
| `build.sh` / `post-image.sh` | Default: no embedded 16G docker-data in `disk.img` |

`S60dockerd` now accepts:

- LABEL `RAVIOS-DOCKER`, or  
- PARTLABEL matching `RAVIOS-*-DOCKER`, or  
- legacy UUID+label pair  

and still requires status `ready`, matching PARTUUID, and a correct mount of `/var/lib/docker`.

---

## 4. Operator recovery (this machine)

After copying the updated overlay into the tree:

```bash
./build.sh
./scripts/package-install-payload.sh
sudo ./scripts/ravios-oneclick.sh --update
# reboot into RaviOS
```

On a running system, temporary unblock (debug only):

```sh
# Inspect
cat /var/lib/ravios/docker-data/status
lsblk -o NAME,LABEL,PARTLABEL,PARTUUID,FSTYPE,MOUNTPOINT
blkid /dev/nvme0n1p9

# If status is ready and p9 is mounted at /var/lib/docker but dockerd was
# blocked only by the old S60 check, a rebuilt RootFS is still the real fix.
```

Do **not** point Docker at RootFS as a workaround.

---

## 5. Design notes / further improvements

1. **Single validation library** — keep discover and S60 rules identical (now aligned).  
2. **Conf is optional** — PARTLABEL scan is enough; conf makes multi-disk hosts deterministic.  
3. **No fixed FS UUID in product path** — fixed UUID was only suitable for a genimage-embedded test partition, not GPT installs.  
4. **Seed tree** — app tarballs may be copied onto the docker-data partition at install time; they are not a substitute for a valid mount.  
5. **A/B updates** — rewriting RootFS must keep writing `docker-data.conf` (install-ravios-payload) so explicit selection survives updates.

---

## 6. Acceptance checks

| Check | Expected |
|-------|----------|
| Cold boot | `S50` → status ready; `S60` → Checking Docker Data: OK; dockerd starts |
| `docker info` | Succeeds; Docker Root Dir under the data partition |
| `findmnt /var/lib/docker` | Source is the DOCKER PARTUUID device |
| RootFS full | Docker still runs (data not on RootFS) |
| Unplug/wrong volume | Fail closed; dockerd does not start |
