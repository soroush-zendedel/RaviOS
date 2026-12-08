# RaviOS application Bundles

## Purpose

This directory contains source Bundles that are packaged into the install payload's Docker Data seed and managed on the target through the `ravi` CLI. A Bundle is more than a Docker image: it defines application identity and the runtime contract consumed by RaviOS's manifest validator and application runtime.

## Layout

```text
artifacts/ravios-apps/
├── <app>/
│   ├── app.json          # Bundle manifest
│   ├── README.md         # App-specific behavior and development notes
│   ├── image/            # Optional offline Docker image archive(s)
│   ├── config/            # Optional application config
│   ├── models/            # Optional model/data archives
│   ├── scripts/           # Optional helper scripts
│   └── assets/            # Optional app assets
```

Only directories/files actually used by a Bundle need to exist. Do not create empty placeholder directories without a purpose.

## Lifecycle

1. Maintain the source Bundle under this directory.
2. Keep `app.json` aligned with the current Bundle validator and runtime implementation.
3. Prepare an offline image archive when required by the deployment target.
4. Run the relevant Bundle validation.
5. Build RaviOS and package the install payload; the payload packager seeds Bundles into `docker-data-seed/ravios-apps/`.
6. On the target, refresh the application manager and inspect status before starting the app.

The source Bundle is not copied into the RootFS image. The Docker Data seed path is part of the install payload workflow.

## Contract and security

- The active validator and runtime scripts under `buildroot-external/rootfs-overlay/usr/libexec/ravios/` define supported manifest behavior.
- Do not assume arbitrary JSON types or nesting are supported; compare with the actual parser/validator.
- Persistent user data belongs in explicitly declared Docker volumes or mounts.
- Review devices, GPU, audio, network mode, capabilities, security options and privileged access as app-specific exceptions.
- A manifest declaration is not proof that the container starts or that the requested security property is effective.

## Adding or changing a Bundle

- Add or update the app's `README.md` using `docs/development/templates/module-readme.md` as a guide.
- Update `app.json` and app-local config/assets.
- Validate the manifest and image archive.
- Record build/runtime evidence and limitations.
- Update central application-management docs if the Bundle contract or user workflow changes.

See [Application management](../../docs/operations/application-management.md).
