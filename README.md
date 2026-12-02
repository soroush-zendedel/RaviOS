# RaviOS patch: open_browser + image fallback (registry + Arvan mirror) + Portainer/Arcane

## Features

### 1. Automatic browser open
Apps with:
```json
"extra": {
  "open_browser": true,
  "url": "https://127.0.0.1:9443",
  "login_hint": "Default login → Username: admin | Password: admin"
}
```
will print the hint and open Chromium with that URL after a successful start.

Default browser is defined in `/etc/ravios/browser` (currently `chromium`).

### 2. Image resolution order (all apps with a manifest)
1. Already present in local Docker
2. Offline seed: `<app-dir>/image/*.tar` (legacy: `<app-dir>/image.tar`) → `docker load`
3. Primary registry → `docker pull <image>`
4. Registry mirror → `docker pull docker.arvancloud.ir/...` then retag

Mirror host is configured in `/etc/ravios/registry-mirror` (default: `docker.arvancloud.ir`).

### 3. Portainer CE + Arcane apps
- Portainer: `https://127.0.0.1:9443` — login `admin` / `admin`
- Arcane: `http://127.0.0.1:3552` — create admin on first visit

`image.tar` is **optional**. If missing, the runtime pulls from the registry
(or Arvan mirror on failure).

### 4. Optional offline seeds
On a networked host (Linux/macOS):
```sh
./scripts/make-image-tar.sh portainer/portainer-ce:lts   artifacts/ravios-apps/portainer
./scripts/make-image-tar.sh getarcaneapp/manager:latest artifacts/ravios-apps/arcane

# From Arvan Cloud mirror:
./scripts/make-image-tar.sh portainer/portainer-ce:lts artifacts/ravios-apps/portainer --mirror docker.arvancloud.ir
```

On Windows (PowerShell + Docker Desktop):
```powershell
.\scripts\make-image-tar.ps1 portainer/portainer-ce:lts   artifacts\ravios-apps\portainer
.\scripts\make-image-tar.ps1 getarcaneapp/manager:latest artifacts\ravios-apps\arcane

# From Arvan Cloud mirror:
.\scripts\make-image-tar.ps1 portainer/portainer-ce:lts artifacts\ravios-apps\portainer --mirror docker.arvancloud.ir
```

Then copy the resulting archive into `artifacts/ravios-apps/<app>/image/`.

## Files
```
buildroot-external/rootfs-overlay/usr/bin/ravi
buildroot-external/rootfs-overlay/usr/libexec/ravios/app-runtime.sh
buildroot-external/rootfs-overlay/etc/ravios/app-template.json
buildroot-external/rootfs-overlay/etc/ravios/browser
buildroot-external/rootfs-overlay/etc/ravios/registry-mirror
artifacts/ravios-apps/portainer/app.json
artifacts/ravios-apps/arcane/app.json
scripts/make-image-tar.sh
```
