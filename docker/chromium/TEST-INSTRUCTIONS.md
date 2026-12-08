# Chromium Bundle smoke test

These steps validate the current Bundle-based flow. They do not replace a security review or hardware-specific GPU testing.

## 1. Prepare the Bundle

On the build host, ensure `artifacts/ravios-apps/chromium/app.json` exists and prepare the optional offline image archive:

```powershell
.\docker\chromium\prepare-image.ps1
```

Or on Linux:

```sh
./docker/chromium/build.sh
```

Confirm the archive exists at `artifacts/ravios-apps/chromium/image/image.tar`.

## 2. Build and package

```bash
./build.sh
./scripts/package-install-payload.sh
./scripts/validate-install-payload.sh artifacts/install-payload-<timestamp>
```

Confirm the payload contains the Chromium Bundle under its Docker Data seed tree. The app image archive belongs to Docker Data, not the RootFS image.

## 3. On the installed RaviOS system

After boot, confirm Docker Data is mounted and Docker is available:

```bash
mount | grep ' /var/lib/docker '
docker info
ravi status chromium
```

Start Chromium:

```bash
chromium
```

or:

```bash
ravi start chromium
```

## 4. Verify expected behavior

- The `chromium` CLI resolves to the Chromium Bundle.
- The container starts without requiring the browser image to be stored in RootFS.
- The window appears in the active host Wayland/Niri session.
- Input, scrolling, audio and GPU acceleration are tested independently.
- Downloads are written to `/data/Downloads` inside the container and appear under `/Downloads` on the host.
- Profile and cache data persist across container restarts because they use `ravios-data-chromium`.
- `ravi logs chromium` provides container logs for diagnosis.

The current manifest has `autostart: false`; Chromium is not expected to launch automatically at login.
