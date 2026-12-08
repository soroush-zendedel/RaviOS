# Milestone — RaviOS integration baseline

**Date:** 2026-12-09  
**Milestone type:** source and architecture baseline  
**Status:** implementation integrated in the reviewed source snapshot; end-to-end validation remains incomplete.

## 1. Why this milestone exists

RaviOS has moved beyond the initial minimal-OS prototype. The repository now contains a broader system: Buildroot-based x86-64 image generation, Docker as the application runtime, a native Niri/Wayland session, application Bundles, persistent Docker Data storage, bare-metal installation tooling and A/B RootFS lifecycle scripts.

The immediate goal of this milestone is to establish a trustworthy project baseline and make the documentation reflect the current source rather than historical plans.

## 2. Included implementation areas

### Build and target system

- Buildroot release pinned through `buildroot-version.txt`.
- RaviOS external tree with x86-64 defconfig, board hooks, kernel config, package recipes and RootFS overlay.
- Ubuntu/Linux host build driver using Docker Engine and Compose v2.
- Persistent Buildroot source, output, download and compiler-cache volumes.
- Optional VM disk-image generation separated from the normal bare-metal payload path.

### Desktop and host services

- Wayland/Niri-related packages and session integration are present in the target configuration.
- Session startup is deferred until local login; the boot-time session init script does not launch the compositor.
- Network, audio, input, storage and Docker service integration is represented in the RootFS overlay and Buildroot configuration.

### Docker and applications

- Docker Engine and CLI are built into the target.
- Docker startup depends on the separately mounted and validated Docker Data filesystem.
- A manifest-driven `ravi` CLI and shared application runtime are present.
- Chromium and Ollama Bundle source directories and offline image/model archives are present in the supplied artifacts tree.
- Payload packaging seeds application Bundles into Docker Data rather than adding their image archives to the RootFS image.

### Installation and lifecycle

- Payload packaging and validation scripts are present.
- Disk discovery and partition planning tools are present.
- The partition layout includes EFI, RootFS A/B, STATE and DOCKER areas.
- Installation, EFI configuration/repair, A/B slot management, lifecycle and verification scripts are present.
- Real-device writes are guarded by explicit confirmation tokens.

### Build observability

- The host build driver records timestamped logs under `artifacts/logs/`.
- The Bash inventory generator reads active Buildroot output and refreshes `docs/system-inventory.md` after a successful build.

## 3. Evidence and validation boundary

This milestone is based on source inspection of the repository snapshot and a patch dry-run/application check for the combined application-seed and Bash inventory/logging changes.

The documentation review did not run a complete Buildroot build, QEMU boot, physical installation, A/B update/rollback or hardware test. The user has previously reported a working Wayland desktop; this milestone records that as user-reported progress, not as a reproduced test result.

## 4. Acceptance criteria for the next milestone

The integration baseline should be considered operationally validated only after the following are recorded:

1. A clean host build completes from the pinned Buildroot source.
2. Build logs are created for both successful and failed build attempts.
3. `docs/system-inventory.md` is regenerated from the final output and matches the generated config/package data.
4. The install payload passes its validator and includes the expected kernel, EFI, RootFS and app seeds.
5. Loop-device partition creation and payload installation complete without touching a physical disk.
6. A VM or target machine boots through EFI and selects a valid RootFS slot.
7. Docker starts only after the correct Docker Data partition is mounted.
8. At least one seeded application Bundle is validated, loaded and started through `ravi`.
9. The native Niri session starts after login and basic input/display/audio behavior is recorded.
10. A/B slot staging, boot confirmation and rollback are exercised in a controlled test environment.

## 5. Next milestone proposal

**Milestone: reproducible end-to-end boot and recovery.** Focus on the smallest repeatable test path that proves build → package → install (loop/VM) → boot → Docker Data → app startup → A/B recovery. Avoid adding major new subsystems until this path is repeatable and its logs/evidence are stored with the project.

## 6. Source references

- Build: `build.sh`, `docker-compose.yml`, `docker/development/`
- Target configuration: `buildroot-external/configs/ravios_x86_64_defconfig`
- Board integration: `buildroot-external/board/ravios/x86_64/`
- Host installer: `scripts/`
- Docker/app runtime: `buildroot-external/rootfs-overlay/usr/bin/ravi`, `usr/libexec/ravios/`, `etc/init.d/`
- Application sources: `artifacts/ravios-apps/`
- Inventory: `tools/generate-system-inventory.sh`
