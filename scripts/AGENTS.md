# Agent instructions — `scripts/`

- These are host-invoked tools; distinguish them from target init/service scripts under `buildroot-external/rootfs-overlay/`.
- Read `scripts/README.md` and `docs/operations/installation.md` before changing disk, payload, EFI or lifecycle behavior.
- Preserve explicit confirmation tokens, target-disk identity checks, dry-run paths and fail-closed behavior.
- Never test destructive operations against a real disk by default. Prefer read-only discovery, loop devices and VMs.
- Keep payload packaging separate from physical installation.
- Validate Bash scripts with `bash -n`; verify actual behavior with the narrowest safe test.
- Update the script README and central operations guide when commands, safety behavior, payload layout or lifecycle contracts change.
