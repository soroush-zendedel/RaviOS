# Agent instructions — `tools/`

- Tools here run on the development host; do not add them to the target RootFS unless explicitly required.
- Read `tools/README.md` before changing inventory generation or developer utilities.
- Preserve atomic writes and failure behavior; a failed generator must not destroy the last valid report.
- Keep generated `docs/system-inventory.md` machine-generated; never hand-edit it.
- Avoid adding host runtime dependencies without a concrete need and documentation.
- Run syntax checks and, when available, test against a real active Buildroot output.
