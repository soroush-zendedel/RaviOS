# Host developer tools

## Purpose

`tools/` contains host-side developer utilities that support the build workflow without becoming part of the target RootFS.

## Current tools

| File | Responsibility |
|---|---|
| `generate-system-inventory.sh` | Reads the active Buildroot output from the `ravios-dev` container and atomically generates `docs/system-inventory.md` |
| `generate-system-inventory.ps1` | PowerShell counterpart retained for compatible host workflows |

## Inventory contract

The generated inventory describes a particular Buildroot output/build ID. It is not a hand-maintained architecture document and it does not prove runtime behavior.

Run the Bash generator from the repository root while the development container is running:

```bash
./tools/generate-system-inventory.sh
```

Optional positional arguments are defined in the script itself: container, build ID, Docker Data mode, disk size and output path. Inspect the current script before relying on optional arguments.

## Development rules

- Keep tools host-only unless there is an explicit target-side requirement.
- Prefer the existing Bash implementation for inventory generation; do not add a host Python dependency without a documented reason.
- Preserve atomic output behavior so a failed generation does not destroy the previous report.
- Do not hand-edit `docs/system-inventory.md`.
- Update this README if tool ownership, inputs, outputs or invocation changes.

## Validation

Run `bash -n tools/generate-system-inventory.sh` for syntax changes. For behavior changes, test against an available Buildroot output and compare generated facts with the source configuration. Record when no active build container/output is available.
