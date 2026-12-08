# RaviOS system architecture

## 1. Purpose and design boundary

RaviOS is a custom x86-64 Linux operating system built with Buildroot. Its central design choice is to keep the host operating system relatively small and make Docker the standard runtime for application and service workloads.

The host owns responsibilities that require direct access to the kernel or physical machine: boot, device discovery, input, graphics and audio foundations, storage mounts, persistent-state checks, networking, essential system services, Docker Engine and the native Wayland/Niri graphical session.

Applications such as Chromium, Ollama and management tools are represented as RaviOS Bundles and run through Docker. Niri itself is a host-side compositor, not an application container.

## 2. Build-time architecture

```mermaid
flowchart TB
  HOST[Ubuntu development host] --> DOCKER[Docker Engine + Compose v2]
  DOCKER --> DEV[ravios-dev build container]
  DEV --> BR[Buildroot 2026.08.2 source]
  BR --> EXT[RaviOS Buildroot external tree]
  EXT --> TARGET[Target RootFS + kernel + EFI artifacts]
  TARGET --> PAYLOAD[Install payload]
  ART[artifacts/ravios-apps Bundles] --> PAYLOAD
```

The external tree is mounted read-only into the development container. Buildroot source, output, download cache and compiler cache are persistent named Docker volumes. The repository's `artifacts/` directory is mounted for host-visible outputs and prepared application Bundles.

The host build driver is `build.sh`. The development image and initializer are under `docker/development/`; the Compose service is `ravios-dev`.

## 3. Runtime architecture

```mermaid
flowchart TB
  FW[UEFI firmware] --> GRUB[EFI / GRUB]
  GRUB --> K[Linux kernel]
  K --> ROOT[Active RootFS slot A or B]
  ROOT --> INIT[SysV-style init and essential services]
  INIT --> NET[Network / device / session services]
  INIT --> STATE[Persistent STATE area]
  INIT --> DD[Docker Data ext4 partition]
  DD --> DOCKER[Docker Engine]
  DOCKER --> APP[Validated RaviOS Bundles]
  ROOT --> WAYLAND[Wayland + Niri session after login]
```

This is a logical view of the installed system. The exact bootloader configuration and mount behavior are implemented by board and installer scripts; consult those scripts when changing boot or storage behavior.

### Host graphical session

The Buildroot configuration includes Niri/Wayland-related components and the RootFS overlay contains RaviOS session helpers. The session init script prepares runtime directories but deliberately does not start Niri at boot. The compositor is deferred until the local login/session path to avoid racing with getty and seat ownership.

### Docker Data dependency

Docker's data root is placed on a separate ext4 partition mounted at `/var/lib/docker`. The `S50docker-data` service checks readiness and partition identity; `S60dockerd` refuses to start Docker if the expected data filesystem is not ready and mounted. This is an intentional fail-closed dependency: RaviOS should not silently start Docker against the RootFS when its persistent Docker Data partition is absent or mismatched.

The `S70ravios-apps` service runs after Docker and discovers application Bundles under `/var/lib/docker/ravios-apps/`. `S71ravios-app-cli` refreshes command symlinks for valid applications.

## 4. Storage and installation model

The bare-metal partitioning tool provisions an installation-specific GPT layout using labels with a `RAVIOS-<id8>-` prefix. The current layout includes:

| Partition | Purpose |
|---|---|
| EFI | Boot files and installation identity |
| ROOTA | First RootFS slot |
| ROOTB | Second RootFS slot |
| STATE | Persistent RaviOS state outside the replaceable RootFS |
| DOCKER | Docker data root and application Bundle storage |

Partition sizes are implementation parameters in `scripts/create-ravios-partitions.sh`; do not treat provisional defaults as immutable product requirements. PARTUUID/PARTLABEL identity is used to avoid operating on an unrelated partition.

The RootFS image is packaged as a filesystem image and written into the selected slot. The installer then checks and expands the filesystem to fill the target slot. Consequently, the configured Buildroot image size and the final partition capacity are different concepts.

The build can optionally create a `disk.img` for VM/smoke testing. The default bare-metal workflow packages the RootFS, kernel, EFI files and Docker Data seed without requiring an embedded full-size Docker Data partition in `disk.img`.

## 5. Application Bundle model

A Bundle is a directory containing an `app.json` manifest and optional image archives, configuration, scripts and assets. Source Bundles are kept in the repository under `artifacts/ravios-apps/`.

During payload packaging, host-side Bundle content is copied into the Docker Data seed tree. On the installed system, Docker Data is mounted at `/var/lib/docker`, making the Bundles available under `/var/lib/docker/ravios-apps/`.

The application manager separates Bundle metadata and app-specific files, Docker images, named Docker volumes/persistent app data, and transient container state. The `ravi` CLI and `/usr/libexec/ravios/app-runtime.sh` are the primary runtime entry points. The authoritative behavior is the current manifest parser, validator and runtime code; old manifest proposals in `archive/` are historical only.

## 6. Source-of-truth map

| Concern | Primary implementation |
|---|---|
| Buildroot release | `buildroot-version.txt` |
| Target configuration | `buildroot-external/configs/ravios_x86_64_defconfig` |
| Kernel configuration | `buildroot-external/board/ravios/x86_64/linux.config` |
| Buildroot packages | `buildroot-external/package/` |
| Installed target files | `buildroot-external/rootfs-overlay/` |
| Board image generation | `buildroot-external/board/ravios/x86_64/post-build.sh`, `post-image.sh`, genimage configs |
| Host build orchestration | `build.sh`, `docker-compose.yml` |
| Install payload contract | `scripts/package-install-payload.sh`, `scripts/validate-install-payload.sh` |
| Partition and installation workflow | `scripts/create-ravios-partitions.sh`, `scripts/install-ravios-payload.sh`, `scripts/ravios-oneclick.sh` |
| A/B slot lifecycle | `scripts/manage-ravios-ab-slot.sh`, `scripts/manage-ravios-lifecycle.sh` |
| Application runtime | `rootfs-overlay/usr/bin/ravi`, `rootfs-overlay/usr/libexec/ravios/`, init scripts |
| Host inventory | `tools/generate-system-inventory.sh` |

## 7. Architectural invariants

1. Do not make ordinary build commands write to physical disks.
2. Keep Buildroot customizations in the external tree, not in an unmanaged Buildroot source checkout.
3. Keep Docker Data separate from the replaceable RootFS and fail closed when its identity or mount state is invalid.
4. Do not silently delete persistent Docker volumes when removing an application.
5. Keep RootFS A/B slot selection and boot-state transitions explicit and recoverable.
6. Keep the compositor lifecycle tied to login/session ownership, not a boot-time background launch.
7. Distinguish source integration from runtime verification in documentation and milestone reports.
