# Host-side scripts

## Purpose

`scripts/` contains host-invoked RaviOS installation, payload, disk discovery, partitioning, EFI, A/B lifecycle and verification tools. These scripts are separate from the normal image build driver (`build.sh`) and may perform privileged or destructive operations.

## Main groups

| Group | Representative scripts | Responsibility |
|---|---|---|
| Payload | `package-install-payload.sh`, `validate-install-payload.sh` | Assemble and validate install payloads; packaging does not write to a physical disk |
| Discovery/planning | `discover-disks.sh`, `create-ravios-partitions.sh` | Inspect target disks and provision the RaviOS layout |
| Installation/EFI | `install-ravios-payload.sh`, `configure-ravios-efi-boot.sh`, `repair-ravios-efi.sh` | Install payload and configure/repair boot files |
| Persistent data | `configure-ravios-docker-data.sh`, `configure-ravios-immutable-state.sh` | Prepare persistent Docker Data and STATE areas |
| Lifecycle | `manage-ravios-ab-slot.sh`, `manage-ravios-lifecycle.sh` | Slot status, staging, activation, confirmation and rollback |
| Safety/verification | `check-ravios-swap-safety.sh`, `verify-ravios-end-to-end.sh`, `ravios-oneclick.sh` | Safety checks, end-to-end verification and interactive orchestration |

PowerShell helpers coexist for selected workflows. Check the script's own usage before assuming command-line parity between `.sh` and `.ps1` versions.

## Safety boundary

- Read the script and its help/usage before invoking it.
- Start with read-only discovery and dry-run/loop-device modes.
- Confirm target disk identity and backup status before any physical write.
- Never bypass explicit confirmation tokens or destructive-operation guards.
- Do not test partition/install changes against a user's real disk as a default validation step.
- Do not confuse `build.sh` or payload packaging with installation; the build driver does not install to a physical disk.

## Development and validation

Use the central [installation guide](../docs/operations/installation.md). Run `bash -n` for Bash scripts and `sh -n` for POSIX/BusyBox shell scripts, then use loop-device or VM tests where relevant. Syntax validation alone is not an installation test.

## Related documentation

- [Installation and storage operations](../docs/operations/installation.md)
- [Build guide](../docs/getting-started/building.md)
- [Branch workflow](../docs/development/branch-workflow.md)
