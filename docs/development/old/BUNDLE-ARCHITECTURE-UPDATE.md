# Bundle Application Manager — Project Update

This tree includes the full Bundle Architecture implementation (Phases 1–8)
on top of the original RaviOS application-manager baseline.

## Runtime (rootfs-overlay)

| Path | Notes |
|------|--------|
| `usr/bin/ravi` | Bundle-only list/start; import; refresh |
| `usr/libexec/ravios/app-runtime.sh` | resolve, image archive path, config integration |
| `usr/libexec/ravios/bundle-validator.sh` | **New** — Level 1/2 validation |
| `usr/libexec/ravios/config-files.sh` | Managed configs under Bundle `configs/` |

## Application seeds

`artifacts/ravios-apps/{chromium,ollama,portainer,arcane,webui}/`  
Standard Bundle layout; Chromium uses `resources.config_files`.

## Documentation

| Document | Topic |
|----------|--------|
| `bundle-architecture.md` | SSOT and resolution flow |
| `bundle-manifest-reference.md` | app.json fields |
| `bundle-config-lifecycle.md` | config_files lifecycle |
| `bundle-import-refresh.md` | import / refresh |
| `bundle-acceptance-checklist.md` | Acceptance mapping |
| `RaviOS-System-Capability-Config-Provisioning.md` | **Future** capability profile + auto config |
| `Application-Manager-Config.md` | Original design roadmap |
| `BUNDLE-ARCHITECTURE-UPDATE.md` | This summary |

## Design source

Implementation follows `Application-Manager-Config.md`.
