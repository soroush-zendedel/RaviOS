# RaviOS Open WebUI image helper

This directory contains a Dockerfile and PowerShell helper for preparing an Open WebUI image. It is an image-preparation component, not by itself a complete installed RaviOS application Bundle.

## Files

| File | Purpose |
|---|---|
| `Dockerfile` | Adds RaviOS packaging metadata to the upstream Open WebUI image |
| `prepare-image.ps1` | Builds or exports the image to `artifacts/ravios-apps/webui/image/image.tar` |

## Prepare the image

```powershell
.\docker\webui\prepare-image.ps1
# Force a rebuild/export:
.\docker\webui\prepare-image.ps1 -Force
```

To make this image installable and manageable through `ravi`, a valid Bundle manifest must also exist at `artifacts/ravios-apps/webui/app.json`. The reviewed repository snapshot does not contain that manifest, so do not assume that preparing the image alone makes WebUI appear in `ravi list` or start automatically.

For the Bundle contract and seed process, see [Application management](../../docs/operations/application-management.md).
