# RaviOS Chromium Bundle

Chromium is packaged as a RaviOS application Bundle and runs in Docker. The Wayland compositor (Niri) remains a native host process; Chromium connects to the host graphical session through the runtime's display resources.

## Bundle files

The source Bundle is maintained at:

```text
artifacts/ravios-apps/chromium/
├── app.json
├── config/90-ravios-downloads.json
└── image/image.tar          # optional offline image archive
```

The manifest currently sets `autostart` to `false`. Start Chromium explicitly from the target with:

```bash
chromium
# or:
ravi start chromium
```

## Prepare the image archive

On a host with Docker, run the PowerShell preparation script:

```powershell
.\docker\chromium\prepare-image.ps1
# Force a rebuild and export:
.\docker\chromium\prepare-image.ps1 -Force
```

On Linux, the shell build helper is also available:

```sh
./docker/chromium/build.sh
```

Both paths save the image archive to `artifacts/ravios-apps/chromium/image/image.tar`.

After preparing the Bundle, build and package RaviOS:

```bash
./build.sh
./scripts/package-install-payload.sh
```

The payload packager copies the host-side Bundle into the Docker Data seed tree. It is not copied into the RootFS image. See [Application management](../../docs/operations/application-management.md) and [Building RaviOS](../../docs/getting-started/building.md).

## Runtime and persistence

- Container image: `ravios-chromium:latest`.
- CLI alias: `chromium`.
- Persistent Docker volume: `ravios-data-chromium`, mounted at `/data` in the container.
- Browser profile, cache and downloads are stored in that volume.
- The host exposes the volume's `Downloads` directory through `/Downloads` after Docker Data is mounted.
- The manifest requests display, GPU and audio resources; actual acceleration depends on the host GPU, drivers and container device access.
- The Bundle description specifies a non-root user and user-namespace sandbox; verify the effective sandbox and security options on the target rather than inferring them from the manifest alone.

The actual runtime contract is defined by `app.json`, `app-runtime.sh` and the Bundle validator.
