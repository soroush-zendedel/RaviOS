# Application management

## 1. Overview

RaviOS applications are manifest-driven Bundles managed through Docker. The `ravi` command is the user-facing CLI; `/usr/libexec/ravios/app-runtime.sh` implements shared runtime behavior, and the Bundle validator checks application metadata before a Bundle is managed.

A raw Docker image is not automatically a RaviOS application. It must be represented by a valid Bundle. This keeps application identity, lifecycle settings, resource requests, persistent volumes and optional configuration in one application-specific directory.

## 2. Bundle locations

| Location | Purpose |
|---|---|
| `artifacts/ravios-apps/<app>/` | Source Bundle in the development repository |
| `artifacts/ravios-apps/<app>/app.json` | Application manifest |
| `artifacts/ravios-apps/<app>/image/` | Optional offline Docker image archive(s) |
| `artifacts/ravios-apps/<app>/config/` | Optional configuration files |
| `artifacts/ravios-apps/<app>/models/` | Optional model/data archives for an application |
| `/var/lib/docker/ravios-apps/<app>/` | Installed Bundle location on the Docker Data filesystem |
| `/var/lib/docker/volumes/` | Docker-managed named-volume data |

Payload packaging copies host-side application Bundles into the Docker Data seed tree. At runtime, the Docker Data filesystem is mounted at `/var/lib/docker`, making the Bundles available to the app services.

## 3. CLI commands

The current `ravi` CLI exposes these main operations:

```bash
ravi list
ravi status [app]
ravi start <app> [--temp]
ravi stop <app>
ravi restart <app>
ravi remove <app>
ravi logs <app>
ravi import <image> [--name <cli_name>] [--update]
ravi import --scan [--yes]
ravi refresh
ravi install-cli
```

Use `ravi --help` on the target system for the exact options supported by the installed version.

Important behavior:

- `list` shows valid Bundles, not every Docker image installed locally.
- `status` reports Bundle metadata and container/image state where Docker is available.
- `start`, `stop`, `restart` and `logs` operate on the Bundle's configured container.
- `remove` removes the application container; the CLI documentation states that persistent Docker volumes are kept.
- `--temp` requests an ephemeral container path and should not be used when persistent application state is required.
- `import --scan` discovers local images that do not yet have Bundles; use the confirmation option only after reviewing the proposed imports.

## 4. Image availability

The runtime can use image archives supplied with a Bundle and can resolve images from configured registries according to the current implementation. The exact order and fallback behavior are implemented in `app-runtime.sh`; do not treat old patch notes or examples in `README-PATCH.md` as the canonical contract.

For offline deployments, prepare an image archive on a machine with Docker and place it in the app's `image/` directory. The repository includes `scripts/make-image-tar.sh` and a PowerShell counterpart. Check their `--help`/usage before use and keep the archive name consistent with the Bundle runtime's discovery rules.

## 5. Adding an application Bundle

1. Create `artifacts/ravios-apps/<app-name>/`.
2. Add a valid `app.json` manifest.
3. Add any required image archive under `image/` or ensure the target can pull the image from its registry.
4. Add only the configuration, scripts and assets the application needs.
5. Validate the Bundle against `buildroot-external/rootfs-overlay/usr/libexec/ravios/bundle-validator.sh` and the current runtime expectations.
6. Build and package a new install payload so the Bundle is seeded onto the Docker Data filesystem.
7. On the target, run `ravi refresh`, then `ravi status <app>` before starting it.

Do not copy a historical manifest schema from `docs/archive/` without comparing it to the current parser and validator. The current manifest is interpreted by shell/AWK helpers, so unsupported JSON nesting or data types may not behave like a full JSON parser.

## 6. Persistence and security

- Put durable application state in named Docker volumes or explicitly declared persistent mounts.
- Keep temporary/cache data separate from irreplaceable user data.
- Do not expose the Docker socket or privileged management endpoints to an untrusted network.
- Treat Docker device access, GPU access, host networking, extra capabilities and privileged mode as security-sensitive exceptions; request only what the app needs.
- Review browser sandbox and user-namespace behavior separately. A generic application runtime does not prove that Chromium's sandbox is enabled.
- Removing an app container is not the same as deleting its persistent volumes or Bundle files.

## 7. Shipped Bundles in the reviewed source snapshot

The supplied source tree contains Bundles for Chromium and Ollama. Their presence in `artifacts/` proves that seed artifacts are tracked in the source snapshot; it does not prove that every image is current, loads successfully on the target, or has been tested with the installed GPU/CPU configuration.
