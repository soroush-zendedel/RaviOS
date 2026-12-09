# Agent delivery tools

These scripts are development-host utilities only. They are not installed into RaviOS rootfs.

## Create a delivery

Run from a clean task branch after all intended changes and commit records have been committed:

```bash
scripts/development/create-patch.sh <exact-base-commit> [output.zip]
```

The default archive is written beside the repository, not inside it. The generator requires Python 3 and Git. It creates a binary-safe patch, manifest, README, and packaging-validation report. It checks the patch against a disposable worktree at the declared base.

## Validate a delivery

From a clean integration checkout whose HEAD is exactly the manifest base commit:

```bash
scripts/development/validate-patch.sh /path/to/delivery.zip
```

Validation is read-only. It does not extract or apply the patch. After review, apply it explicitly as described in `docs/development/agent-protocol/integration-review.md`.
