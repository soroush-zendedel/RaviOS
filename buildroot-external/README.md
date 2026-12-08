# RaviOS Buildroot External Tree

## Purpose

This directory is RaviOS's project-owned Buildroot external tree. It contains the target configuration and integration maintained by RaviOS; the pinned upstream Buildroot source and generated output live in the development container's persistent volumes.

## Structure

| Path | Responsibility |
|---|---|
| `external.desc`, `external.mk`, `Config.in` | Buildroot external-tree identity and package/config integration |
| `configs/ravios_x86_64_defconfig` | RaviOS x86-64 target configuration |
| `board/ravios/x86_64/` | Kernel config, bootloader config, image layouts and Buildroot post-build/post-image hooks |
| `package/` | RaviOS-specific or locally integrated Buildroot package recipes |
| `rootfs-overlay/` | Files installed into the target RootFS, including init services and runtime helpers |

## Source-of-truth boundaries

- Pin the upstream Buildroot release in the repository's `buildroot-version.txt`.
- Keep RaviOS-specific changes in this external tree rather than editing the upstream Buildroot checkout inside a volume.
- Package selection belongs in the defconfig; package recipe behavior belongs in its package directory.
- Kernel options belong in `board/ravios/x86_64/linux.config` and must remain consistent with the defconfig's kernel integration.
- Target files and services belong in `rootfs-overlay/`.
- Image generation and board hooks belong in `board/ravios/x86_64/`.

## Development

Use the root `./build.sh` driver and the guide at `docs/getting-started/building.md`. Do not manually edit generated files under Buildroot output and expect them to persist.

## Validation

Start with the narrowest relevant checks:
- Buildroot config/recipe review for package changes.
- `sh -n` for target scripts that use BusyBox/POSIX `sh`.
- `bash -n` only for target scripts explicitly written for Bash.
- A targeted Buildroot package rebuild, followed by a normal build when appropriate.

A successful package build does not prove the installed service or boot path works. Record runtime/boot evidence separately.

## Related documentation

- [System architecture](../docs/architecture/system-architecture.md)
- [Build guide](../docs/getting-started/building.md)
- [Development workflow](../docs/development/workflow.md)
- [Current state](../docs/status/current-state.md)
