# Docker development and image components

## Purpose

`docker/` contains Dockerfiles and helpers used to build RaviOS's development environment and selected application images. It is not the location of the target's Docker Engine service implementation; target runtime integration is maintained in `buildroot-external/`.

## Structure

| Path | Responsibility |
|---|---|
| `development/` | `ravios-dev` build container image and Buildroot initializer |
| `base/` | Shared image base assets, if referenced by a component |
| `chromium/` | Chromium image build context and image preparation helpers |
| `webui/` | Open WebUI image preparation helper |

## Development environment

The repository root `docker-compose.yml` and `build.sh` define the host-side build environment. Buildroot source, output, download cache and compiler cache are held in persistent named Docker volumes. Follow [Building RaviOS](../docs/getting-started/building.md) before changing the development image or Compose service.

## Application image helpers

An image helper does not automatically create a valid RaviOS application. A corresponding Bundle manifest and seed layout must exist under `artifacts/ravios-apps/`. See [Application management](../docs/operations/application-management.md) and the individual component README.

## Rules

- Keep development-container dependencies separate from target RootFS package selection.
- Do not assume Docker Desktop, WSL or a nested VM is part of the supported host build path.
- Record image base/tag, build context, output archive and reproducibility requirements.
- Do not commit generated image tarballs unless explicitly needed as an offline seed.
- Treat privileged mode, host devices, sockets and security options as explicit security decisions.

## Validation

Run shell syntax checks on helper scripts, build the affected image where Docker is available, inspect its resulting tag and archive, and validate the matching Bundle separately. State clearly when an image build was not run.
