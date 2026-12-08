# Installation and storage operations

## 1. Scope and safety

RaviOS separates image construction from physical-disk installation:

- `build.sh` builds the operating-system artifacts. It does not write a physical disk.
- `package-install-payload.sh` packages the current RootFS, kernel, EFI files and Docker Data seed.
- The partitioning and installation scripts perform the separate bare-metal workflow.

Partition creation and payload installation are destructive operations. Before using them on a real disk:

1. Back up important data.
2. Identify the target disk by stable device identity, model and capacity; never rely only on `/dev/sdX` naming.
3. Read the disk discovery and dry-run output in full.
4. Confirm the proposed free-space extent and partition layout.
5. Do not bypass the confirmation-token checks.

## 2. Main tools

| Script | Responsibility |
|---|---|
| `scripts/discover-disks.sh` | Read-only disk discovery, inspection and planning |
| `scripts/create-ravios-partitions.sh` | Create RaviOS GPT partitions; supports a loop-file test mode |
| `scripts/package-install-payload.sh` | Package the Buildroot outputs and application seed content |
| `scripts/validate-install-payload.sh` | Validate payload files, manifest and checksums |
| `scripts/install-ravios-payload.sh` | Write EFI and RootFS payload to identified partitions/slots |
| `scripts/configure-ravios-efi-boot.sh` | Configure EFI boot files/entries |
| `scripts/manage-ravios-ab-slot.sh` | Inspect and mutate A/B slot state with explicit gates |
| `scripts/repair-ravios-efi.sh` | EFI/GRUB repair workflow |
| `scripts/ravios-oneclick.sh` | Orchestrate build, install, update, status and removal flows |
| `scripts/verify-ravios-end-to-end.sh` | Verify an installed system against its identity record |

## 3. Safe preparation sequence

Build and package first:

```bash
./build.sh
./scripts/package-install-payload.sh
```

Validate the exact generated payload directory:

```bash
./scripts/validate-install-payload.sh artifacts/install-payload-<timestamp>
```

Inspect disks in read-only mode:

```bash
./scripts/discover-disks.sh list
./scripts/discover-disks.sh show /dev/<target-disk>
./scripts/discover-disks.sh plan /dev/<target-disk> --size 16G
```

The exact planning options are available from `./scripts/discover-disks.sh --help`.

## 4. Loop-device testing

The partition creation tool provides a loop-test mode that operates on a sparse image under `artifacts/`, rather than a physical disk:

```bash
./scripts/create-ravios-partitions.sh --loop-test
```

Use this path to exercise partition layout and filesystem creation before testing on real hardware. Remove loop-test artifacts only after confirming they are not needed.

## 5. Real-disk writes

The real-device path requires an explicit confirmation token. For example, the partition creation script documents:

```bash
./scripts/create-ravios-partitions.sh \
  --device /dev/<target-disk> --size 16G --dry-run
```

Only after reviewing the plan should an operator consider the real write path and its required token (`YES-WRITE-PARTITIONS`). The payload writer has a separate gate (`YES-WRITE-PAYLOAD`). Other operations have their own purpose-specific tokens. Do not reuse a token from one operation for another.

This guide intentionally does not provide a copy-paste real-disk write command. Read the target script's usage text and confirmation checks for the exact arguments required by the current source version.

## 6. A/B RootFS and persistent storage

The current installer layout includes:

- EFI partition;
- RootFS A and RootFS B partitions;
- STATE partition;
- Docker Data partition.

The installer writes the RootFS image into a selected slot and expands the filesystem to the slot's available capacity. A/B management tools handle slot staging, active-slot selection, boot confirmation and rollback. Always inspect the installation identity record and slot status before a state transition.

Docker Data is separate from RootFS. The boot-time Docker Data service checks the expected partition identity and ext4 mount before allowing Docker Engine to start. Do not manually point Docker at a fallback directory on RootFS to work around a missing data partition; diagnose the mount/identity problem instead.

## 7. Recovery and removal

EFI repair, A/B rollback, lifecycle removal and end-to-end verification are separate operations with their own identity checks and confirmation gates. Use the scripts' `--help` output and the identity record created during installation. Never delete partitions by matching only a human-readable filesystem label when the installation identity can be checked.

## 8. What is not proven by a successful build

A successful Buildroot build does not prove that:

- the selected physical disk has enough contiguous free space;
- the firmware accepts the generated EFI boot path;
- a particular machine's GPU, Wi-Fi, audio or suspend hardware works;
- an A/B update and rollback succeeds on every firmware/device combination.

Record these as separate test results for each supported hardware target.
