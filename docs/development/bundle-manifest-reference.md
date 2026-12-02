# Application Manifest Reference (`app.json`)

One authoritative `app.json` per Bundle. Unknown top-level fields are allowed
for extensibility. The `extra` object is free-form.

## Required fields

| Field | Type | Description |
|-------|------|-------------|
| `name` | string | Application identifier |
| `cli_name` | string | CLI command name (`/usr/bin/<cli_name>`) |
| `version` | string | Application / Bundle version |
| `image` | string | Docker image reference |
| `container` | string | Docker container name |

All required strings must be non-empty.

## Optional fields

| Field | Type | Notes |
|-------|------|--------|
| `autostart` | boolean | Startup service may honour this |
| `load_priority` | integer | Ordering hint |
| `restart` | string | Docker restart policy |
| `ports` | string[] | e.g. `"127.0.0.1:8080:8080"` |
| `command` | string[] | Container command args |
| `environment` | object | String values |
| `env_from_host` | string[] | Host env keys to forward |
| `depends_on` | string[] | Other app **names** (must be valid Bundles) |
| `security_opt` | string[] | Docker security options |
| `description` | string | Human-readable |
| `rm` | boolean | Prefer `--rm` |
| `resources` | object | See below |
| `pre_start` | object | e.g. `clear_locks` |
| `extra` | object | App-specific (models, open_browser, secrets, …) |

Empty objects/arrays are valid (e.g. `"environment": {}`).

## `resources`

```json
{
  "display": false,
  "gpu": false,
  "audio": false,
  "networks": [ { "name": "ravios-net", "mode": "shared" } ],
  "volumes": [ … ],
  "config_files": [ … ]
}
```

### Volumes

**Persistent named volume:**

```json
{ "name": "ravios-data-webui", "target": "/app/backend/data", "persistent": true }
```

**Bind mount:**

```json
{
  "name": "docker-socket",
  "source": "/var/run/docker.sock",
  "target": "/var/run/docker.sock",
  "readonly": false
}
```

### Configuration files

```json
{
  "name": "download-policy",
  "source": "config/90-ravios-downloads.json",
  "target": "/etc/chromium/policies/managed/90-ravios-downloads.json",
  "version": "1",
  "readonly": true
}
```

- `source` is relative to the Bundle root and must not escape it.
- Managed copy lives under `configs/<name>/` (not under `config/`).
- `readonly` defaults to true when omitted by the parser/runtime contract.

## Validation

```sh
bundle-validator.sh manifest /path/to/app.json
bundle-validator.sh bundle   /path/to/app-dir
bundle-validator.sh test     /var/lib/docker/ravios-apps
```
