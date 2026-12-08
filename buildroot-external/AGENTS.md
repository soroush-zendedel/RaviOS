# Agent instructions — `buildroot-external/`

- This is the RaviOS-owned Buildroot external tree. Do not edit the upstream Buildroot checkout or generated output as the canonical project source.
- Read this directory's README and `docs/getting-started/building.md` before changing packages, defconfig, kernel options, board hooks or target files.
- Keep package recipes, package selection, kernel config, board image generation and RootFS overlay in their established locations.
- Check dependencies and Buildroot Kconfig/make conventions before adding packages.
- Determine whether a script runs on the host or target. Target scripts may have only BusyBox applets and `/bin/sh`; do not assume Bash or GNU extensions.
- For target scripts, read `rootfs-overlay/AGENTS.md` as well.
- Record package/build evidence separately from boot/runtime/hardware evidence.
