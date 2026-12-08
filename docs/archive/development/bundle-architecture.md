# RaviOS Application Manager – Bundle Architecture

**Status:** Implemented (Phases 1–8)  
**Primary path:** `/var/lib/docker/ravios-apps/<app>/`  
**Runtime:** POSIX shell + BusyBox + Docker CLI (no Python/jq/Node required)

## Principle

An application is **not** merely a Docker image. It is a complete, validated,
self-contained **Bundle**. Docker stores images and runs containers; the
Application Manager owns definition, configuration lifecycle, resources,
dependencies, and CLI management. The Bundle directory is the Single Source of
Truth (SSOT).

## Directory layout

```text
/var/lib/docker/ravios-apps/<app>/
├── app.json              # authoritative manifest (required)
├── image/                # Docker image archive(s), retained after load
│   └── *.tar
├── config/               # pristine sources shipped with the Bundle
├── configs/              # runtime-managed persistent copies
│   └── <name>/
│       ├── config
│       ├── .version
│       └── backups/
├── scripts/              # only executed when explicitly referenced
└── assets/               # static resources referenced by the app
```

## Resolution flow (normal operations)

```text
User command (ravi start|stop|… or /usr/bin/<cli_name>)
        │
        ▼
  find Bundle under SEED_ROOT
        │
        ▼
  bundle-validator (Level 2)
        │
        ▼
  read app.json
        │
        ▼
  resolve depends_on (valid Bundles only)
        │
        ▼
  resolve_config_files → VOLUME mounts + CONFIG_CHANGED
        │
        ▼
  resolve_resources (display/gpu/audio/networks/volumes)
        │
        ▼
  ensure image (local → Bundle archive → registry → mirror)
        │
        ▼
  recreate container if CONFIG_CHANGED, else start/create
```

Raw Docker images are **never** auto-registered. Temporary manifests are
**never** created on the normal path.

## Components

| Path | Role |
|------|------|
| `/usr/bin/ravi` | CLI: list, status, start/stop, import, refresh, install-cli |
| `/usr/libexec/ravios/app-runtime.sh` | Bundle resolve, resources, image ensure, helpers |
| `/usr/libexec/ravios/bundle-validator.sh` | Independent Level-1 / Level-2 validation |
| `/usr/libexec/ravios/config-files.sh` | Managed config lifecycle under Bundle `configs/` |
| `/usr/libexec/ravios/config-files-parser.awk` | Parse `resources.config_files` from app.json |
| `/usr/libexec/ravios/providers/*` | display, gpu, audio, network, volume |

## Related docs

- [Manifest field reference](bundle-manifest-reference.md)
- [Configuration lifecycle](bundle-config-lifecycle.md)
- [Import and refresh](bundle-import-refresh.md)
- [Acceptance checklist](bundle-acceptance-checklist.md)
- Design source: `Application-Manager-Config.md`
