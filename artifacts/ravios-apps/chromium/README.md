# Chromium application Bundle

## Purpose

This directory is the source Bundle for the RaviOS Chromium application. It is distinct from `docker/chromium/`, which contains the Docker image build context and image preparation helpers.

## Bundle contents

| Path | Responsibility |
|---|---|
| `app.json` | Bundle identity, image/container names, launch command, resources, persistent volume and security settings |
| `config/90-ravios-downloads.json` | Managed Chromium download policy |
| `image/` | Optional offline Docker image archive; generated archive is not source code |

The manifest currently identifies version `1.7.3`, image `ravios-chromium:latest`, CLI alias `chromium`, and `autostart: false`. Verify the manifest itself before relying on this summary after future changes.

## Image preparation

Use the helper in `docker/chromium/`:

```sh
./docker/chromium/build.sh
```

The helper builds the image from `docker/chromium/` and saves it as `artifacts/ravios-apps/chromium/image/image.tar`. A PowerShell helper is also present. Check the component README for its invocation and current behavior.

## Runtime contract

The current manifest requests display, GPU and audio resources, uses the shared `ravios-net` network, and declares persistent volume `ravios-data-chromium` mounted at `/data`. It configures a managed downloads policy and a Wayland-oriented Chromium command.

The manifest description mentions a non-root user and user-namespace sandbox, while the manifest also sets `seccomp=unconfined`. Do not describe the browser as securely sandboxed based on the manifest alone. Verify effective Chromium sandbox state and container security options on the target; update this README if those facts change.

## Validation

- Validate `app.json` with the active Bundle validator.
- Build and inspect the Docker image when Docker is available.
- Confirm archive discovery/import through the current packaging/runtime path.
- On target, test launch, display, GPU/audio behavior, persistence and sandbox state separately.

A successful image build does not prove target runtime or sandbox behavior.

## Related documentation

- [Chromium image builder](../../../docker/chromium/README.md)
- [Application management](../../../docs/operations/application-management.md)
