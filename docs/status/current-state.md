# Current project state

**Snapshot date:** 2026-12-09  
**Status:** active development; implementation snapshot reviewed from the repository supplied for this documentation update.

This page is the concise source of truth for what the current source tree contains. It distinguishes repository evidence from runtime evidence. A file or configuration entry proves that a feature is integrated into the source; it does not, by itself, prove that the feature boots or works on every target machine.

## Project definition

RaviOS is a custom x86-64 Linux system assembled with Buildroot. Its design keeps the host focused on operating-system responsibilities and uses Docker as the application/service runtime. The graphical desktop is a native host Wayland session based on Niri; it is not a desktop running inside a Docker container.

## Implementation snapshot

| Area | Current source state | Evidence / boundary |
|---|---|---|
| Build system | Buildroot 2026.08.2, external tree, x86-64 defconfig | `buildroot-version.txt`, `buildroot-external/` |
| Kernel | Linux kernel configured as 7.3.3 | `ravios_x86_64_defconfig` and board kernel config |
| Root filesystem | Buildroot ext4 image; configured image size is explicit | Defconfig; installed filesystem can later be expanded by installer |
| Init/services | SysV-style `/etc/init.d` scripts | `rootfs-overlay/etc/init.d/` |
| Docker | Docker Engine + CLI built into target; Docker Data readiness checked before daemon start | Defconfig, `S50docker-data`, `S60dockerd` |
| Desktop | Niri/Wayland components and RaviOS session integration are present | Buildroot packages, overlay and session scripts; the session helper intentionally defers compositor startup until login |
| App management | `ravi` CLI, manifest-driven runtime, Bundle validation and service-side discovery | `/usr/bin/ravi`, `/usr/libexec/ravios/`, `S70ravios-apps`, `S71ravios-app-cli` |
| App seeds | Chromium and Ollama Bundle directories and image/model archives are present in the supplied artifacts tree | `artifacts/ravios-apps/` |
| Bare-metal layout | EFI, RootFS A, RootFS B, STATE and DOCKER partitions are provisioned by installer tooling | `create-ravios-partitions.sh` |
| Installer payload | RootFS, kernel, EFI tree and Docker Data seed can be packaged | `package-install-payload.sh`, `install-ravios-payload.sh` |
| A/B lifecycle | Slot status, staging, rollback and boot-state tools are present | `manage-ravios-ab-slot.sh`, `manage-ravios-lifecycle.sh` |
| Build logs | Timestamped host-side logs are captured by `build.sh` | `artifacts/logs/` and build driver |
| System inventory | Bash generator reads the active Buildroot output | `tools/generate-system-inventory.sh` |

## Validation status

The documentation update involved static inspection of the supplied source and a dry-run/application check of the previously prepared application-seed + Bash inventory/logging patch. The checked-in `docs/system-inventory.md` still carries a generated timestamp of 2026-12-02, so it is a historical build snapshot until the next successful build refreshes it. This update did **not** run a complete Buildroot compilation, boot a VM, write to a physical disk, or perform hardware validation.

| Validation level | Status in this review |
|---|---|
| Repository structure and source references | Inspected |
| Documentation patch applicability | To be checked against the intended working-tree baseline; patch is generated against the source snapshot with the app-seed/Bash inventory patch applied |
| Shell syntax for every project script | Not comprehensively executed as part of this documentation-only update |
| Full Buildroot build | Not run |
| QEMU/VM boot | Not run |
| Bare-metal installation / A-B update / rollback | Not run |
| GPU, audio, Wi-Fi and application runtime on target hardware | Not re-tested in this review |

The user has previously reported reaching a working Wayland desktop. That is useful project history, but this repository review does not independently reproduce that result.

## Current milestone

The project has moved beyond a minimal Docker-only boot prototype. The current source combines a Buildroot-based x86-64 OS, Docker runtime with a separately provisioned Docker Data partition, a native Niri desktop integration, a manifest-driven Docker application manager, and a safety-gated bare-metal installer with A/B RootFS tooling.

The milestone is therefore **integration and reliability**, not initial feasibility. The next work should prioritize repeatable end-to-end evidence and documentation synchronized with the code, rather than adding another major subsystem immediately.

See [the December 2026 integration milestone](../milestones/2026-12-integration-baseline.md).

## Known gaps and follow-up priorities

1. **Reproducible validation:** define a small automated smoke-test sequence for build outputs, payload validation, loop-device installation, boot and A/B state transitions.
2. **Desktop verification:** record the exact target hardware, login/session command, compositor status, display path and known GPU limitations for the successful desktop run.
3. **Application runtime security:** review container privileges, device access, user namespaces and Chromium sandbox behavior per app; do not infer security from the generic runtime baseline alone.
4. **Application Bundle contract:** maintain one current manifest reference and validate every shipped Bundle against it.
5. **Recovery documentation:** document failure recovery for missing/mismatched Docker Data, failed RootFS slot, EFI/GRUB repair and interrupted updates.
6. **Release identity:** define RaviOS versioning independently from the Buildroot release and record a source revision/build ID in every install payload.
7. **Licensing:** add an explicit project license and clarify third-party component/license notices before distributing images.

## Update policy

Update this page whenever a milestone changes the implemented architecture, build workflow, installation contract or validation state. Keep claims conservative: `implemented` is not synonymous with `verified`.
