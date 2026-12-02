# RaviOS Application Manager

## Bundle Architecture, Single Source of Truth & Implementation Roadmap

**Document Type:** Technical Design and Implementation Plan  
**Project:** RaviOS  
**Component:** Application Manager  
**Status:** Proposed Architecture — Pending Implementation  
**Target Environment:** Buildroot Linux, BusyBox, Docker Engine  
**Primary Runtime:** POSIX Shell and BusyBox-compatible utilities

---

# 1. Executive Summary

The goal of this project is to evolve the RaviOS Application Manager into a fully manifest-driven, bundle-based application management system.

Every application must be self-contained within its own directory under:

```text
/var/lib/docker/ravios-apps/
```

This directory will become the **Single Source of Truth (SSOT)** for application definitions and application-provided resources.

An application Bundle will contain everything required to identify, configure, install, and run that application, including:

- Its `app.json` manifest.
- Its Docker image archive.
- Initial configuration files.
- Application-specific scripts.
- Supporting assets.
- References to persistent runtime-managed configurations.

The Application Manager must use the Bundle as the authoritative source when importing, loading, starting, stopping, updating, inspecting, and managing applications.

Docker will remain responsible for storing loaded images, containers, networks, and volumes. However, Docker itself must not become a second source of application definitions.

The architecture must eliminate the need for automatically generated temporary manifests during normal application execution.

The final system should support applications through a generic runtime rather than requiring individual application-specific shell launch scripts.

---

# 2. Main Architectural Goals

The implementation must satisfy the following goals.

## 2.1 Single Source of Truth

The application directory under `ravios-apps` is the authoritative location for all application metadata and bundled resources.

For example:

```text
/var/lib/docker/ravios-apps/chromium/app.json
```

must always be the manifest used to manage Chromium.

The Application Manager must not silently create alternative manifests in:

- `/tmp`
- `/etc`
- Other application directories
- Separate runtime metadata directories

Temporary files may be used for processing, validation, or atomic operations, but they must never become an independent application definition.

## 2.2 Self-Contained Application Bundles

Each application should be distributable as a complete Bundle.

A Bundle must contain its manifest, the corresponding Docker image archive, and all application-provided files required by its declared configuration.

A Bundle should be portable between compatible RaviOS installations.

## 2.3 Generic Application Runtime

The Application Manager must be generic.

It must not require a dedicated shell launch script for every application.

Application-specific behavior should be described through:

- `app.json`
- Bundled configuration files
- Explicitly referenced scripts
- Generic resource-management mechanisms

## 2.4 Persistent Application Data

Application data and managed configuration files must remain persistent on the Docker Data partition.

They must not depend on the RootFS being writable or on application image contents being modified.

## 2.5 Safe and Predictable Behavior

The system must distinguish between:

- A valid Docker image.
- A valid application manifest.
- A valid application Bundle.

A Docker image existing locally does not automatically make it an installed RaviOS application.

A normal application operation must require a valid Bundle.

## 2.6 Buildroot Compatibility

All runtime components must work in the target RaviOS environment:

- POSIX shell.
- BusyBox utilities.
- BusyBox `awk`.
- Available Docker CLI.
- No dependency on Python, Node.js, jq, or other unavailable runtime tools unless explicitly added to the operating system.

The implementation must remain compatible with the project's current Buildroot architecture.

---

# 3. Target Bundle Directory Structure

The intended application directory structure is:

```text
/var/lib/docker/ravios-apps/
│
├── chromium/
│   ├── app.json
│   │
│   ├── image/
│   │   └── ravios-chromium.tar
│   │
│   ├── config/
│   │   └── 90-ravios-downloads.json
│   │
│   ├── configs/
│   │   └── download-policy/
│   │       ├── config
│   │       ├── .version
│   │       └── backups/
│   │
│   ├── scripts/
│   │   └── ...
│   │
│   └── assets/
│       └── ...
│
├── ollama/
│   ├── app.json
│   ├── image/
│   ├── models/
│   ├── config/
│   ├── configs/
│   ├── scripts/
│   └── assets/
│
├── webui/
│   ├── app.json
│   ├── image/
│   ├── config/
│   ├── configs/
│   ├── scripts/
│   └── assets/
│
└── ...
```

The exact archive names and application-specific directory contents must be verified against the existing application artifacts before implementation.

## 3.1 `app.json`

The authoritative application manifest.

It defines:

- Application identity.
- Version.
- Docker image reference.
- Container name.
- Startup behavior.
- Dependencies.
- Runtime resources.
- Configuration file declarations.
- Environment variables.
- Commands.
- Other supported application metadata.

There must be only one authoritative `app.json` for each application.

## 3.2 `image/`

Contains the Docker image archive distributed with the application Bundle.

The archive must remain in the Bundle after being loaded into Docker.

Loading an image must never delete or move its original archive.

Docker maintains its own internal image storage. That storage is not a replacement for the Bundle archive.

## 3.3 `config/`

Contains pristine configuration files provided by the application Bundle.

These files represent the original application-provided configuration.

They must not be modified by the runtime configuration manager.

They are the source files used when creating managed configuration copies.

## 3.4 `configs/`

Contains persistent runtime-managed configuration data.

For example:

```text
configs/
└── download-policy/
    ├── config
    ├── .version
    └── backups/
        ├── 1/
        └── 2/
```

This directory is distinct from `config/`.

The two directories have different responsibilities:

| Directory | Responsibility |
| --- | --- |
| `config/` | Original configuration supplied by the Bundle |
| `configs/` | Persistent runtime-managed configuration |

Managed configuration must not be overwritten merely because an application image is loaded again or the Bundle is reseeded.

## 3.5 `scripts/`

Contains application-specific scripts that are explicitly declared or referenced by the application definition.

Scripts must not be executed merely because they exist in the directory.

Execution must follow an explicit, validated runtime contract.

## 3.6 `assets/`

Contains additional application resources such as:

- HTML files.
- Templates.
- Static resources.
- Supporting data.
- Other application-specific assets.

Only explicitly referenced assets should be required by the Validator.

---

# 4. Application Manifest Contract

The Validator must support the manifest structures already used by the five existing RaviOS application definitions:

1. Chromium
2. Ollama
3. Portainer
4. Arcane
5. Open WebUI

These manifests demonstrate that applications have different requirements and optional capabilities.

The Validator must therefore validate the generic manifest structure without imposing unnecessary application-specific restrictions.

## 4.1 Required Fields

The following top-level fields are required:

| Field | Expected Type | Description |
| --- | --- | --- |
| `name` | String | Application identifier |
| `cli_name` | String | CLI command name |
| `version` | String | Application version |
| `image` | String | Docker image reference |
| `container` | String | Docker container name |

All required strings must be non-empty.

## 4.2 Optional Fields

The following fields are optional but must have the expected types when present.

| Field | Expected Type |
| --- | --- |
| `autostart` | Boolean |
| `load_priority` | Integer |
| `restart` | String |
| `ports` | Array of strings |
| `command` | Array of strings |
| `environment` | Object with string values |
| `env_from_host` | Array of strings |
| `depends_on` | Array of strings |
| `security_opt` | Array of strings |
| `description` | String |
| `rm` | Boolean |
| `resources` | Object |
| `pre_start` | Object |
| `extra` | Object |

The Validator must allow empty arrays and empty objects where appropriate.

For example:

```json
{
  "environment": {},
  "extra": {}
}
```

is structurally valid.

## 4.3 Extensibility

The manifest format must remain extensible.

Unknown top-level fields should be allowed unless a future version of the manifest specification explicitly introduces a stricter policy.

The `extra` object must remain application-specific and extensible.

It may contain:

- Strings.
- Numbers.
- Booleans.
- Arrays.
- Nested objects.

The generic Validator must not impose a universal schema on `extra`.

Application-specific extensions should not require changes to the generic runtime unless they introduce new runtime behavior.

## 4.4 Resource Definitions

The `resources` object may contain:

```json
{
  "display": false,
  "gpu": false,
  "audio": false,
  "networks": [],
  "volumes": [],
  "config_files": []
}
```

### Display, GPU and Audio

These fields must be Boolean when present.

### Networks

Networks are defined as an array of objects.

Example:

```json
{
  "name": "ravios-net",
  "mode": "shared"
}
```

The Validator must check required fields and their types.

Supported network modes must be defined by the runtime contract rather than guessed by the Validator.

### Volumes

The existing manifests demonstrate two volume categories.

**Persistent Docker Volume:**

```json
{
  "name": "ravios-data-webui",
  "target": "/app/backend/data",
  "persistent": true
}
```

**Bind Mount:**

```json
{
  "name": "docker-socket",
  "source": "/var/run/docker.sock",
  "target": "/var/run/docker.sock",
  "readonly": false
}
```

These categories must have separate validation rules.

The Validator must not assume that all Bind Mounts are read-only.

### Configuration Files

The future generic configuration mechanism will use:

```json
{
  "resources": {
    "config_files": [
      {
        "name": "download-policy",
        "source": "config/90-ravios-downloads.json",
        "target": "/etc/chromium/policies/managed/90-ravios-downloads.json",
        "version": "1",
        "readonly": true
      }
    ]
  }
}
```

The `source` path is relative to the application Bundle.

The `target` is the destination inside the application container.

The runtime-managed copy is stored separately under `configs/`.

The current Chromium volume-based configuration declaration must be migrated to this generic configuration mechanism as part of the appropriate integration phase.

## 4.5 Dependency Definitions

Applications may define dependencies:

```json
{
  "depends_on": [
    "ollama"
  ]
}
```

The runtime must resolve dependencies against valid application Bundles.

Dependency handling must not rely solely on whether a Docker image happens to exist locally.

The implementation should prevent invalid dependency references and dependency cycles.

---

# 5. Bundle Validator

A new independent Validator must be implemented before changing normal runtime behavior.

It must be compatible with the RaviOS target environment.

## 5.1 Implementation Constraints

The Validator must:

- Use POSIX shell and BusyBox-compatible `awk`.
- Avoid Python.
- Avoid Node.js.
- Avoid jq.
- Avoid assumptions about GNU-specific utilities.
- Validate JSON structure and types.
- Handle nested objects and arrays.
- Detect malformed JSON.
- Avoid printing secret values in error messages.

The existing `json_get()` helper in `app-runtime.sh` must not be treated as a full JSON Validator.

It is a lightweight extraction helper and is not sufficient for validating arbitrary nested JSON structures.

The new Validator should be independent of `app-runtime.sh` initially.

## 5.2 Two Validation Levels

The Validator must provide two logically separate validation results.

### Level 1: Manifest Validation

A Manifest is valid when:

1. `app.json` exists.
2. The JSON syntax is valid.
3. Required fields exist.
4. Required fields are non-empty.
5. Known fields have the expected data types.
6. Nested resource definitions are structurally valid.
7. Referenced application identifiers follow the defined contract.

This level validates the manifest itself.

### Level 2: Bundle Validation

A Bundle is valid when:

1. Manifest validation succeeds.
2. The application directory has the expected structure.
3. The required image archive exists.
4. The image archive is non-empty.
5. Files referenced by the manifest exist inside the Bundle.
6. Relative paths do not escape the application directory.
7. Symlinks cannot be used to bypass Bundle path restrictions.
8. Required application resources are available.

A valid Manifest is not automatically a valid Bundle.

## 5.3 Path Security

All Bundle-relative file paths must be checked carefully.

The Validator must prevent:

- `../` path traversal.
- Absolute paths where relative paths are required.
- Symlink-based escapes.
- References to files outside the application directory.

The implementation must check the resolved path, not only the textual path.

## 5.4 Error Reporting

Validation errors should be useful and actionable.

Example:

```text
[ERROR] Invalid application manifest.
[ERROR] Required field is missing: image
[ERROR] Invalid type: resources.gpu (expected boolean)
[ERROR] Referenced configuration file does not exist.
[ERROR] Bundle image archive is missing.
```

Sensitive values must never be included in diagnostic messages.

The Validator should distinguish errors from non-fatal warnings.

---

# 6. Configuration File Management

The configuration manager is a generic application resource subsystem.

It must be reusable by every application.

It must not contain Chromium-specific logic.

## 6.1 First Installation

When an application is installed for the first time:

1. Read the `config_files` definitions from its Bundle manifest.
2. Verify each source file exists.
3. Create the corresponding managed configuration directory.
4. Copy the original source file into the managed configuration location.
5. Record the declared version.
6. Generate the required runtime volume mapping.

Example:

```text
Bundle:
chromium/config/90-ravios-downloads.json

Managed copy:
chromium/configs/download-policy/config
```

The managed copy must be persistent.

## 6.2 Subsequent Starts

On subsequent starts:

- Existing managed configuration must be preserved.
- The original Bundle source must remain unchanged.
- The source file must not overwrite an existing managed configuration merely because it has changed.
- A changed source without a version increment must not replace the managed configuration.

This prevents application updates from unexpectedly overwriting user modifications.

## 6.3 Version Updates

When the manifest version for a configuration changes:

1. Detect the version difference.
2. Back up the existing managed configuration.
3. Preserve the previous version metadata.
4. Copy the new source into the managed configuration.
5. Record the new version.

The backup operation must not destroy previous backups.

## 6.4 Read-Only Behavior

`readonly` should default to `true` when omitted, unless the manifest contract explicitly specifies otherwise.

The runtime must translate the setting into the correct Docker volume mount mode.

## 6.5 Application Removal

Removing an application must preserve managed configuration data by default.

Configuration deletion must require an explicit operation or an explicitly defined cleanup policy.

Application removal must not silently destroy user data.

## 6.6 Initial Scope

The first implementation should support regular files only.

The following features are outside the initial scope:

- Configuration directories.
- Dynamic templates.
- Runtime-generated configuration content.
- Variable substitution.
- Complex configuration merging.

These can be introduced later through a versioned extension to the configuration contract.

---

# 7. Runtime Architecture Changes

The existing runtime must eventually use valid application Bundles as its only application definitions.

The changes should be introduced only after the Validator and configuration subsystem have been independently tested.

## 7.1 Remove Virtual Application Fallback

The current runtime supports a virtual application mechanism.

If no manifest is found, it can:

1. Scan local Docker images.
2. Generate a temporary manifest from a system template.
3. Create a temporary virtual application directory.
4. Use that temporary manifest for normal application operations.

This behavior conflicts with the Single Source of Truth architecture.

It must be removed from normal runtime resolution.

Normal application commands must require a valid Bundle.

An image existing in Docker must not be sufficient to make it a managed RaviOS application.

## 7.2 Preserve Explicit Import Functionality

The current import mechanism can generate an application manifest from a template.

This concept may remain, but only as part of an explicit import or Bundle creation operation.

The template must not act as a live application definition.

An import operation should create a complete Bundle before the application becomes available for normal runtime management.

## 7.3 Application Resolution

The runtime must resolve applications using their Bundle directories.

The expected resolution flow is:

```text
User Command
     |
     v
Find Application Bundle
     |
     v
Validate Bundle
     |
     v
Read app.json
     |
     v
Resolve Dependencies
     |
     v
Resolve Configuration Files
     |
     v
Resolve Runtime Resources
     |
     v
Execute Docker Operation
```

If the Bundle is missing or invalid, the operation must fail with a useful error.

The runtime must not silently create a replacement manifest.

## 7.4 CLI Link Management

CLI aliases must be created only for valid application Bundles.

The runtime must stop creating CLI aliases merely because a Docker image exists locally.

The existing manifest-based CLI link mechanism should be updated to validate Bundles before creating links.

Existing system commands must not be overwritten by application aliases.

## 7.5 Refresh Behavior

The current refresh behavior scans Docker images and may generate manifests for images without application definitions.

This behavior must change.

The future refresh operation should:

- Discover existing application Bundles.
- Validate them.
- Refresh CLI links for valid Bundles.
- Report invalid Bundles.
- Preserve existing application data.
- Never generate application manifests automatically from raw Docker images.

An optional explicit image import workflow can be provided separately.

## 7.6 Existing Container Handling

The runtime must account for the difference between starting an existing container and creating a new one.

A normal `docker start` operation does not apply changed mount definitions or updated container configuration.

If resource resolution detects that a container must be recreated, the runtime must handle that explicitly.

The design must define safe behavior for:

- Existing containers.
- Changed configuration versions.
- Changed volume mappings.
- Changed ports.
- Changed environment variables.
- Changed security options.

The runtime must not claim that a changed manifest has been applied merely because an existing container started successfully.

Container recreation and data preservation rules must be defined before this integration is considered complete.

---

# 8. Import and Bundle Creation

The import workflow must produce a complete application Bundle.

## 8.1 Existing Import Behavior

The current import mechanism primarily creates an `app.json` from a template after ensuring the Docker image is available.

This is insufficient for the target architecture.

## 8.2 Future Import Workflow

The intended workflow is:

```text
Import Request
      |
      v
Resolve Docker Image
      |
      v
Ensure Image Is Available
      |
      v
Export Image Archive
      |
      v
Create Application Bundle
      |
      v
Create app.json
      |
      v
Include Required Configurations
      |
      v
Validate Bundle
      |
      v
Register CLI Alias
      |
      v
Application Available
```

The import implementation must define:

- Image archive naming.
- Image export format.
- Manifest generation.
- Initial configuration inclusion.
- Directory creation.
- Validation.
- Error recovery.
- Atomic registration.

The exact archive naming convention must be determined after inspecting the current five application Bundles.

## 8.3 Existing Bundles

Existing application Bundles must not be destructively rewritten during import or refresh.

If an application already exists:

- Detect the existing Bundle.
- Compare the requested image and application identity.
- Require explicit update behavior where appropriate.
- Preserve existing managed configurations.
- Preserve application-specific scripts and assets unless an explicit update policy replaces them.

## 8.4 Raw Docker Image Import

Importing a raw Docker image must be an explicit operation.

The system must not silently treat every local image as an application.

If a raw image is imported, the import workflow must materialize a complete Bundle.

The system must not create a parallel application definition outside that Bundle.

---

# 9. Update and Refresh Strategy

The architecture must distinguish between application image updates and application configuration updates.

An application update may involve:

- A new Docker image.
- A new manifest version.
- New initial configuration files.
- Updated scripts.
- Updated assets.
- Changed runtime resources.

The update process must preserve user-managed data.

A future update workflow should:

1. Validate the incoming Bundle.
2. Compare its application identity with the existing Bundle.
3. Check image compatibility.
4. Identify changed configuration versions.
5. Back up configurations that require replacement.
6. Preserve persistent application data.
7. Update the Bundle in a controlled manner.
8. Reconcile runtime resources.
9. Recreate containers only when required.
10. Verify the resulting application state.

A failed update must not leave the application with a partially replaced Bundle or corrupted managed configuration.

Atomic staging and rollback behavior should be designed before implementing this workflow.

---

# 10. Compatibility and Migration

The current RaviOS artifacts contain existing application manifests.

The new architecture must preserve compatibility with those definitions.

The five existing applications are:

| Application | Main Characteristics |
| --- | --- |
| Chromium | Display, GPU, Audio, command arguments, pre-start operations, Bind Mounts, security options |
| Ollama | Persistent model storage, ports, environment variables, application-specific metadata |
| Portainer | Localhost-bound ports, Docker Socket Bind Mount, command arguments |
| Arcane | Docker Socket Bind Mount, environment variables, application-specific metadata |
| WebUI | Ports, persistent storage, dependencies on Ollama, application-specific metadata |

The Validator must be tested against all five actual manifests.

The migration must not introduce unnecessary restrictions that invalidate existing applications.

## 10.1 Chromium Configuration Migration

Chromium currently demonstrates a file configuration mount represented through the existing `resources.volumes` structure.

The future implementation should migrate this functionality to the generic `resources.config_files` mechanism.

The migration must preserve:

- Existing policy content.
- Existing managed configuration.
- Persistent configuration state.
- Read-only mount behavior.
- Current browser behavior.

The RootFS copy of the Chromium policy must not be removed until the new Docker Data-based configuration mechanism is verified in the running OS.

---

# 11. Security Requirements

The Bundle architecture must be secure by default.

The initial implementation must include:

- Strict JSON syntax validation.
- Type validation.
- Bundle path validation.
- Symlink escape prevention.
- Safe handling of file paths.
- No automatic execution of untrusted scripts.
- No automatic registration of raw Docker images.
- No accidental disclosure of secrets in error messages.
- Preservation of existing managed data.
- Explicit update and removal operations.

The Validator should not attempt to implement a complete container security policy.

Docker runtime security settings remain the responsibility of the runtime and application definitions.

Existing security-related application settings must be preserved during the migration.

---

# 12. Testing Strategy

Implementation must be incremental.

No runtime integration should begin before the independent Validator and configuration subsystem have passed their standalone tests.

## 12.1 Validator Tests

Create test fixtures inside the development container.

Test at least the following cases.

### Valid Manifests

- Chromium manifest.
- Ollama manifest.
- Portainer manifest.
- Arcane manifest.
- WebUI manifest.

### Invalid JSON

- Empty file.
- Truncated JSON.
- Missing closing brace.
- Invalid string syntax.
- Invalid array syntax.
- Invalid nested object.

### Invalid Required Fields

- Missing `name`.
- Empty `name`.
- Missing `image`.
- Missing `container`.
- Missing `version`.

### Invalid Types

- String instead of Boolean.
- Object instead of Array.
- Array instead of Object.
- Invalid `environment` values.
- Invalid nested volume definitions.

### Bundle Failures

- Missing `app.json`.
- Missing image archive.
- Empty image archive.
- Missing configuration source.
- Missing referenced script.
- Path traversal.
- Symlink-based path escape.

### Extensibility

- Unknown top-level field.
- Additional nested `extra` fields.
- Empty `environment`.
- Empty `extra`.
- Optional fields omitted.

All five current application manifests must pass the appropriate validation level before runtime integration.

## 12.2 Configuration Manager Tests

Test:

1. First installation.
2. Subsequent start.
3. User-modified configuration.
4. Source file changed without version increment.
5. Version increment.
6. Backup creation.
7. Multiple successive version changes.
8. Read-only mount behavior.
9. Application removal.
10. Reinstallation.
11. Missing source file.
12. Interrupted copy operation.

The tests must verify that user-managed configuration is not unexpectedly overwritten.

## 12.3 Runtime Tests

After standalone components are stable, test:

- Application lookup.
- CLI link creation.
- CLI link refresh.
- Missing Bundle behavior.
- Invalid Bundle behavior.
- Dependency resolution.
- Image availability.
- Image loading.
- Application start.
- Application stop.
- Application status.
- Application logs.
- Application removal.
- Existing container behavior.
- Resource changes requiring recreation.

Testing must be performed without unintentionally modifying the current RaviOS OS image or destroying existing application data.

---

# 13. Implementation Phases

The project should be implemented in the following order.

## Phase 1 — Bundle Inspection and Contract Finalization

**Objective:** Establish the real Bundle structure before writing new code.

Tasks:

1. Inspect all five existing application directories.
2. Inspect image archive names and formats.
3. Inspect existing configuration files.
4. Inspect scripts and assets.
5. Identify all paths referenced by manifests.
6. Finalize the Bundle directory contract.
7. Finalize required and optional manifest fields.
8. Define the image archive naming convention.

**Expected Result:**

A documented and verified Bundle specification based on actual RaviOS artifacts.

No runtime changes.

## Phase 2 — Independent Bundle Validator

**Objective:** Build a standalone Validator.

Tasks:

1. Design the JSON parser.
2. Implement BusyBox-compatible parsing.
3. Implement Manifest validation.
4. Implement Bundle validation.
5. Implement path and symlink checks.
6. Implement safe error reporting.
7. Create standalone test fixtures.
8. Test all five existing manifests.

**Expected Result:**

A reusable Validator that can reliably determine whether an application manifest or Bundle is valid.

No changes to normal application execution.

## Phase 3 — Configuration File Manager

**Objective:** Implement generic persistent configuration handling.

Tasks:

1. Define the `resources.config_files` schema.
2. Implement first-install configuration creation.
3. Implement persistent managed configuration storage.
4. Implement version tracking.
5. Implement backup creation.
6. Implement read-only behavior.
7. Implement preservation on application removal.
8. Test all lifecycle cases.

**Expected Result:**

A generic configuration manager independent of Chromium.

No runtime integration until standalone tests pass.

## Phase 4 — Bundle-Only Application Resolution

**Objective:** Make valid Bundles the only normal source of application definitions.

Tasks:

1. Update `find_app_dir()`.
2. Introduce validated Bundle resolution.
3. Remove virtual application fallback from normal runtime.
4. Stop generating temporary manifests during normal execution.
5. Remove local-image-based CLI alias creation.
6. Preserve explicit template use for import operations.
7. Update CLI help and status reporting.

**Expected Result:**

Normal application commands operate only on valid application Bundles.

Raw Docker images are no longer automatically exposed as RaviOS applications.

## Phase 5 — Import and Refresh Redesign

**Objective:** Make import and refresh compatible with the Bundle architecture.

Tasks:

1. Redesign explicit image import.
2. Create complete Bundles.
3. Export and retain image archives.
4. Include application-provided configuration files.
5. Validate new Bundles before registration.
6. Redesign refresh behavior.
7. Remove automatic manifest generation from Docker image scans.
8. Preserve existing Bundles and managed configurations.

**Expected Result:**

Import creates complete, validated application Bundles.

Refresh validates and registers existing Bundles without synthesizing application definitions.

## Phase 6 — Runtime Integration

**Objective:** Connect the standalone subsystems to the real application runtime.

Tasks:

1. Integrate Bundle validation into application resolution.
2. Integrate configuration resolution.
3. Integrate generated Docker volume mappings.
4. Integrate dependency resolution.
5. Update application start operations.
6. Handle existing containers and configuration changes.
7. Implement controlled container recreation where required.
8. Preserve application data during recreation.
9. Update status and diagnostic output.

Potential integration points include:

- `/usr/bin/ravi`
- `/usr/libexec/ravios/app-runtime.sh`
- `/usr/libexec/ravios/app-runtime` related components, where applicable
- `S70ravios-apps`
- Existing application startup services

Every caller must be inspected before changing shared behavior.

**Expected Result:**

The actual RaviOS runtime uses the new Bundle and configuration architecture.

## Phase 7 — Existing Application Migration

**Objective:** Migrate current applications without breaking their behavior.

Tasks:

1. Verify Chromium Bundle.
2. Migrate Chromium configuration declarations.
3. Verify Ollama Bundle and model archive references.
4. Verify Portainer Bundle.
5. Verify Arcane Bundle.
6. Verify WebUI Bundle and Ollama dependency.
7. Validate all Bundles.
8. Test startup and shutdown.
9. Test persistent data.
10. Verify that existing Docker images and application data remain intact.

**Expected Result:**

All five existing applications work through the new generic architecture.

## Phase 8 — Final Integration and Documentation

**Objective:** Establish the architecture as a maintainable RaviOS subsystem.

Tasks:

1. Run regression tests.
2. Verify Buildroot compatibility.
3. Verify fresh installation behavior.
4. Verify upgrade behavior.
5. Verify application removal and reinstallation.
6. Document Bundle creation.
7. Document manifest fields.
8. Document configuration lifecycle.
9. Document import and refresh behavior.
10. Document error handling and recovery.

**Expected Result:**

A documented, tested, reusable Application Manager architecture.

---

# 14. Files and Components Potentially Affected

The following project components may require changes during implementation.

| Component | Planned Responsibility |
| --- | --- |
| `/usr/bin/ravi` | CLI commands, import, refresh, application operations |
| `/usr/libexec/ravios/app-runtime.sh` | Bundle lookup, runtime helpers, resource resolution |
| New Bundle Validator | Manifest and Bundle validation |
| New configuration manager | Persistent configuration lifecycle |
| `S70ravios-apps` | Startup integration |
| Application manifests | Migration to the finalized manifest contract |
| `artifacts/ravios-apps/*` | Application Bundle contents |
| `post-image.sh` | Bundle seeding into Docker Data |
| `/etc/ravios/app-template.json` | Explicit import/create template only, if retained |

This is a list of potential integration points, not authorization to modify all of them at once.

Each component must be inspected before implementation.

---

# 15. Non-Goals for the Initial Implementation

The first implementation should remain focused.

The following features are not required initially:

- A graphical application store.
- Automatic discovery and registration of every Docker image.
- A general-purpose package repository.
- Dynamic configuration templates.
- Configuration directory merging.
- Automatic script execution based on directory contents.
- A new application-specific shell launcher for every application.
- A new container security framework.
- A complete dependency package solver.
- A new Docker image storage mechanism.

These features can be considered separately after the core architecture is stable.

---

# 16. Expected Final Output

The final result should be a reliable, generic, Bundle-driven Application Manager integrated into RaviOS.

From the user's perspective, the expected behavior is:

## 16.1 Installing an Application

When an application Bundle is placed in:

```text
/var/lib/docker/ravios-apps/<application>/
```

the Application Manager can:

1. Discover the Bundle.
2. Validate its manifest.
3. Validate its required files.
4. Load its Docker image when needed.
5. Initialize its managed configuration files.
6. Resolve dependencies.
7. Register its CLI command.
8. Start the application according to its manifest and requested operation.

## 16.2 Running an Application

When a user runs:

```sh
chromium start
```

the runtime must:

1. Find Chromium's Bundle.
2. Validate the Bundle.
3. Read its `app.json`.
4. Resolve configuration files.
5. Resolve Docker resources.
6. Execute the correct Docker operation.

No temporary application manifest should be required.

No application-specific launch script should be necessary for ordinary applications.

## 16.3 Updating an Application

When a new Bundle version is installed:

- The new image can be loaded.
- The new manifest becomes authoritative after a successful update.
- Managed configuration is preserved unless its declared version changes.
- Changed configurations are backed up before replacement.
- Persistent application data remains intact.
- Containers are recreated only when required.

## 16.4 Removing an Application

When an application is removed:

- Its runtime container can be removed according to the requested operation.
- Its Docker image can be handled according to the removal policy.
- Its managed configuration remains preserved by default.
- Its Bundle definition is removed only through an explicit Bundle removal operation.
- Persistent user data is not silently destroyed.

## 16.5 Importing a Raw Docker Image

When a user explicitly imports a raw Docker image:

- The system creates a complete Bundle.
- It generates an appropriate manifest.
- It exports and retains the image archive.
- It validates the resulting Bundle.
- Only then does the application become available through the normal application runtime.

A raw Docker image alone is never treated as a complete RaviOS application.

---

# 17. Final Acceptance Criteria

The project is considered complete when all of the following conditions are satisfied.

### Architecture

- [ ] `ravios-apps` is the only authoritative application definition store.
- [ ] Every managed application has one authoritative `app.json`.
- [ ] Application Bundles contain their required resources.
- [ ] Docker image archives remain in their Bundles after loading.
- [ ] No virtual manifests are generated during normal runtime operations.
- [ ] Raw Docker images are not automatically registered as applications.

### Validator

- [ ] Manifest validation works independently.
- [ ] Bundle validation works independently.
- [ ] All five existing manifests pass validation.
- [ ] Invalid JSON is rejected.
- [ ] Invalid field types are rejected.
- [ ] Missing required files are detected.
- [ ] Path traversal is prevented.
- [ ] Symlink escapes are prevented.
- [ ] Secret values are not exposed in diagnostics.
- [ ] The implementation works with BusyBox.

### Configuration Manager

- [ ] First-install configuration creation works.
- [ ] Existing managed configuration is preserved.
- [ ] Source changes without version increments do not overwrite managed files.
- [ ] Version increments create backups and update managed configuration.
- [ ] Read-only mounts work correctly.
- [ ] Application removal preserves managed configurations by default.

### Runtime

- [ ] Applications are resolved only through valid Bundles.
- [ ] CLI links are created only for valid Bundles.
- [ ] Dependencies are resolved correctly.
- [ ] Import creates complete Bundles.
- [ ] Refresh does not generate manifests from raw images.
- [ ] Existing containers are handled correctly.
- [ ] Configuration changes are applied through a controlled lifecycle.
- [ ] Container recreation does not destroy persistent data.

### Existing Applications

- [ ] Chromium works.
- [ ] Ollama works.
- [ ] Portainer works.
- [ ] Arcane works.
- [ ] WebUI works.
- [ ] Chromium's managed policy configuration works.
- [ ] WebUI's Ollama dependency works.
- [ ] Existing persistent application data remains intact.

---

# 18. Development Rules

The implementation must follow these development rules throughout the project.

1. Work incrementally.
2. Inspect existing code before changing it.
3. Do not modify multiple unrelated components in one step.
4. Do not integrate untested code into the live runtime.
5. Test standalone components inside the development container.
6. Use BusyBox-compatible commands and syntax.
7. Preserve existing Buildroot Docker volumes and caches.
8. Do not rebuild or modify the current OS image unnecessarily.
9. Preserve existing Docker images, application data, and user configurations.
10. Use explicit migration and update operations.
11. Verify every change with actual command output.
12. Never report a test as successful before observing its result.

The development workflow should generally be:

```text
Inspect
  |
  v
Define Contract
  |
  v
Implement One Component
  |
  v
Test Independently
  |
  v
Review Results
  |
  v
Integrate
  |
  v
Run Regression Tests
```

---

# 19. Architectural Principle

The central principle of the RaviOS Application Manager is:

**An application is not merely a Docker image. It is a complete, validated, self-contained application Bundle.**

Docker provides the container execution and image storage infrastructure.

The Application Manager provides the application definition, configuration lifecycle, resource orchestration, dependency handling, and user-facing application management.

The Bundle directory is the authoritative source connecting these components.

This architecture should allow RaviOS to support new applications by adding complete Bundles rather than introducing new application-specific runtime code.

**The desired outcome is a predictable, extensible, maintainable, and generic application management system in which every application is defined and managed through its own Bundle.**
