# Application Manager – Acceptance Checklist

Mapped to Application-Manager-Config.md §17.  
Items marked **[code]** are enforced in the tree delivered through Phases 1–8.  
Items marked **[device]** need verification on a running RaviOS appliance.

## Architecture

- [x] **[code]** `ravios-apps` is the only authoritative application definition store for normal ops
- [x] **[code]** Every managed application has one authoritative `app.json`
- [x] **[code]** Bundle layout includes image/, config/, configs/, scripts/, assets/
- [x] **[code]** Docker image archives are retained after load (no `rm` on seed tar)
- [x] **[code]** No virtual manifests on the normal resolution path
- [x] **[code]** Raw Docker images are not automatically registered

## Validator

- [x] **[code]** Manifest validation independent of runtime
- [x] **[code]** Bundle validation independent of runtime
- [x] **[code]** All five existing manifests pass validation
- [x] **[code]** Empty / incomplete JSON rejected
- [x] **[code]** Missing required fields rejected
- [x] **[code]** Path traversal / unsafe config sources rejected
- [x] **[code]** BusyBox / POSIX only (no jq/Python/Node)
- [ ] **[device]** Symlink-escape cases on real filesystems

## Configuration manager

- [x] **[code]** First-install creates managed copy under Bundle `configs/`
- [x] **[code]** Same version preserves user-modified managed files
- [x] **[code]** Version bump creates backup and updates managed file
- [x] **[code]** Read-only mounts emitted as `:ro`
- [x] **[code]** Removal does not auto-delete managed configs
- [ ] **[device]** End-to-end Chromium policy mount on appliance

## Runtime

- [x] **[code]** Apps resolved only through valid Bundles
- [x] **[code]** CLI links only for valid Bundles
- [x] **[code]** `depends_on` requires a valid dependency Bundle
- [x] **[code]** Import creates complete Bundles (archive + validate + register)
- [x] **[code]** Refresh does not generate manifests from raw images
- [x] **[code]** CONFIG_CHANGED forces controlled container recreation
- [ ] **[device]** Existing container + data preservation under load
- [ ] **[device]** Port/env change recreation policy (only config version implemented)

## Existing applications

- [x] **[code]** Chromium manifest + config_files migration
- [x] **[code]** Ollama manifest + model_archive path documented
- [x] **[code]** Portainer / Arcane / WebUI manifests valid
- [x] **[code]** WebUI `depends_on: ollama`
- [ ] **[device]** Chromium / Ollama / Portainer / Arcane / WebUI start-stop
- [ ] **[device]** Persistent volumes intact after upgrade

## Buildroot / install

- [x] **[code]** Scripts are POSIX/BusyBox-compatible (`sh -n` clean)
- [ ] **[device]** Fresh image boot with S70ravios-apps
- [ ] **[device]** Upgrade path preserves Docker data partition and `configs/`
- [ ] **[device]** Application remove + reinstall without data loss

## Regression commands (development / appliance)

```sh
# Syntax
sh -n /usr/bin/ravi
sh -n /usr/libexec/ravios/app-runtime.sh
sh -n /usr/libexec/ravios/config-files.sh
sh -n /usr/libexec/ravios/bundle-validator.sh

# Bundles
bundle-validator.sh test /var/lib/docker/ravios-apps

# CLI surface
ravi list
ravi refresh
ravi status chromium
ravi import --scan
```
