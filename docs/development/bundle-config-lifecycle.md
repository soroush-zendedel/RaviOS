# Configuration File Lifecycle

Managed by `/usr/libexec/ravios/config-files.sh` (generic; no app-specific logic).

## Storage (SSOT)

Default location is **inside the Bundle**:

```text
<app-dir>/configs/<name>/config
<app-dir>/configs/<name>/.version
<app-dir>/configs/<name>/backups/
```

Optional override: `RAVIOS_CONFIG_ROOT` (absolute path) for migration/testing.

Pristine sources remain under `<app-dir>/config/` and are never modified by the
manager.

## Lifecycle

| Event | Behaviour |
|-------|-----------|
| First install | Copy source → managed `config`; write `.version` |
| Same version | Preserve managed file (user edits kept) |
| Version bump | Backup previous file under `backups/`; install new source; update `.version` |
| Application remove | Managed configs **preserved by default** (no automatic delete) |
| Read-only | Honour manifest `readonly` → Docker mount `:ro` |

## Runtime integration

On `ravi start` (non-`--temp`):

1. `resolve_config_files` runs before reuse/recreate decisions.
2. `CONFIG_CHANGED:<name>` forces container recreation so new mounts apply.
3. `VOLUME:host:container[:ro]` lines are merged into the docker run args.

Persistent application data volumes are independent of this path and are not
removed by config updates or container recreation.
