# Chromium downloads on Docker Data (not RootFS)

## Problem

Chromium runs in a minimal container. Downloads must be usable on the host, but
**RootFS must not accumulate mutable user content**. RaviOS already isolates
Docker state on a dedicated **Docker Data** partition mounted at:

```text
/var/lib/docker
```

Putting real files at `/Downloads` on the root filesystem would violate that
model (same class of issue as letting Docker write into RootFS).

## Design

| Role | Location |
|------|----------|
| Real download storage | `/var/lib/docker/ravios-apps/chromium/downloads` (Docker Data partition) |
| Bind into container | → `/home/browser/Downloads` |
| Convenience path for users | `/Downloads` → **symlink** to the path above |
| Browser profile / cache | Docker volume `ravios-data-chromium` → `/data` (also under Docker Data via volume metadata) |

```text
RootFS                          Docker Data partition
──────                          ─────────────────────
/Downloads  ────────symlink──►  /var/lib/docker/ravios-apps/chromium/downloads
                                /var/lib/docker/volumes/...  (profile volume)
                                /var/lib/docker/...          (engine data)
```

Only the symlink lives on RootFS. All growing download bytes live on Docker Data.


## Why `/home/browser/Downloads` (not a path under `/data`)

The image sets `HOME=/home/browser`. Chromium defaults to `$HOME/Downloads` and
the download UI often keeps that path in profile preferences. Binding the path
Chromium actually writes to avoids downloads landing only inside the container
home while host `/Downloads` stays empty.

## Manifest

`artifacts/ravios-apps/chromium/app.json`:

```json
"volumes": [
  {
    "name": "ravios-data-chromium",
    "target": "/data",
    "persistent": true
  },
  {
    "name": "chromium-downloads",
    "source": "/var/lib/docker/ravios-apps/chromium/downloads",
    "target": "/home/browser/Downloads",
    "persistent": true
  }
]
```

Flags:

```text
--user-data-dir=/data
--disk-cache-dir=/data/cache
--download-default-directory=/home/browser/Downloads
```

## Boot integration

`etc/init.d/S51ravios-user-data` runs **after** `S50docker-data` (which mounts
`/var/lib/docker`) and:

1. Verifies `/var/lib/docker` is a mountpoint
2. Creates `.../ravios-apps/chromium/downloads`
3. Sets ownership to UID/GID **1000** (container user `browser`)
4. Ensures `/Downloads` is a symlink to that directory

## Permissions

Container Chromium runs as non-root UID 1000. On a live system:

```sh
# Usually done by S51; manual repair if needed:
mkdir -p /var/lib/docker/ravios-apps/chromium/downloads
chown -R 1000:1000 /var/lib/docker/ravios-apps/chromium/downloads
ln -sfn /var/lib/docker/ravios-apps/chromium/downloads /Downloads
```

## User workflow

1. `chromium` (or `ravi start chromium`)
2. Download a file in the browser
3. Open it from the host via `/Downloads/...` or the real path under
   `/var/lib/docker/ravios-apps/chromium/downloads/`
4. Use host applications to open/move files (no viewers inside the image)

## Why not only a Docker named volume?

Named volumes already live on Docker Data, but their host path is opaque
(`.../volumes/<name>/_data`). An explicit bind under `ravios-apps/` plus
`/Downloads` gives a stable, documented location for users and scripts.

## Security

- Bind is read-write for downloads only
- Do not bind sensitive host trees into the container
- Profile remains on the named volume, separate from the downloads tree

## Related

- Docker Data architecture: `docs/development/docker-data-storage.md`
- Application manifests: `docs/development/application-manifast.md`
- Chromium image: `docker/chromium/README.md`
