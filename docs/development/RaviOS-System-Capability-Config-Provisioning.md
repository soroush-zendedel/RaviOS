# RaviOS System Capability Profile & Automatic Configuration Provisioning

## Design for Future Implementation

**Document Type:** Technical Design and Implementation Plan (Future Work)  
**Project:** RaviOS  
**Component:** Application Manager — Capability-Aware Configuration Provisioning  
**Status:** Proposed Future Architecture — Not Implemented  
**Depends On:** Bundle Architecture (Application-Manager-Config.md, Phases 1–8)  
**Target Environment:** Buildroot Linux, BusyBox, Docker Engine, POSIX shell  
**Related Optional Path:** Model Context Protocol (MCP) exposure of the same contracts  

---

# 1. Executive Summary

The current RaviOS Application Manager treats each application as a validated **Bundle** under `/var/lib/docker/ravios-apps/`. Configuration is already generic: manifests may declare `resources.config_files`, and the configuration manager maintains persistent managed copies under Bundle `configs/`.

Today, configuration sources are **shipped with the Bundle** (for example Chromium’s download policy under `config/`). That works for first-party applications. It does not cover the common case of:

- Importing a **raw** Docker image from the network (e.g. `python:alpine`, stock Chromium, Firefox),
- Where the image **does not** include RaviOS-specific configuration files,
- But the **host system** still has known capabilities and policies (display, GPU, download directory, network defaults, data paths).

This document defines a **future** subsystem that:

1. Describes the **system’s capabilities and policies** in a machine-readable profile.
2. Classifies applications into **application classes** (browser, language-runtime, admin-ui, model-server, generic).
3. **Provisions** initial configuration files and manifest declarations when a Bundle is created or updated.
4. Writes results **into the Bundle** so the existing `config_files` lifecycle remains the single runtime path.
5. Optionally exposes the same contracts through an **MCP server** for agent-assisted provisioning later.

**Architectural constraint:** Do not replace the Bundle SSOT. The provisioning layer only *produces* Bundle content. Normal start/stop/import resolution continues to use validated Bundles only.

---

# 2. Goals and Non-Goals

## 2.1 Goals

1. **Capability-aware defaults**  
   When an application is imported without RaviOS configuration, the system can still apply host-consistent defaults (e.g. browser download directory → `/data/Downloads`).

2. **Class-based templates**  
   Provisioning is driven by application *class*, not by hard-coded per-app shell scripts.

3. **Bundle SSOT preserved**  
   Generated files land under `config/` and are declared in `app.json` → `resources.config_files`. Runtime behavior stays identical to hand-authored Bundles.

4. **Explicit, reviewable generation**  
   Automatic provisioning runs only on explicit import/update paths (or an explicit `ravi provision` command), never as a silent side effect of `docker pull` or image presence.

5. **Safe defaults**  
   User-managed files under `configs/` are never overwritten solely because a new template exists. Version rules from the configuration manager still apply.

6. **Buildroot compatibility**  
   Core provisioning must work with POSIX shell and BusyBox. Optional MCP or richer classifiers may use additional components only if explicitly added to the OS image.

7. **MCP-ready contracts**  
   Profiles, classes, and provision actions should be expressible as structured data so an MCP server can later list capabilities, suggest classes, and trigger provision tools without redesigning the Bundle model.

## 2.2 Non-Goals (Initial Future Implementation)

- Automatic registration of every local Docker image as an application.
- Full OS-level package management or a graphical app store.
- Arbitrary dynamic templating languages (Jinja, etc.) in the first version.
- Guaranteed correct classification of every image on the internet.
- Replacing Docker security policy or implementing a new container security framework.
- Requiring MCP for the subsystem to function on-device.

---

# 3. Relationship to Existing Bundle Architecture

```text
                    ┌─────────────────────────────────────┐
                    │   System Capability Profile (host)  │
                    │   + Application Class Templates     │
                    └─────────────────┬───────────────────┘
                                      │ provision (explicit)
                                      ▼
┌─────────────────────────────────────────────────────────────────┐
│  Application Bundle  (/var/lib/docker/ravios-apps/<app>/)       │
│  ├── app.json          (+ generated config_files entries)       │
│  ├── config/           (generated pristine sources)             │
│  ├── configs/          (runtime-managed; existing manager)      │
│  ├── image/                                                     │
│  ├── scripts/                                                   │
│  └── assets/                                                    │
└─────────────────────────────────────────────────────────────────┘
                                      │
                                      ▼
                    Existing runtime: validate → resolve_config_files
                    → mount → start (unchanged contract)
```

| Layer | Responsibility |
| --- | --- |
| Capability profile | What the *host* offers and prefers |
| Class templates | What a *kind of app* typically needs |
| Provisioner | Merge profile + class + import metadata → files + manifest patches |
| Bundle + config manager | SSOT and lifecycle (already implemented) |
| Optional MCP server | Expose profile/classes/provision as tools for agents |

---

# 4. System Capability Profile

## 4.1 Purpose

A single host-level document describes facts and policies that application configuration should respect. It is **not** an application definition.

Suggested path:

```text
/etc/ravios/system-capabilities.json
```

Optional override for testing:

```text
RAVIOS_SYSTEM_CAPABILITIES=/path/to/profile.json
```

## 4.2 Schema (Initial)

```json
{
  "version": "1",
  "platform": {
    "id": "ravios",
    "display": true,
    "gpu": true,
    "audio": true,
    "wayland": true
  },
  "paths": {
    "app_data_root": "/var/lib/docker/volumes",
    "downloads": "/data/Downloads",
    "docker_socket": "/var/run/docker.sock"
  },
  "network": {
    "default_shared": "ravios-net",
    "prefer_localhost_ports": true
  },
  "policies": {
    "browser_download_directory": "/data/Downloads",
    "preserve_managed_configs_on_remove": true
  },
  "mcp": {
    "enabled": false,
    "server_id": "ravios-application-manager"
  }
}
```

### Field notes

| Field | Meaning |
| --- | --- |
| `platform.*` | Host feature flags used when filling resource defaults |
| `paths.*` | Canonical host paths for binds and documentation |
| `network.*` | Default network name and port-binding preferences |
| `policies.*` | Cross-app policy strings inserted into generated configs |
| `mcp.*` | Optional markers for future agent integration; unused by core provisioner if disabled |

Unknown fields must be ignored (forward compatible).

## 4.3 Who writes the profile?

- **Image build / post-image:** ship a default profile for the appliance.
- **First boot (optional later):** adjust paths if the data partition layout differs.
- **Operator:** may edit policies; provisioning reads the file, does not require a daemon.

The Application Manager must not invent a second SSOT for application identity here. This file only describes the *host*.

---

# 5. Application Classes

## 5.1 Purpose

An **application class** maps a *kind* of workload to:

- Default `resources` hints (display, gpu, audio, volumes),
- Configuration **artifacts** to generate (file content + `config_files` entries),
- Optional environment defaults,
- Documentation strings for operators and future MCP tools.

Classes live as data, not as per-app shell launchers.

Suggested directory:

```text
/etc/ravios/app-classes/
├── browser.json
├── language-runtime.json
├── admin-ui.json
├── model-server.json
└── generic.json
```

## 5.2 Class document schema

```json
{
  "class": "browser",
  "version": "1",
  "description": "Graphical web browser",
  "match": {
    "image_name_regex": "(chromium|chrome|firefox|brave)",
    "labels": ["ravios.class=browser"]
  },
  "resources_defaults": {
    "display": true,
    "gpu": true,
    "audio": true
  },
  "config_artifacts": [
    {
      "name": "download-policy",
      "relative_source": "config/90-ravios-downloads.json",
      "target": "/etc/chromium/policies/managed/90-ravios-downloads.json",
      "version": "1",
      "readonly": true,
      "template": "browser-download-policy",
      "applies_when": {
        "image_name_regex": "(chromium|chrome)"
      }
    }
  ],
  "environment_defaults": {},
  "notes": "Firefox may use a different policy path; see variant templates."
}
```

### Matching rules (initial, deterministic)

Classification order:

1. Explicit flag on import: `ravi import <image> --class browser`
2. Image OCI labels if present: `ravios.class=<class>`
3. Class `match.image_name_regex` against the image reference
4. Fallback: `generic`

No silent match should override an explicit `--class`. Ambiguous multi-match: prefer explicit class; otherwise highest-priority file order documented in `/etc/ravios/app-classes/README` (e.g. lexical with `generic` last).

## 5.3 Example classes

| Class | Typical images | Provisioning focus |
| --- | --- | --- |
| `browser` | chromium, firefox, chrome | Download policy, display/gpu/audio defaults |
| `language-runtime` | python, node, golang | Minimal; data volume optional |
| `admin-ui` | portainer, arcane-like | localhost ports, docker.sock caution |
| `model-server` | ollama-like | models volume path conventions |
| `generic` | anything else | Network default only; no invented config files |

---

# 6. Configuration Artifacts and Templates

## 6.1 Templates

Small static or lightly substituted files under:

```text
/etc/ravios/config-templates/
├── browser-download-policy.json
└── ...
```

**Initial substitution model (BusyBox-friendly):**

Only replace explicit placeholders:

```text
{{DOWNLOADS}}
{{DEFAULT_NETWORK}}
```

Values come from the system capability profile. No general-purpose expression language in v1.

Example template `browser-download-policy.json`:

```json
{
  "DownloadDirectory": "{{DOWNLOADS}}"
}
```

After substitution with `policies.browser_download_directory` or `paths.downloads`:

```json
{
  "DownloadDirectory": "/data/Downloads"
}
```

## 6.2 Multi-browser reality

Chromium-family managed policy paths differ from Firefox. The class file may list **multiple** `config_artifacts` with `applies_when` filters so Firefox does not receive a Chromium policy path.

If the correct target path for a browser is unknown, **do not invent a mount**. Prefer:

- Generating no config artifact, and
- Recording a warning in provision output,

rather than mounting a file into a path the application ignores or rejects.

## 6.3 Writing into the Bundle

On successful provision:

1. Write pristine file(s) under `<bundle>/config/...`
2. Patch or merge `app.json` `resources.config_files` entries for those artifacts
3. Do **not** write directly into `configs/` (managed area). First start of the existing configuration manager performs first-install copy.

This keeps “Bundle source” vs “managed copy” separation defined in Application-Manager-Config.md.

---

# 7. Provisioner Workflow

## 7.1 When it runs

| Trigger | Behaviour |
| --- | --- |
| `ravi import <image> ...` | Optional auto-provision after Bundle skeleton exists (`--provision` default true or false — product choice; recommend **default true for classed matches, false for generic**) |
| `ravi provision <app>` | Explicit re-run for an existing Bundle |
| `ravi import ... --no-provision` | Skip |
| `ravi refresh` | **Never** provisions; refresh only validates existing Bundles |

## 7.2 Algorithm

```text
Input: image ref, cli_name, bundle dir, optional --class

1. Load system-capabilities.json (fail soft with empty platform defaults if missing)
2. Resolve application class (explicit > label > regex > generic)
3. Load class document
4. For each config_artifact in class:
     a. Evaluate applies_when (if any)
     b. Render template with capability placeholders
     c. Write under bundle/config/ (relative_source)
     d. Record a config_files entry (name, source, target, version, readonly)
5. Merge resources_defaults into app.json only where fields are absent
   (do not clobber operator-edited manifest values on re-provision unless --force-resources)
6. Validate Bundle (existing bundle-validator)
7. Print summary: class, files written, warnings
```

## 7.3 Re-provision and user data

- Re-provision updates **pristine** `config/` sources and may bump declared `version` in `config_files` only according to template/class version policy.
- Existing **managed** files under `configs/` follow the current configuration manager rules:
  - Same version → preserve user edits
  - Higher version → backup + replace managed copy
- `--force` on provision must still not delete `configs/` backups.

## 7.4 Failure behaviour

- Template missing → error for that artifact; abort or skip per flag (`--strict` recommended default for explicit `ravi provision`).
- Validation failure after write → leave Bundle in staging if import was staged; do not register CLI until valid (consistent with Phase 5 import).
- Never delete the Docker image archive because provisioning failed.

---

# 8. Import Integration (Raw Image from Network)

Example:

```sh
ravi import firefox:latest --name firefox
```

Intended flow:

```text
Resolve/pull image
  → Stage Bundle + app.json template + image/*.tar
  → Classify (browser)
  → Provision download/policy artifacts appropriate to firefox if known
  → Validate
  → Register CLI (firefox)
  → User runs: firefox   or   ravi start firefox
```

If classification is `generic`:

- Bundle is still complete (image archive + app.json),
- No fabricated browser policy,
- Operator may later run `ravi provision firefox --class browser` once templates exist.

This satisfies the requirement that **empty internet images can become usable RaviOS applications** without shipping RaviOS files inside the upstream image, while remaining explicit and reversible.

---

# 9. Optional MCP Exposure (Later)

MCP is **not** required for on-device provisioning. It is an optional control plane for assistants.

## 9.1 Suggested tools

| Tool | Behaviour |
| --- | --- |
| `list_system_capabilities` | Return parsed system-capabilities.json |
| `list_app_classes` | List installed class documents |
| `classify_image` | Input image ref → suggested class + confidence notes |
| `provision_app` | Input app name / bundle path + optional class → run provisioner |
| `list_bundles` | Valid Bundles under ravios-apps |
| `start_app` / `stop_app` / `app_status` | Thin wrappers over existing `ravi` operations |

## 9.2 Principles

- MCP tools must call the **same** provisioner and `ravi` entry points; no parallel definition store.
- Tools must not expose secret values from manifests in error payloads.
- Enabling MCP should be a build or config option (`mcp.enabled`), default off on appliances that do not ship an MCP server.

---

# 10. Security Requirements

1. Provisioning only writes under the target Bundle directory (resolved path checks; no `..` escape).
2. Templates and class files come from system paths owned by root (`/etc/ravios/...`).
3. No automatic execution of scripts discovered under `scripts/` merely because provision ran.
4. Docker socket bind defaults for `admin-ui` class must remain **opt-in** in the class file, never implied for `generic` or `browser`.
5. Generated config must not embed registry credentials or pull tokens.
6. Classification must not grant extra host capabilities beyond what the class template declares and the operator accepts via import/provision.

---

# 11. Compatibility with Current Applications

| Application | Impact of this future design |
| --- | --- |
| Chromium (existing Bundle with config_files) | Unchanged if already declared; provisioner skips artifacts that already exist unless `--force` |
| Ollama / WebUI / Portainer / Arcane | Classified for future imports; existing manifests remain authoritative |
| New `ravi import python:alpine` | Class `language-runtime` or `generic`; typically no config files; still a valid Bundle + CLI |

Migration rule: **never** require re-import of the five first-party apps for this feature to be useful. Existing Bundles remain valid without a capability profile present (provisioner no-ops or warns).

---

# 12. Implementation Phases (Future)

## Phase A — Contracts only

1. Finalize `system-capabilities.json` schema.
2. Finalize app-class schema and ship `generic` + `browser` + `language-runtime`.
3. Document placeholders and template directory layout.
4. No runtime changes.

## Phase B — Provisioner CLI

1. Implement `ravi provision <app> [--class ...] [--strict]`.
2. Template substitution (placeholder-only).
3. Write `config/` + merge `config_files` into app.json.
4. Call existing Bundle validator.
5. Tests with fixtures (no network required).

## Phase C — Import integration

1. Optional provision step at end of `ravi import`.
2. Flags: `--class`, `--no-provision`, `--provision`.
3. Ensure staged import remains atomic with provision.

## Phase D — Host profile packaging

1. Ship default profile in rootfs-overlay.
2. Align `paths.downloads` with RaviOS data layout and Chromium policy expectations.
3. Upgrade notes: profile changes do not rewrite managed configs until class template versions bump.

## Phase E — MCP (optional)

1. Minimal MCP server packaging decision (language/runtime availability on RaviOS).
2. Tools listed in §9.
3. Feature flag; disabled by default.

---

# 13. Testing Strategy

## 13.1 Unit / fixture tests (development container)

- Profile missing → defaults / warnings.
- Placeholder substitution.
- Class match order (explicit, regex, generic).
- `applies_when` excludes wrong browser policy path.
- Provision does not write outside Bundle.
- Second provision without version bump does not force managed overwrite (validate via config manager behaviour on start).
- Validator still passes on five existing apps with provisioner idle.

## 13.2 Import scenarios

- `import python:alpine` → Bundle + CLI; no false browser config.
- `import` of a chromium-like name with browser class → policy file present under `config/` and declared in manifest.
- `--no-provision` → skeleton Bundle only.

## 13.3 Device tests

- Generated Chromium-class policy mounts and works on appliance.
- User edit under `configs/` survives re-provision at same version.
- Version bump in class artifact creates backup and updates managed file on next start.

---

# 14. Acceptance Criteria (Future Feature Complete)

### Profile and classes

- [ ] System capability profile is readable from a well-known path.
- [ ] At least `generic`, `browser`, and `language-runtime` classes exist as data files.
- [ ] Classification order is documented and tested.

### Provisioning

- [ ] Explicit `ravi provision` generates pristine config under the Bundle and declares `config_files`.
- [ ] Import can optionally run the same provisioner.
- [ ] Refresh never auto-provisions.
- [ ] Managed `configs/` lifecycle remains authoritative after first start.
- [ ] Path traversal and out-of-bundle writes are rejected.

### Compatibility

- [ ] Existing five application Bundles remain valid without changes.
- [ ] Raw image import still creates a complete Bundle even when class is `generic`.
- [ ] No requirement for MCP to provision on-device.

### Optional MCP

- [ ] If enabled, tools call the same provisioner and list the same profile/classes.
- [ ] If disabled, core Application Manager behaviour is unchanged.

---

# 15. Architectural Principle

**The host describes what it can offer. Application classes describe what a kind of app may need. The provisioner materializes that knowledge into the Bundle. The Bundle remains the only source of truth for runtime.**

Upstream images from the internet do not need to embed RaviOS policy files. RaviOS can add those files at import/provision time, then manage them through the existing configuration lifecycle.

MCP, if added later, is a **voice** for the same contracts—not a second application database.

---

# 16. References

- RaviOS Application Manager — Bundle Architecture, Single Source of Truth & Implementation Roadmap (`Application-Manager-Config.md`)
- Implemented baseline: Bundle validator, configuration manager under `configs/`, Bundle-only resolution, import with retained image archives, runtime config integration (Phases 1–8)
- Package: `RaviOS-Bundle-Manager-Complete.zip` (INSTALL.md, bundle-*.md documentation)

---

**End of document**
