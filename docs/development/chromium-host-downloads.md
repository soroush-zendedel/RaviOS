
# Chromium Downloads on Docker Data

## Storage Architecture

Chromium uses one persistent Docker named volume for its profile,
cache and downloads.

The volume is:

`ravios-data-chromium`

Container mount:

`/data`

Host volume path:

`/var/lib/docker/volumes/ravios-data-chromium/_data`

Downloads directory:

`/data/Downloads` inside the container.

Host downloads directory:

`/var/lib/docker/volumes/ravios-data-chromium/_data/Downloads`

Convenience path:

`/Downloads`

`/Downloads` is a symlink to the host volume Downloads directory.

## Storage Layout

```text
Chromium Container
└── /data
    ├── Default/
    ├── cache/
    └── Downloads/
             │
             ▼
Docker Data
└── /var/lib/docker/volumes/ravios-data-chromium/_data/
    ├── Default/
    ├── cache/
    └── Downloads/
             ▲
             │ symlink
RootFS       │
└── /Downloads
```

Only the symlink exists on RootFS. Downloaded files remain
on the Docker Data partition.

## Manifest

`artifacts/ravios-apps/chromium/app.json`

The only persistent volume required by Chromium is:

```json
"volumes": [
  {
    "name": "ravios-data-chromium",
    "target": "/data",
    "persistent": true
  }
]
```

Chromium flags:

```text
--user-data-dir=/data
--disk-cache-dir=/data/cache
--download-default-directory=/data/Downloads
```

No additional bind mount is required for downloads.

## Boot Integration

`etc/init.d/S51ravios-user-data` runs after Docker Data is mounted
and before Docker daemon startup.

It:

1. Verifies Docker Data is mounted.
2. Creates the named-volume data directory if necessary.
3. Creates the Downloads directory.
4. Sets ownership to UID/GID 1000.
5. Creates or updates `/Downloads` symlink.

Docker registers and uses the named volume later during application startup.

## Permissions

Chromium runs as non-root UID 1000.

Downloads directory ownership:

```text
1000:1000
```

Expected host path:

```text
/var/lib/docker/volumes/ravios-data-chromium/_data/Downloads
```

## User Workflow

1. Start Chromium.
2. Download files normally.
3. Access downloads through `/Downloads`.
4. Other host applications can access the same files.

## Design Principles

- Keep mutable user data off RootFS.
- Keep Chromium profile, cache and downloads in one persistent volume.
- Avoid redundant bind mounts.
- Expose user files through stable host-level symlinks.
- Preserve the volume across container recreation.
