# RaviOS

**A compact, Docker-first Linux operating system for x86-64, built with Buildroot.**

RaviOS keeps the host system focused on boot, hardware, storage, networking, the graphical session, and the Docker runtime. Applications and development services are intended to run as Docker workloads, with persistent application data kept outside the replaceable operating-system image.

> **Project status:** active development. This repository contains the current implementation and build/installer tooling, but it is not yet a general-purpose, release-ready Linux distribution. See [Current project state](docs/status/current-state.md) for what is implemented, what has been verified, and what remains open.

## What is in the project?

- **Build system:** Buildroot 2026.08.2, maintained through a RaviOS external tree.
- **Target:** x86-64 UEFI systems; the configured Linux kernel version is recorded in the defconfig.
- **Host runtime:** minimal Buildroot userspace, SysV-style service scripts, Docker Engine and Docker CLI.
- **Desktop:** native Wayland session using Niri, with host-side session startup after login.
- **Applications:** manifest-driven RaviOS application Bundles, launched and managed through Docker.
- **Storage model:** separate EFI, A/B RootFS, persistent state and Docker Data partitions in the bare-metal installer layout.
- **Build environment:** Ubuntu host with Docker Engine and Docker Compose v2; Buildroot source, output, downloads and compiler cache live in named Docker volumes.

The implementation details and current limitations are documented in [the architecture guide](docs/architecture/system-architecture.md).

## Quick start: build RaviOS

### Requirements

- Ubuntu or a compatible Linux host.
- Docker Engine with permission to run Docker commands.
- Docker Compose v2 (`docker compose`).
- Git and the usual host utilities used by the scripts.
- Sufficient disk space and memory for a Buildroot + Linux kernel build. Build output and caches are stored in Docker named volumes.

### Build

```bash
# Clone or enter the repository, then:
chmod +x build.sh scripts/*.sh
./build.sh --help
./build.sh
```

The first build initializes the persistent Buildroot environment and may take considerable time while sources are downloaded and packages are compiled. Later builds reuse the named volumes.

Useful commands:

```bash
./build.sh --up                         # Start/initialize the development container only
./build.sh --status                     # Show container, volume and artifact status
./build.sh --refresh-config             # Re-apply the RaviOS defconfig
./build.sh --rebuild linux,grub2        # Rebuild selected Buildroot packages, then continue
./build.sh --clean                      # Remove generated image products; retain caches
./build.sh --clean-rootfs               # Also remove rootfs image products
./build.sh --fresh                      # Full Buildroot output rebuild; expensive
./build.sh --help
```

The build driver writes timestamped logs to `artifacts/logs/` and refreshes the generated [system inventory](docs/system-inventory.md) after a successful Buildroot build. The inventory generator is Bash-based; Buildroot's own development container still has its declared build dependencies.

For the complete workflow and option semantics, read [Building RaviOS](docs/getting-started/building.md).

## Build outputs and installation

The default build path is intended to produce the RootFS, kernel and EFI payload for the bare-metal installer. A VM `disk.img` is optional; it is not the normal output required by the bare-metal install flow.

Package the current build outputs before installation:

```bash
./scripts/package-install-payload.sh
```

This creates a timestamped directory under `artifacts/`. Inspect the generated payload and use the installer in its documented, interactive/safety-gated workflow. **Do not run partitioning or installation commands against a disk until you have identified the target disk, backed up important data, and reviewed the dry-run plan.**

Start with [Installation and storage operations](docs/operations/installation.md). The partitioning and payload scripts include explicit confirmation gates for real-device writes; these gates are intentional.

## Application Bundles

RaviOS applications are described by an `app.json` manifest and optional image archives, configuration, scripts and assets. Source Bundles and offline image seeds are kept under `artifacts/ravios-apps/`; the build/install packaging path copies them into the Docker Data seed area. At runtime, the application manager discovers Bundles under `/var/lib/docker/ravios-apps/`.

The `ravi` CLI provides operations such as:

```bash
ravi list
ravi status
ravi start <app>
ravi stop <app>
ravi logs <app>
ravi import --scan
ravi refresh
```

See [Application management](docs/operations/application-management.md) before creating or changing Bundles.

## Repository map

```text
.
├── build.sh                         # Ubuntu host build driver
├── buildroot-version.txt            # Pinned Buildroot release
├── buildroot-external/               # RaviOS Buildroot external tree
│   ├── board/ravios/x86_64/          # Board hooks, kernel config, image layout
│   ├── configs/                      # RaviOS defconfig
│   ├── package/                      # RaviOS-specific Buildroot packages
│   └── rootfs-overlay/                # Files installed into the target RootFS
├── docker/development/               # Build environment image and initializer
├── scripts/                          # Payload, partition, install and lifecycle tools
├── artifacts/ravios-apps/            # Source application Bundles and optional image seeds
├── tools/                            # Host-side inventory and developer utilities
└── docs/                             # User, architecture, operations and milestone docs
```

## Documentation

Before agent-assisted changes, read the repository [AGENTS.md](AGENTS.md). It provides a short reading map and links to the detailed development policies.

- [Documentation index](docs/README.md)
- [Current project state and milestone](docs/status/current-state.md)
- [System architecture](docs/architecture/system-architecture.md)
- [Build guide](docs/getting-started/building.md)
- [Installation and storage](docs/operations/installation.md)
- [Application Bundles and `ravi`](docs/operations/application-management.md)
- [Development workflow](docs/development/workflow.md)
- [Agent Development Standard](docs/development/agent-development-standard.md)
- [Documentation Policy](docs/development/documentation-policy.md)
- [Branch Development Workflow](docs/development/branch-workflow.md)
- [Architecture decisions](docs/decisions/README.md)
- [Generated system inventory](docs/system-inventory.md)

Historical design notes and superseded implementation records are preserved under [`docs/archive/`](docs/archive/).

## Safety and scope

- `build.sh` builds images; it does not install RaviOS to a physical disk.
- The installer and partition-management scripts are separate from the normal build flow.
- Never bypass confirmation tokens or use a real disk before reviewing the proposed layout.
- Docker Data is an independent persistent storage area; Docker is expected to start only after that storage passes its readiness and identity checks.
- A successful source build does not by itself prove that every device, desktop application, GPU path or installer scenario works. Check the current-state document for validation boundaries.

## License

No project-wide license declaration was found in the reviewed source tree. Until a license is added, do not assume the repository is available for unrestricted redistribution or reuse.
