# RaviOS Development Environment
## Repository Implementation Guide

**Document type:** Engineering implementation plan  
**Version:** 1.0  
**Companion architecture:** `RaviOS-Development-Environment-Architecture-and-Roadmap-v3.md`  
**Target repository snapshot:** `RaviOS-application-manager-config` (2026-12-02 snapshot supplied for planning)  
**Status:** Ordered implementation instructions; validate current repository state before applying changes

---

## 1. Purpose and governing rules

This document translates the approved architecture into a repository-level implementation sequence. It is deliberately procedural: each phase identifies the areas to inspect/change, the expected artifacts, tests, acceptance criteria, and commit boundary.

The architecture document is the source of truth for intended behavior. This guide is the source of truth for implementation order and engineering workflow. If an implementation detail in this guide conflicts with the architecture document, follow the architecture and update this guide.

### 1.1 Non-negotiable rules

1. Extend the existing Application Manager. Do not create a parallel Project Manager or a second Docker lifecycle implementation.
2. Preserve existing behavior of Ollama, Chromium, WebUI, imports, refreshes, resource providers, and Config Files Manager unless a specific regression-safe change is required.
3. Keep `ravi code` as the single entry point for opening/creating projects. Do not introduce a separate `ravi dev` command family.
4. Dispatch built-in commands explicitly before generic `cli_name` fallback.
5. Treat projects as registered Applications even before an image or container exists.
6. Keep project source files independent from project images and containers.
7. Reuse shared Runtime images; isolate project dependencies.
8. Discover services from service manifests, not a hardcoded list in project code.
9. Keep the VS Code Client in RootFS on the Host. Do not install a separate Client in each project container.
10. Keep each project's Remote Extension Host, remote extensions, and project development environment isolated.
11. Do not assume the Client's VS Code Server cache is available to Dev Containers. Prove the transfer/bootstrap path with networking disabled.
12. Never claim offline readiness until a clean network-disabled test passes.
13. Never write persistent Workspace or VS Code state to RootFS when Docker Data is missing.
14. Never delete resources whose ownership cannot be proven.
15. Do not overwrite user-owned project files or user-provided `.devcontainer/devcontainer.json`.

### 1.2 Baseline repository layout to verify

The supplied snapshot contains, among other items:

```text
buildroot-external/
artifacts/
  ravios-apps/
docs/
  architecture/
  development/
```

Existing documentation and code to inspect first:

- `docs/architecture/overview.md`
- `docs/development/APPLICATION-MANAGER-DEVELOPMENT.md`
- `docs/development/Application-Manager-Config.md`
- `docs/development/application-manager-implementation.md`
- `docs/development/application-manifast.md`
- `docs/development/docker-data-storage.md`
- `docs/development/bundle-import-refresh.md`
- `docs/development/bundle-config-lifecycle.md`
- `docs/development/build-environment.md`
- `docs/development/system-inventory.md`
- `artifacts/ravios-apps/*/app.json`
- Existing `/usr/bin/ravi` source in the Buildroot rootfs overlay
- Existing init scripts and resource providers

Paths above are a starting inventory, not a guarantee that every path remains unchanged in the current branch.

---

## 2. Phase 0 — Repository audit and compatibility baseline

**Goal:** Understand the exact current implementation and remove architectural uncertainty before changing code.

### 2.1 Create a clean baseline

1. Record the current branch, commit, dirty working-tree status, and submodule state.
2. Record Buildroot version and external-tree configuration.
3. Record Docker Engine version and Docker Data mount layout on the target.
4. Save the current `ravi` CLI and relevant runtime/provider scripts as test references.
5. Run the existing project test suite and a manual smoke test of every currently installed app.
6. Record image sizes, RootFS free space, Docker Data free space, and current boot behavior.

Suggested host-side commands (adapt paths and shell syntax to the active development host):

```sh
git status --short --branch
git rev-parse HEAD
git submodule status
```

Inside the development container, inspect the actual paths rather than assuming them:

```sh
find buildroot-external -maxdepth 4 -type f | sort
find artifacts/ravios-apps -maxdepth 3 -type f | sort
grep -R "SEED_ROOT\|/var/lib/docker/ravios-apps" -n buildroot-external
```

### 2.2 Map the current Application Manager

Document the current implementation of:

- CLI dispatch and generic app-name fallback.
- Manifest discovery and parsing.
- App state/status reporting.
- Container create/start/stop/restart/remove behavior.
- Image import/build handling.
- Resource provider protocol and provider resolution order.
- Volume/network ownership and reference tracking.
- Config Files Manager hooks.
- Import/refresh semantics.
- Boot-time seed/import behavior.

Do not rewrite code during this audit. Identify the smallest extension points that allow projects to participate in the existing model.

### 2.3 Verify VS Code Remote Development behavior experimentally

This is a blocking research task, not optional documentation work.

Create a disposable test container using the same Docker Engine and networking model as RaviOS. Determine:

1. Which Remote Development extension/workflow is supported by the selected official VS Code Client version.
2. How the VS Code Server build identifier is derived from the Client.
3. Where the Client downloads/caches server artifacts.
4. How Dev Containers transfers or installs the server into a container.
5. Whether the server can be staged in a local directory, archive, image layer, or supported cache path.
6. How remote extensions are installed and where they persist.
7. Which components are Client-side versus Remote-side.
8. Whether the workflow succeeds after all relevant network access is blocked.
9. Whether the server is re-downloaded after container recreation.
10. Whether multiple projects can keep independent server/extension state while sharing one Client.

Record exact Client version, commit/build ID, server artifact identifier, extension versions, container image, and all observed paths. Avoid relying on undocumented cache behavior without an automated regression test.

### 2.4 Verify native VS Code compatibility

Download/test the official Linux x64 archive in a disposable Buildroot image or compatible test environment. Inspect:

- ELF interpreter and GLIBC requirements.
- `GLIBCXX` symbol requirements.
- GTK3 and other GUI library dependencies.
- NSS/NSPR, libsecret, DBus, X11/XWayland, Wayland, Mesa/EGL.
- Font rendering and input method requirements.
- GPU acceleration and software-rendering fallback.
- Niri/Wayland launch behavior.
- Whether `--ozone-platform=wayland` works reliably or XWayland is required.
- Disk footprint after extraction.

Do not add speculative libraries to RootFS. Add only dependencies proven necessary by inspection and runtime testing.

### 2.5 Licensing and packaging checkpoint

For the current personal-use image, verify the terms applicable to the official Microsoft VS Code build and its redistribution. Document the result. If public image distribution is planned, stop and re-evaluate distribution, branding, and marketplace extension licensing before bundling.

### 2.6 Phase 0 deliverables

Create or update:

```text
docs/development/development-environment-baseline.md
docs/development/vscode-remote-offline-validation.md
```

The VS Code validation report must include a tested decision:

- **Supported:** exact server staging/transfer method and repeatable offline proof.
- **Supported with limitation:** documented constraints and workaround.
- **Not yet supported:** do not implement offline claims; keep the feature blocked.

### 2.7 Acceptance criteria

- [ ] Existing Application Manager behavior is documented.
- [ ] Baseline tests and smoke tests are recorded.
- [ ] Current manifest and provider extension points are understood.
- [ ] Native VS Code dependencies and actual footprint are measured.
- [ ] Remote Server installation/transfer mechanism is proven or explicitly marked blocked.
- [ ] No existing app behavior has changed.

**Commit boundary:** `docs(dev): record development environment baseline`

---

## 3. Phase 1 — Persistent Workspace and VS Code state storage

**Goal:** Establish durable storage before project or editor integration.

### 3.1 Define storage paths

Use Docker Data as the persistent backing store. The intended logical layout is:

```text
/var/lib/docker/
├── ravios-workspace/
│   ├── projects/
│   └── workspace-metadata/
└── ravios-vscode/
    ├── user-data/
    ├── client-extensions/
    ├── server-cache/
    └── vsix-cache/
```

`server-cache` and `vsix-cache` are staging/cache locations; their exact layout must follow the verified VS Code mechanism from Phase 0. Do not invent a VS Code internal directory structure and assume it is supported.

Expose `/workspace` as a stable symlink or mount to the persistent Workspace location, consistent with the existing Docker Data design.

### 3.2 Boot ordering and safety

1. Identify the existing Docker Data mount verification mechanism.
2. Add Workspace initialization after that readiness check.
3. Add VS Code state initialization after that readiness check.
4. Verify the backing mount, not merely the existence of `/var/lib/docker`.
5. If Docker Data is absent, fail safely and emit a clear diagnostic.
6. Do not create fallback persistent directories on RootFS.
7. Make initialization idempotent.
8. Preserve existing user data and permissions on repeated boots.

### 3.3 Ownership and permissions

Use a dedicated desktop user/group if one exists in the current OS. Do not hardcode numeric IDs in manifests. Ensure the host VS Code Client can read/write its user-data and extension directories and that project containers can access only the intended Workspace paths.

### 3.4 Tests

- Docker Data mounted: Workspace and VS Code state paths initialize.
- Docker Data absent: initialization fails safely; no RootFS fallback is created.
- Reboot: files remain.
- Repeated initialization: no data loss or permission drift.
- Existing Docker volumes and app data remain untouched.
- Workspace symlink resolves to the intended persistent target.

### 3.5 Acceptance criteria

- [ ] `/workspace` persists across reboot and OS rebuild.
- [ ] VS Code user data persists on Docker Data.
- [ ] Client-side extensions persist on Docker Data.
- [ ] Offline staging directories exist only after the mount is verified.
- [ ] Missing Docker Data never causes writes into RootFS.

**Commit boundary:** `feat(storage): add persistent development workspace and vscode state`

---

## 4. Phase 2 — Native VS Code Client package

**Goal:** Install one Host VS Code Client as a native desktop application.

### 4.1 Add a dedicated Buildroot external package

Proposed package:

```text
buildroot-external/package/ravios-vscode-client/
├── Config.in
├── ravios-vscode-client.mk
└── ravios-vscode-client.hash
```

Update the external package menu and RaviOS defconfig in the repository's established style.

### 4.2 Package requirements

- Pin an exact official VS Code version and archive checksum.
- Use deterministic source acquisition.
- Install to `/opt/ravios/vscode`.
- Provide `/usr/bin/code` wrapper.
- Provide `/usr/share/applications/ravios-vscode.desktop`.
- Provide an icon if licensing and packaging permit.
- Keep package installation separate from Docker app bundles.
- Avoid an automatic first-run Internet dependency.
- Use persistent `--user-data-dir` and `--extensions-dir` paths on Docker Data.
- Add a clear error if persistent storage is unavailable.

The wrapper should pass stable user-data and extension paths and support normal VS Code arguments. It must not silently switch to ephemeral RootFS directories.

### 4.3 First-run behavior

The first-run flow should:

1. Confirm persistent storage is ready.
2. Create user-data and Client extension directories if missing.
3. Launch the native Client in the current desktop session.
4. Preserve standard command-line arguments such as opening a folder or file.
5. Avoid automatically installing extensions or downloading components without an explicit preparation workflow.

### 4.4 Desktop integration tests

- Launch from Niri application launcher.
- Launch using `code`.
- Open a file and a folder.
- Reboot and confirm settings/extensions persist.
- Test Wayland and XWayland fallback.
- Test rendering, keyboard input, clipboard, file dialogs, and terminal.
- Test operation with networking disabled after initial installation.
- Confirm only one Host Client is needed for multiple project windows.

### 4.5 Acceptance criteria

- [ ] VS Code Client is installed in RootFS.
- [ ] It runs as a native Host application.
- [ ] It does not run inside a Docker container.
- [ ] `code` wrapper uses persistent Docker-Data-backed state.
- [ ] Desktop entry launches correctly.
- [ ] Existing desktop session and applications remain unaffected.

**Commit boundary:** `feat(desktop): add native vscode client`

---

## 5. Phase 3 — Project manifest model and first-class registration

**Goal:** Represent projects using the existing Application Manager discovery model.

### 5.1 Project directory

Use:

```text
/var/lib/docker/ravios-workspace/projects/<project-name>/
├── app.json
├── project.json
├── README.md
└── ...
```

The exact root can be adjusted to match the final Workspace layout, but the project source must remain under persistent Docker Data.

### 5.2 Manifest responsibilities

`app.json` remains the Application Manager identity/lifecycle manifest. `project.json` declares development-specific metadata such as:

- Schema version.
- Stable project ID.
- Display name.
- Runtime identifier (optional).
- Requested services (optional).
- Workspace mapping.
- Build configuration references.
- Offline preparation metadata/status (derived or recorded; never trust stale readiness blindly).

`runtime.json` describes a reusable Runtime provider. `service.json` describes a service provider's endpoints, environment-variable mappings, health/readiness checks, and optional credential references.

Do not duplicate all fields across manifests. Keep `app.json` compatible with the existing Application Manager parser.

### 5.3 Initial project schema

Use a minimal versioned schema. Example only; validate names and exact fields against the existing parser conventions:

```json
{
  "schema_version": 1,
  "id": "stable-generated-id",
  "name": "sample-project",
  "runtime": null,
  "services": {},
  "workspace": {
    "path": ".",
    "container_path": "/workspace"
  }
}
```

The initial `services` representation may be a boolean map:

```json
"services": {
  "ollama": true
}
```

Do not encode secrets or secret values in either project or service manifests.

### 5.4 Registration/discovery changes

Extend existing app discovery so project entries can be listed before image/container creation. Distinguish:

- Registered
- Prepared
- Built
- Running
- Stopped
- Error

Do not make `docker image inspect` a prerequisite for project existence. Keep ordinary app state behavior unchanged.

### 5.5 Validation

- Reject invalid JSON and unsupported schema versions with actionable errors.
- Validate project identifiers and path traversal.
- Validate references to Runtime/service identifiers syntactically.
- Permit `runtime: null`.
- Do not require requested services to exist at registration time unless the existing product behavior explicitly requires eager validation; resolve them at preparation/start.
- Do not silently rewrite user manifests.

### 5.6 Tests

- Project appears in `ravi list` before image exists.
- Invalid manifest is reported without crashing app listing.
- Ordinary apps still list and start.
- Projects with no Runtime are valid.
- Duplicate project IDs/names are rejected safely.
- Symlink/path traversal cannot escape the Workspace root.

### 5.7 Acceptance criteria

- [ ] Projects are first-class Application Manager entries.
- [ ] Project registration requires no image/container.
- [ ] `app.json` remains the lifecycle identity.
- [ ] `project.json` remains the development specification.
- [ ] Existing application discovery is regression-safe.

**Commit boundary:** `feat(app-manager): register projects as first-class applications`

---

## 6. Phase 4 — Unified `ravi code` and project creation

**Goal:** Make project creation/opening simple without starting Runtime work prematurely.

### 6.1 Command dispatch

Add `code` as an explicit built-in in `/usr/bin/ravi` before generic app CLI-name or application-start fallback.

Expected behavior:

```sh
ravi code
ravi code <project-name>
```

- `ravi code`: open `/workspace`.
- `ravi code <existing-project>`: open that project.
- `ravi code <new-project>`: create, register, and open it.
- A project with a declared Runtime can be prepared/attached according to the final workflow.
- A project without Runtime opens in the general Workspace environment; do not infer Python/Node/etc.

Do not introduce `ravi dev`.

### 6.2 Safe project creation

1. Validate the project name.
2. Resolve the persistent Workspace.
3. Refuse to overwrite an existing non-project directory.
4. Create the directory atomically where practical.
5. Generate `app.json`, `project.json`, and starter README.
6. Mark generated files only if a future generator needs to update them.
7. Register through the existing Application Manager discovery path.
8. Launch `/usr/bin/code` with the project path.
9. If VS Code is unavailable or Docker Data is not mounted, return a clear error without losing project data.

Never overwrite user-authored files on repeated `ravi code <name>`.

### 6.3 CLI output

Use concise status output, for example:

```text
Project: sample-project
Status: Registered
Runtime: Not selected
Workspace: /workspace/projects/sample-project
Opening VS Code...
```

Use the existing CLI color/formatting conventions.

### 6.4 Acceptance criteria

- [ ] `ravi code` opens the complete Workspace.
- [ ] `ravi code <name>` creates or opens the project.
- [ ] Repeating the command never overwrites user data.
- [ ] Built-in dispatch wins over generic app fallback.
- [ ] Runtime is not silently selected.
- [ ] Native Client is invoked with the correct path.

**Commit boundary:** `feat(cli): add ravi code project workflow`

---

## 7. Phase 5 — Runtime definitions and general Workspace environment

**Goal:** Introduce reusable language environments without coupling projects to one giant image.

### 7.1 Runtime bundle layout

Example:

```text
artifacts/ravios-apps/python/
├── app.json
├── runtime.json
└── image/
    └── README.md
```

Runtime providers are managed/registered through the existing Application Manager model. A Runtime is a reusable base, not a project-specific mutable container.

### 7.2 Runtime manifest

Define a versioned schema containing:

- Runtime ID and version.
- Base image reference.
- Supported architecture.
- Toolchain and package-manager versions.
- Build defaults.
- Environment defaults.
- Offline artifact requirements.
- Optional debugger/tooling metadata.

Pin exact tags/digests in released bundles. Avoid floating `latest` in reproducible builds.

### 7.3 First Runtime: Python

Select the Python version only after checking Buildroot/RaviOS compatibility and upstream image availability. Python 3.13 is a candidate, not an unconditional requirement.

Build a small reproducible base image. Include only baseline tools needed by the supported workflow. Keep project package dependencies out of the shared base.

### 7.4 General Workspace environment

Provide a general-purpose environment for `ravi code` with no Runtime selected. It should support basic shell/Git/editor workflows and must not pretend to be a language-specific Runtime.

### 7.5 Second Runtime: Node.js

Add Node.js 22 only after Python's build, start, attach, persistence, and offline behavior are stable.

### 7.6 Tests

- Two Python projects share the same immutable Runtime base.
- Installing dependencies in one project does not modify another.
- A project with no Runtime remains openable.
- Runtime upgrades do not silently mutate existing project environments.
- Runtime images can be rebuilt without affecting source files.

### 7.7 Acceptance criteria

- [ ] Runtime definitions are versioned and validated.
- [ ] Base images are reusable and immutable by convention.
- [ ] Project-specific dependencies are isolated.
- [ ] General Workspace mode works without a selected Runtime.
- [ ] Python is stable before Node.js is introduced.

**Commit boundary:** `feat(runtime): add reusable python runtime foundation`

---

## 8. Phase 6 — Project image and container lifecycle

**Goal:** Build and run project environments using existing Application Manager lifecycle code.

### 8.1 Build strategy

- If the project root contains a user-authored `Dockerfile`, use it.
- Otherwise generate a Dockerfile from Runtime metadata and recognized dependency files.
- Never overwrite a user-authored Dockerfile.
- Mark generated files and only regenerate files still owned by RaviOS.
- Default build context is the project root.
- Build errors must preserve Workspace data.

### 8.2 Resource ownership

Label project-owned resources consistently:

```text
ravios.managed=true
ravios.resource_type=project
ravios.project_id=<stable-project-id>
ravios.project_name=<project-name>
```

Use Docker labels plus a RaviOS resource record. Labels alone are not sufficient if identity is ambiguous or inconsistent.

### 8.3 Container configuration

The project container should receive:

- The project Workspace at the documented container path.
- Its selected Runtime and project dependencies.
- Resolved service environment variables.
- Project-specific persistent data volumes where declared.
- Required generic resources through existing providers.

Avoid embedding host-specific paths, numeric GIDs, or implementation flags into project manifests.

### 8.4 Lifecycle integration

Implement project-aware hooks inside the existing `ravi start/stop/restart/status/logs` path. Do not create parallel `project-start.sh` or a second Docker command framework.

`ravi start <project>` should:
1. Validate manifests.
2. Resolve Runtime.
3. Resolve requested services.
4. Verify offline readiness when offline mode is requested or required.
5. Build image if needed.
6. Create/start container.
7. Report status and endpoint information.

The exact automatic build policy must be consistent and documented. A failed preparation must not delete project source.

### 8.5 Tests

- Start a project with an existing Dockerfile.
- Start a project with generated Dockerfile.
- Rebuild project image and verify Workspace remains.
- Start two projects with isolated dependencies.
- Stop/restart and verify expected persistence.
- Confirm existing application lifecycle tests pass.

### 8.6 Acceptance criteria

- [ ] Project lifecycle runs through Application Manager.
- [ ] Dockerfile ownership is respected.
- [ ] Project image/container ownership is recorded.
- [ ] Workspace survives build/start/stop/restart failures.
- [ ] Runtime base images remain shared.

**Commit boundary:** `feat(projects): add application-managed project runtime lifecycle`

---

## 9. Phase 7 — Generic Integration Layer and service manifests

**Goal:** Resolve service endpoints and configuration generically.

### 9.1 Service definition

Add `service.json` alongside a provider application's `app.json`. It should declare:

- Schema version and stable service ID.
- One or more endpoints (DNS name, port, protocol, optional path).
- Environment variable names to expose to consumers.
- Readiness/health check strategy.
- Optional credential references (never secret values).
- Whether the service is local/shared and how consumers resolve it.

Do not assume every service is HTTP. Support TCP, HTTP(S), Unix socket, and other explicitly modeled endpoint types as needed.

### 9.2 Discovery and resolution

1. Discover providers from registered application/service manifests.
2. Resolve requested service identifiers.
3. Confirm provider is registered.
4. Confirm required endpoint metadata exists.
5. Check readiness/health when the provider exposes a check.
6. Produce environment/configuration for the project.
7. Fail with a precise diagnostic if a required service is missing, stopped, unhealthy, or unresolved.

Version 1 does not automatically start providers. The user starts the provider through the Application Manager. Do not create duplicate stateful service instances.

### 9.3 Secrets

Use existing Config Files Manager or a dedicated host-side secret/config source. `project.json` and `service.json` may name a credential reference or environment variable, but never contain the credential value. Redact secrets from logs and status output.

### 9.4 Initial provider coverage

Implement and test a small set first:

1. Ollama.
2. A simple TCP/HTTP test service.
3. PostgreSQL or Redis after the abstraction is proven.
4. Chromium automation only if a real, tested automation endpoint exists. Do not advertise desktop Chromium as a Playwright endpoint by assumption.

### 9.5 Tests

- Valid running service resolves.
- Missing service fails with an actionable message.
- Stopped/unhealthy service fails predictably.
- Optional service can be absent if schema semantics permit.
- Secret values are injected but never printed.
- Adding a new provider requires no hardcoded project schema change.

### 9.6 Acceptance criteria

- [ ] Service discovery is manifest-driven.
- [ ] Service identifiers are not hardcoded into project schema.
- [ ] Endpoint resolution is deterministic.
- [ ] Missing required services produce clear errors.
- [ ] No automatic duplicate service containers are created.

**Commit boundary:** `feat(integration): add manifest-driven service discovery`

---

## 10. Phase 8 — VS Code Remote Development and offline preparation

**Goal:** Attach the Host Client to the correct isolated project environment and prove offline operation.

### 10.1 Client/server separation

- Keep one native VS Code Client in RootFS.
- Each project gets its own remote environment and Remote Extension Host.
- Do not bake a manually guessed VS Code Server into Runtime images.
- Use the exact mechanism proven in Phase 0 to stage or transfer the matching server.
- Keep remote extension state project-specific.
- Keep Client-side extensions in the Host Client extension directory.

### 10.2 Dev Container configuration

Generate `.devcontainer/devcontainer.json` only if no user-owned configuration exists. Mark generated configuration. Never replace user-owned settings.

`project.json` remains authoritative for Runtime, services, and Workspace mapping. Dev Container customizations may adjust editor behavior, but incompatible Runtime/mount/service configuration must be detected and reported.

### 10.3 Remote extensions

Maintain an explicit extension inventory per project. Acquire VSIX artifacts while online, record extension IDs and versions, and install them into the Remote Extension Host using a tested offline installation path.

Do not assume installing an extension locally on the Client installs it remotely. Verify extension location and activation in the remote environment.

### 10.4 Offline preparation workflow

The candidate command is:

```sh
ravi prepare <project>
```

Do not finalize the CLI command until Phase 0 confirms the necessary operations and the command can be implemented without duplicating Application Manager lifecycle code.

Preparation should, as applicable:

1. Validate project and Runtime manifests.
2. Resolve requested services.
3. Acquire/pin Runtime base images.
4. Build/pull the project execution image.
5. Acquire the exact matching VS Code Server artifact.
6. Stage the server using the verified remote bootstrap mechanism.
7. Acquire VSIX packages and install required Remote extensions.
8. Acquire language packages and native build dependencies.
9. Acquire debugger adapters, language servers, and project tooling.
10. Record exact versions/checksums and offline readiness.
11. Run a network-disabled verification test.

The preparation operation must be idempotent. It must not erase a user's extension state or source files.

### 10.5 Offline readiness record

Record readiness in a machine-readable project-local or system-managed metadata file. Separate user-authored configuration from generated state. Record:

- VS Code Client version/commit.
- Matching Server version/commit and artifact checksum.
- Runtime image digest.
- Project image digest.
- Remote extension IDs/versions/checksums.
- Package lockfile/dependency state.
- Service image versions and availability assumptions.
- Timestamp and test result of offline validation.

Readiness is invalidated when any relevant version, manifest, lockfile, or image changes.

### 10.6 Required offline acceptance test

Use a clean project/container state and disable network access. Verify:

1. Host VS Code Client launches.
2. Client attaches to the project remote environment.
3. Matching VS Code Server is available without Internet.
4. Remote extensions activate.
5. Integrated terminal works.
6. Language server and debugger work.
7. Project dependencies are available.
8. Project builds/tests/runs.
9. Restart/recreate behavior follows the documented persistence policy.
10. No hidden network request is required for the tested workflow.

If any mandatory step fails, the project is not offline-ready. Report the exact missing artifact and keep Workspace intact.

### 10.7 Acceptance criteria

- [ ] Host Client connects to project-specific remote environment.
- [ ] Each project has independent Remote Extension Host state.
- [ ] Client and Remote extension inventories are distinct.
- [ ] Matching Server is provisioned by a proven method.
- [ ] Project can edit, debug, build, and run offline after preparation.
- [ ] Missing artifacts are diagnosed instead of silently downloaded.
- [ ] User-owned Dev Container config is preserved.

**Commit boundary:** `feat(vscode): add project remote development and offline preparation`

---

## 11. Phase 9 — Ownership-aware remove semantics

**Goal:** Make removal predictable and safe.

### 11.1 Required semantics

```sh
ravi remove <project>
ravi remove <project> --force
ravi remove <project> --clean
ravi remove <project> --clean --force
```

| Command | Behavior |
|---|---|
| `remove <project>` | Stop/remove execution container; preserve Workspace, project image, project volumes, shared Runtime and services. |
| `remove <project> --force` | Force-stop/remove execution container if needed; preserve Workspace and project resources. |
| `remove <project> --clean` | Interactive confirmation, then remove project-owned container/image/volumes/Workspace/manifests. |
| `remove <project> --clean --force` | Explicit non-interactive complete deletion. |

`--force` changes force/confirmation behavior only. It must not widen deletion scope. `--clean` widens deletion scope. Non-interactive `--clean` without `--force` must fail safely.

### 11.2 Deletion algorithm

1. Resolve the project and stable project ID.
2. Load the project resource record.
3. Enumerate candidate resources by project ID labels.
4. Cross-check labels against the resource record.
5. Exclude shared Runtime images, shared service containers, and shared volumes.
6. Refuse to delete resources with uncertain ownership.
7. Stop/remove the project container.
8. If clean mode, remove project-owned image and named volumes.
9. Remove project Workspace/manifests only after all resource checks succeed or after a clearly reported partial-cleanup policy.
10. Report preserved and deleted resources.

Make cleanup idempotent. A repeated cleanup should not delete unrelated resources.

### 11.3 Tests

- Default remove preserves Workspace and project image.
- `--force` preserves Workspace and project image.
- `--clean` prompts on TTY.
- Noninteractive `--clean` without force fails.
- `--clean --force` deletes only selected project resources.
- Shared Runtime and service data survive.
- Uncertain labels/records cause refusal.
- Partial failure is reported accurately and retry is safe.

### 11.4 Acceptance criteria

- [ ] Default remove preserves source and project-owned durable resources.
- [ ] Force alone never means clean.
- [ ] Clean requires confirmation or explicit force.
- [ ] Ownership is verified before destructive operations.
- [ ] Shared resources are never deleted as project resources.

**Commit boundary:** `feat(cli): add ownership-aware project remove semantics`

---

## 12. Phase 10 — AI tooling and additional integrations

**Goal:** Add optional developer workflows after the foundation is stable.

### 12.1 Local AI extensions

Document and test Continue, Cline, and Roo Code with local Ollama. Keep the local model endpoint discoverable through the Integration Layer rather than hardcoding one address in every project.

### 12.2 MCP and Playwright

- Define a Playwright-compatible browser automation provider only when an actual endpoint/service is available.
- Test browser control from a project Runtime.
- Do not impose an arbitrary model-visible MCP tool-count limit.
- Distinguish desktop Chromium from automation browser services.
- Keep automation service lifecycle under Application Manager.

### 12.3 Additional Runtimes/services

After Python and the first service providers are stable, consider Node.js, PostgreSQL, Redis, MQTT, RabbitMQ, MinIO, Prometheus/Grafana, and other integrations. Each addition must be manifest-driven and independently testable.

**Commit boundary:** one focused commit per Runtime/service integration.

---

## 13. Phase 11 — Regression, documentation, and release

### 13.1 Regression matrix

Run the following before release:

| Area | Required regression |
|---|---|
| Application Manager | list/status/start/stop/restart/logs/remove |
| Bundle lifecycle | import/refresh and config file lifecycle |
| Existing apps | Ollama, Chromium, WebUI, and all shipped apps |
| Docker Data | mount readiness, persistence, missing mount, upgrade |
| Workspace | create/open/reboot/rebuild persistence |
| Projects | registration before image, build, start, stop, restart |
| Runtime | isolation across two projects |
| Services | discovery, health, unavailable provider, secret redaction |
| VS Code | native launch, persistence, remote attach, extensions |
| Offline | clean network-disabled project acceptance |
| Cleanup | default, force, clean, clean+force, uncertain ownership |

### 13.2 Documentation to maintain

Update:

- `docs/architecture/overview.md`
- `docs/development/APPLICATION-MANAGER-DEVELOPMENT.md`
- `docs/development/application-manager-implementation.md`
- `docs/development/application-manifast.md`
- `docs/development/docker-data-storage.md`
- New architecture and implementation documents.
- User-facing CLI help and examples.
- Runtime/service manifest references.
- Offline preparation and troubleshooting guide.

Avoid leaving contradictory legacy behavior descriptions in older docs. Add a clear pointer to the v3 architecture where appropriate.

### 13.3 Release gate

- [ ] All tests pass.
- [ ] Existing applications pass smoke tests.
- [ ] Docker Data persistence is verified across rebuild/upgrade.
- [ ] Offline acceptance test passes on a clean test project.
- [ ] All destructive cleanup tests pass.
- [ ] Known limitations are documented.
- [ ] Build artifacts and checksums are recorded.
- [ ] Milestone is tagged only after acceptance.

**Commit boundary:** `test(dev): complete development environment regression and release docs`

---

## 14. Recommended Git milestone structure

Use small, reviewable commits. Suggested sequence:

1. `docs(dev): record development environment baseline`
2. `feat(storage): add persistent development workspace and vscode state`
3. `feat(desktop): add native vscode client`
4. `feat(app-manager): register projects as first-class applications`
5. `feat(cli): add ravi code project workflow`
6. `feat(runtime): add reusable python runtime foundation`
7. `feat(projects): add application-managed project runtime lifecycle`
8. `feat(integration): add manifest-driven service discovery`
9. `feat(vscode): add project remote development and offline preparation`
10. `feat(cli): add ownership-aware project remove semantics`
11. Focused AI/service/runtime commits.
12. `test(dev): complete development environment regression and release docs`

Do not create all these commits in advance. Create each only when its phase is implemented and tested.

---

## 15. Final implementation checklist

- [ ] Phase 0 baseline and VS Code remote/offline experiment complete.
- [ ] Phase 1 persistent Workspace and VS Code state complete.
- [ ] Phase 2 native Host Client complete.
- [ ] Phase 3 project manifests and registration complete.
- [ ] Phase 4 `ravi code` complete.
- [ ] Phase 5 Runtime registry and Python Runtime complete.
- [ ] Phase 6 project build/container lifecycle complete.
- [ ] Phase 7 generic Integration Layer complete.
- [ ] Phase 8 Remote Development and offline acceptance complete.
- [ ] Phase 9 ownership-aware removal complete.
- [ ] Phase 10 AI and optional integrations complete.
- [ ] Phase 11 regression and release complete.

A phase is complete only when its acceptance criteria are met and its regression tests pass. A document update or a successful happy-path demo alone is not sufficient.
