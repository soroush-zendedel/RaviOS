# RaviOS — --fresh + automatic defconfig refresh path

## What was wrong

- `./build.sh --clean` / `--refresh-config` **exited without building**.
- After editing `buildroot-external` (packages, kernel fragments, overlay), a normal
  `./build.sh` often **reused the old `.config`** and package stamps, so changes
  did not show up unless you ran manual `make ravios_x86_64_defconfig` / `make clean`.
- Old Windows flow (`build.ps1 -Clean -CleanRootfs -RefreshConfig`) is replaced by one flag.

## What --fresh does

Keeps Docker volumes: **dl**, **ccache**, Buildroot **source**.

Removes / rebuilds:

1. Ephemeral images (`rootfs.ext*`, `disk.img`, genimage staging)
2. Buildroot **`make clean`** (package build trees under `output/build`)
3. **`ravios_x86_64_defconfig`** (same as your old `docker exec ... make ... defconfig`)
4. Full **`make`**
5. (oneclick only) **package-install-payload**

## Apply

```bash
cp build.sh                          <project>/build.sh
cp scripts/ravios-oneclick.sh        <project>/scripts/ravios-oneclick.sh
chmod +x build.sh scripts/ravios-oneclick.sh
```

## Commands

```bash
# Recommended after kernel / package / overlay / defconfig edits:
sudo ./scripts/ravios-oneclick.sh --fresh --yes

# Then install or A/B update the new payload:
sudo ./scripts/ravios-oneclick.sh --update --yes

# build.sh alone (no package step):
./build.sh --fresh

# Still available:
./build.sh --refresh-config   # only re-apply defconfig, no build
./build.sh --clean-rootfs     # only wipe image products
./build.sh                    # normal incremental build (reuses .config)
```

## build.sh vs legacy

| Topic | Status |
|-------|--------|
| Default `RAVIOS_DOCKER_DATA=None` | Correct for bare-metal / oneclick |
| `--docker-data Create` / `--export-image` | Optional **VM smoke** path only; not required for real device |
| `build.ps1` (VMware/Windows) | Legacy; Ubuntu path is `build.sh` + oneclick |
| Named volumes dl/ccache | Preserved by `--fresh` |

## When to use what

| Situation | Command |
|-----------|---------|
| Changed external package / kernel / overlay / defconfig | `--fresh --yes` then `--update --yes` |
| Only rebuilt same config, faster | `--build-only` or `--update --build --yes` |
| Wipe image files only | `--clean --yes` |
