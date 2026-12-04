# RaviOS Development Environment
## Architecture Specification and Phased Implementation Roadmap — v3

**Document type:** Architecture reference and phased roadmap
**Version:** 3.0
**Supersedes:** v2 for the decisions explicitly updated in this document  
**Project:** RaviOS  
**Status:** Approved architectural direction for implementation planning  
**Target:** Buildroot-based RaviOS with Docker Engine and the existing manifest-driven Application Manager  
**Primary user command:** `ravi code`

---

## Version 3.0 — Decision updates

This revision makes the following decisions explicit and authoritative:

- VS Code Client is a native Host application installed in RootFS, not a Docker app.
- Each project has its own remote server/extension-host environment and project-specific remote extensions/settings.
- Client-side and Remote-side extensions are separate resources with separate persistence.
- Offline-first operation is a required architecture property for prepared projects.
- The exact VS Code Server bootstrap/cache/transfer mechanism must be proven experimentally before implementation is considered complete.
- Docker-Data-backed VS Code user data and extension caches must be initialized only after persistent storage readiness.
- The implementation order is updated in Section 24. Where older phase lists conflict with Section 24, Section 24 governs.

## 1. Executive Summary

This document defines the target architecture and implementation plan for an integrated development environment in RaviOS.

The objective is to let a user create, open, develop, run, and remove software projects without manually managing Docker images, containers, runtime dependencies, service endpoints, or editor connection details.

The intended user experience is deliberately simple:

1. Run `ravi code <project-name>`.
2. RaviOS creates the project if it does not exist.
3. RaviOS opens the project in VS Code.
4. The project uses its declared Runtime and requested system services.
5. The user writes code. RaviOS prepares and operates the development environment.
6. The project source remains persistent and independent from its execution environment.

The architecture is based on the existing RaviOS Application Manager. It extends that system with project registration, Runtime definitions, service discovery/integration, persistent Workspace management, and VS Code Remote Development integration.

It must **not** introduce a parallel Project Manager or a second Docker lifecycle manager.

The core separation is:

- **Application Manager:** owns application registration and lifecycle operations.
- **Workspace:** owns persistent project source files.
- **Project definition:** describes a project and its development requirements.
- **Runtime:** provides a reusable language/toolchain base.
- **Project execution environment:** provides project-specific dependencies and execution.
- **Integration Layer:** discovers system services and makes their connection information available to development environments.
- **VS Code:** provides the editor UI and connects to the appropriate remote development environment.

A project is a first-class RaviOS Application from the moment it is created, even if it has no Docker image or container yet.

---

## 2. Goals

### 2.1 Primary goals

- Provide one unified entry point: `ravi code`.
- Open the entire Workspace with `ravi code`.
- Open or create a named project with `ravi code <project-name>`.
- Register projects through the existing Application Manager.
- Keep project source files persistent and independent of Docker images and containers.
- Support multiple language Runtimes without putting every toolchain into one huge image.
- Reuse Runtime base images across projects.
- Isolate project-specific dependencies and environments.
- Integrate projects with RaviOS services such as Ollama, Chromium, PostgreSQL, Redis, Git, Playwright, and future services.
- Discover services from manifests instead of hardcoding service names into the project schema.
- Use VS Code Remote Development so the VS Code extension host and language tooling execute in the project environment.
- Provide an Offline-First Development Infrastructure: after a project is prepared, its editor connection, matching VS Code Server, extensions, Runtime, toolchain, dependencies, and project workflows must remain usable without Internet access.
- Keep lifecycle commands consistent with existing RaviOS Application Manager commands.
- Make project removal safe by default and allow explicit complete deletion.
- Preserve compatibility with existing applications such as Ollama, Chromium, WebUI, and other managed applications.

### 2.2 User-experience goals

The user should not need to understand or manually perform routine operations such as:

- `docker build`
- `docker create`
- `docker run`
- `docker start`
- `docker stop`
- manually mounting Workspace directories
- manually configuring language servers
- manually finding service IP addresses or ports
- manually injecting service environment variables
- manually configuring VS Code Remote Development for each project

The system should infer and prepare the environment from project and Runtime manifests.

### 2.3 Non-goals for the initial implementation

The initial implementation is not intended to:

- Replace Docker Engine.
- Replace the existing Application Manager.
- Build a complete cloud IDE.
- Require a browser-based editor such as code-server.
- Implement a complex multi-user authorization system.
- Enforce an elaborate security policy between local projects and local services.
- Automatically install every possible VS Code extension.
- Guarantee that one VS Code window can attach to multiple isolated Runtime containers simultaneously.
- Modify the existing Chromium or Ollama runtime architecture as a prerequisite.

Security restrictions are not the primary focus of this local development-environment project. The design should remain understandable and extensible rather than introducing unnecessary policy machinery. Existing system and Docker behavior should nevertheless remain predictable.

---

## 3. Architectural Principles

### 3.1 Extend the existing Application Manager

All projects, Runtime applications, and ordinary applications must be visible to the existing Application Manager.

The following commands remain the lifecycle foundation:

```sh
ravi list
ravi status <name>
ravi start <name>
ravi stop <name>
ravi restart <name>
ravi logs <name>
ravi remove <name>
```

The implementation must extend the existing manifest and runtime resolution logic where appropriate. It must not create an independent project-specific Docker lifecycle implementation.

### 3.2 Projects are first-class Applications

A project exists as a registered Application as soon as its project directory and required manifests have been created.

A Docker image is not required for project registration.

A project can therefore be in one of these states:

| State | Meaning |
|---|---|
| Registered | Project directory and valid manifests exist. |
| Prepared | Runtime and requested resources have been resolved. |
| Built | Project execution image exists. |
| Running | Project execution container is running. |
| Stopped | Project is registered and may have a built image, but its container is stopped. |
| Error | A required preparation, build, or lifecycle operation failed. |

The precise internal state model may be refined during implementation, but project existence must never depend on whether a Docker image exists.

### 3.3 Source files and execution environment are separate resources

A project consists of two independently managed parts:

**Project Workspace**
- Source code.
- Project documents.
- Assets.
- User-created configuration.
- Project-local metadata.
- Persistent data that belongs to the project source tree.

**Project execution environment**
- Docker image.
- Container.
- Runtime toolchain.
- Project-specific installed dependencies.
- Runtime mounts and environment configuration.

The execution environment can be rebuilt or removed without deleting the Workspace.

### 3.4 Runtime bases are reusable

A Runtime image such as Python or Node.js should be shared by multiple projects.

A project must not modify the shared Runtime base image when installing project-specific dependencies.

Project-specific dependencies belong in the project execution image, a project-specific persistent environment, or another explicitly defined project resource.

### 3.5 Services are discovered, not enumerated in project schema

The project manifest must not contain a fixed list of supported services.

Instead, each service publishes a machine-readable service definition. Projects request services by their declared identifiers.

Adding a new service should normally require adding its service manifest and integration support, not changing the project schema or adding a new hardcoded conditional to the project manager.

### 3.6 VS Code is the editor client, not the Runtime

VS Code provides the graphical editor. The project Runtime provides the actual language and development environment.

The VS Code Remote Development extension host should execute inside the relevant Runtime container. This allows language extensions, language servers, debuggers, terminals, and build tools to use the same environment as the project.

### 3.7 One VS Code window attaches to one remote environment

A VS Code window connects to one remote environment at a time.

A project-specific window attaches to that project's execution environment. A Workspace-wide window can attach to a general Workspace development environment.

The architecture must not imply that one VS Code extension host can simultaneously execute inside several isolated project Runtime containers.

A future RaviOS VS Code extension or helper may make switching between projects convenient.

---


### 3.8 Host-installed VS Code Client and project-scoped remote environments

RaviOS installs one official VS Code Client as a native desktop application in the operating-system RootFS. It runs in the host Niri/Wayland desktop session. It is not a Docker application and must not be duplicated inside each project Runtime.

Each project has an independent remote development environment. The VS Code Client connects to that environment, where the matching VS Code Server and Remote Extension Host run. Project-specific remote extensions, language services, debuggers, settings, and toolchains are isolated from other projects.

The VS Code Server must not be assumed to exist in a Runtime image. The supported VS Code Remote/Dev Containers bootstrap and installation behavior must be experimentally verified. RaviOS must provide a local, version-matched server payload or a tested local transfer/cache mechanism before claiming offline readiness.

### 3.9 Offline-First Development Infrastructure

**Normative requirement:** Once a project is prepared, its development environment must remain fully usable without an Internet connection.

Offline readiness is an explicit, verifiable project property, not an assumption. A project is offline-ready only when all required components have been acquired and made locally available, including as applicable:

- The VS Code Client version and its required host libraries.
- The exact matching VS Code Server build required by that Client.
- Remote extensions as VSIX packages and their remote-side installation.
- Project Runtime base image and project execution image.
- Language toolchains, package dependencies, native build dependencies, and debugger adapters.
- Required service images and local service endpoints.
- Project configuration, generated Dev Container configuration, and local metadata.
- Any additional project assets that the project declares as required.

The Client's local cache does not automatically prove that a Dev Containers remote container can install its server offline. The server bootstrap path must be tested with networking disabled. The implementation must distinguish Client-side extensions from Remote-side extensions and persist the latter per project.

A preparation workflow (candidate command: `ravi prepare <project>`) may acquire, validate, and stage all required components. The command name and exact CLI surface remain subject to Phase 0 compatibility review. Do not implement a second lifecycle manager to support preparation; integrate it with Application Manager and existing resource providers.

A prepared project must report:
- which components are ready locally;
- exact version/build identifiers where relevant;
- which dependencies are missing;
- whether the project can start and attach with networking disabled.

Offline mode cannot supply uncached dependencies. If a required artifact is missing, RaviOS must report the missing item and the action needed while preserving the project Workspace.

### 3.10 VS Code distribution and RootFS integration

For the current personal RaviOS image, the planned editor is the official Microsoft VS Code Linux x64 build, subject to its applicable license and distribution terms. Revisit redistribution and branding requirements before publishing images or redistributing the binary.

Integrate it as a dedicated Buildroot external package, not as an Application Manager Docker bundle. The proposed package structure is:

```text
buildroot-external/package/ravios-vscode-client/
├── Config.in
├── ravios-vscode-client.mk
└── ravios-vscode-client.hash
```

Install the application under `/opt/ravios/vscode`, expose `/usr/bin/code`, and add a desktop entry. Verify actual binary dependencies against the RaviOS RootFS instead of blindly adding a large dependency set. GTK3 is required by the official Linux build; GTK4 alone is not a substitute. Check GLIBC/GLIBCXX, NSS/NSPR, libsecret, X11/XWayland, Wayland, Mesa/EGL, DBus, fonts, and other dependencies through inspection and runtime testing.

Persist VS Code user data and Client-side extensions under Docker Data, for example:

```text
/var/lib/docker/ravios-vscode/
├── user-data/
└── client-extensions/
```

Initialize these paths only after Docker Data mount verification. If Docker Data is unavailable, fail safely rather than silently writing durable editor state into RootFS.

Remote extension packages (VSIX) and project-specific Remote Extension Host data must be staged/persisted per project under Docker Data. Never conflate Client-side extensions with Remote extensions.

### 3.11 `ravi code` and the native editor

`ravi code` remains the single user-facing entry point. With no project argument it opens `/workspace`. With a project argument it creates or opens that project and opens it in the Host VS Code Client. The Application Manager prepares/starts the project's remote environment when the workflow requires it and connects the Client using the verified Remote Development mechanism.

A project with no Runtime remains a valid registered project and can be opened in the general Workspace environment. Do not silently assign a language Runtime.

The native VS Code Client is outside `artifacts/ravios-apps`. If RaviOS later introduces a unified native desktop-app registry, VS Code may be represented there, but that is not a prerequisite for the initial implementation.


## 4. High-Level Architecture

```text
                         User
                          |
                          v
                    ravi code [CLI]
                          |
             +------------+-------------+
             |                          |
             v                          v
      Project Resolution          VS Code Client
             |                          |
             v                          v
       project.json              Remote Development
             |                          |
             v                          |
      Application Manager <-------------+
             |
     +-------+-------------------+
     |       |                   |
     v       v                   v
  Runtime  Integration        Workspace
  Resolver   Layer            Manager
     |       |                   |
     v       v                   v
 Runtime   Service             Persistent
  Image   Discovery            Project Files
     |       |
     v       v
 Project Execution Environment
     |
     +------ Workspace Mount
     |
     +------ Requested Service Connections
     |
     +------ VS Code Server / Extension Host
```

### 4.1 Main components

| Component | Responsibility |
|---|---|
| `ravi` CLI | Unified user-facing command dispatcher. |
| Application Manager | Application discovery, manifest validation, import/refresh, lifecycle, container operations. |
| Project definition | Project identity, Runtime selection, requested services, editor preferences, and project settings. |
| Runtime definition | Describes a reusable development Runtime and its capabilities. |
| Workspace Manager | Creates and maintains the persistent Workspace and project directories. |
| Integration Layer | Discovers services and resolves their connection details. |
| Project environment builder | Builds or prepares a project-specific execution image. |
| Project environment runtime | Starts, stops, inspects, and logs the project container through Application Manager. |
| VS Code integration | Opens local or remote Workspace paths and connects to the correct environment. |

### 4.2 Existing infrastructure to preserve

The current RaviOS implementation already provides important foundations:

- `ravi` command dispatcher.
- Manifest-driven application runtime.
- Application bundle directories.
- `app.json`.
- Import and refresh operations.
- Config Files Manager.
- Resource providers.
- Shared Docker network behavior.
- Persistent Docker Data storage.
- Application CLI link registration.
- Existing app lifecycle behavior.

New functionality should reuse these facilities rather than replacing them.

---

## 5. Storage and Workspace Architecture

### 5.1 Persistent storage location

The Workspace must be stored on the persistent Docker Data filesystem, not in the read-only or replaceable RootFS.

Proposed canonical host path:

```text
/var/lib/docker/ravios-workspace
```

Proposed user-facing path:

```text
/workspace
```

`/workspace` should be a stable symlink to the persistent location:

```text
/workspace -> /var/lib/docker/ravios-workspace
```

The exact location can be made configurable later, but the canonical path must be defined in one place and used consistently by boot initialization, project creation, container mounts, and documentation.

### 5.2 Boot initialization

Workspace initialization must run only after Docker Data has been successfully mounted and verified.

The initialization should:

1. Verify that Docker Data is mounted and ready.
2. Create `/var/lib/docker/ravios-workspace` if it does not exist.
3. Create or validate `/workspace`.
4. Ensure the symlink points to the canonical persistent directory.
5. Create required top-level directories.
6. Apply the intended ownership and permissions.
7. Avoid silently creating a fallback Workspace on RootFS if Docker Data is unavailable.

If Docker Data is unavailable, the system must not silently write project data to RootFS. The error should be explicit and actionable.

The implementation should follow the existing Docker Data startup ordering and the established user-data initialization pattern. The Workspace initializer must not race Docker Data mounting or Docker daemon startup.

### 5.3 Proposed directory layout

```text
/workspace/
├── .ravios/
│   ├── workspace.json
│   └── metadata/
│
├── my-ai-project/
│   ├── .ravios/
│   │   └── project.json
│   ├── app.json
│   ├── README.md
│   ├── src/
│   ├── tests/
│   └── ...
│
├── my-web-project/
│   ├── .ravios/
│   │   └── project.json
│   ├── app.json
│   ├── package.json
│   ├── src/
│   └── ...
│
└── another-project/
    ├── .ravios/
    │   └── project.json
    └── ...
```

The project directory is the authoritative location for its source files and project metadata.

The `app.json` is the Application Manager identity/lifecycle manifest. The `project.json` is the development-project definition. They have separate responsibilities.

The `.ravios/` directory keeps RaviOS-specific project metadata grouped and avoids cluttering the project root. A compatibility decision about whether `project.json` should also be exposed at the project root can be made during implementation; the canonical path must remain unambiguous.

### 5.4 Workspace-wide VS Code environment

`ravi code` without a project name opens the entire `/workspace` directory.

This requires a general Workspace development environment with a suitable editor server and baseline tools.

The Workspace-wide environment must not be treated as the Runtime for every project. It is an entry point for browsing and editing all projects. A project-specific environment remains responsible for its own language toolchain and dependencies.

### 5.5 Workspace mounts

The Workspace should be mounted into:

- The Workspace-wide development environment.
- Each project execution environment that needs access to its source.
- Any future supported development tool that needs project files.

The mount must preserve the same project paths where possible, so editor paths, terminal paths, and build-tool paths remain consistent.

---

## 6. Manifest Architecture

The design uses distinct manifests with distinct responsibilities.

| Manifest | Purpose |
|---|---|
| `app.json` | Application identity and Application Manager lifecycle configuration. |
| `project.json` | Project development requirements and project-specific settings. |
| `runtime.json` | Reusable development Runtime definition. |
| `service.json` | Service discovery and connection metadata. |
| Config Files Manager definitions | Managed configuration files and their lifecycle. |

Do not merge all of these responsibilities into one oversized manifest.

### 6.1 `app.json`

`app.json` remains the Application Manager's primary application manifest.

For a project, it identifies the project as an Application and provides the lifecycle metadata required by the existing Application Manager.

A project `app.json` must be valid at project creation time, even if:
- no project image exists,
- no project container exists,
- the Runtime has not yet been built,
- the project has never been started.

The Application Manager must be able to list and inspect such a project.

Illustrative example:

```json
{
  "name": "my-ai-project",
  "cli_name": "my-ai-project",
  "version": "0.1.0",
  "type": "project",
  "description": "My AI development project",
  "project_manifest": ".ravios/project.json",
  "workspace": "/workspace/my-ai-project"
}
```

This is an illustrative target schema, not a claim that the current Application Manager already accepts these exact fields. Implementation must first inspect and extend the current validator and runtime parser compatibly.

### 6.2 `project.json`

`project.json` describes what the project needs.

Illustrative example:

```json
{
  "schema_version": 1,
  "name": "my-ai-project",
  "runtime": {
    "name": "python",
    "version": "3.13",
    "image": "ravios-runtime-python:3.13"
  },
  "services": {
    "ollama": true,
    "postgres": true,
    "redis": false
  },
  "editor": {
    "vscode": {
      "enabled": true,
      "extensions": [
        "ms-python.python"
      ]
    }
  },
  "environment": {
    "variables": {}
  },
  "build": {
    "dockerfile": "Dockerfile",
    "context": "."
  },
  "run": {
    "working_dir": "/workspace/my-ai-project"
  }
}
```

Important semantics:

- `runtime.name` identifies a Runtime definition.
- Runtime version/image selection should be resolved against registered Runtime manifests.
- `services` is an open-ended map. It must not be restricted to a hardcoded enum.
- `true` means the project requests access to that service. It does not necessarily mean that a duplicate service instance should be launched.
- A service can be already running as a system application. The Integration Layer resolves its existing endpoint.
- Service-specific overrides may be supported when a project intentionally needs a non-default endpoint.
- Editor extension recommendations are metadata. The system should not silently install arbitrary extensions without an explicit policy/UX decision.
- `Dockerfile` may be user-authored or generated. The architecture should support both.

### 6.3 `runtime.json`

A Runtime definition describes a reusable base development environment.

Illustrative example:

```json
{
  "schema_version": 1,
  "name": "python",
  "version": "3.13",
  "image": "ravios-runtime-python:3.13",
  "category": "development-runtime",
  "description": "Python development base runtime",
  "capabilities": {
    "languages": ["python"],
    "tools": ["python", "pip", "git"],
    "vscode_server": true
  },
  "defaults": {
    "working_dir": "/workspace"
  }
}
```

Runtime manifests should be extensible and should not assume that only Python, Node.js, Go, or Java will ever exist.

Potential Runtime families include:

- Python
- Node.js
- Go
- Java
- Rust
- .NET
- PHP
- Ruby
- C/C++
- general-purpose Linux development tools

Runtime base images should be imported, registered, and refreshed through the existing Application Manager mechanisms wherever practical.

### 6.4 `service.json`

A service manifest advertises how a managed application can be consumed by other applications.

Illustrative Ollama service definition:

```json
{
  "schema_version": 1,
  "name": "ollama",
  "service_type": "http",
  "endpoints": [
    {
      "name": "api",
      "protocol": "http",
      "host": "ollama",
      "port": 11434,
      "path": "/"
    }
  ],
  "environment": {
    "OLLAMA_HOST": "http://ollama:11434"
  },
  "healthcheck": {
    "type": "http",
    "endpoint": "api",
    "path": "/api/tags"
  }
}
```

Illustrative PostgreSQL service definition:

```json
{
  "schema_version": 1,
  "name": "postgres",
  "service_type": "tcp",
  "endpoints": [
    {
      "name": "database",
      "protocol": "tcp",
      "host": "postgres",
      "port": 5432
    }
  ],
  "environment": {
    "PGHOST": "postgres",
    "PGPORT": "5432"
  }
}
```

A service manifest may describe:

- HTTP/HTTPS endpoints.
- TCP endpoints.
- Unix sockets.
- Environment variables.
- Container network aliases.
- Host-side paths or mounts when required.
- Readiness and health checks.
- Default connection names.
- Optional endpoint overrides.
- Service-specific connection metadata.

The schema should support different connection types without forcing every service into an HTTP URL model.

### 6.5 Service manifest location

A service manifest should live alongside the application manifest:

```text
ravios-apps/
├── ollama/
│   ├── app.json
│   ├── service.json
│   └── config/
├── chromium/
│   ├── app.json
│   ├── service.json
│   └── config/
└── postgres/
    ├── app.json
    └── service.json
```

An application does not need a `service.json` if it does not expose a service intended for integration.

A Runtime application may have `runtime.json` instead of, or in addition to, a service definition depending on whether it also exposes a service.

### 6.6 Schema versioning and validation

Every new manifest type should include a schema version.

Validation must:
- reject malformed JSON,
- validate required fields,
- reject invalid types,
- handle unknown optional fields compatibly,
- provide useful error messages,
- avoid silently changing user-authored project configuration.

The current lightweight parser and validation approach should be reused where appropriate, but new schema complexity should be implemented carefully. Do not duplicate fragile JSON parsing logic across several scripts.

---

## 7. Runtime Architecture

### 7.1 Runtime base images

Runtime images are reusable foundations.

Examples:

```text
ravios-runtime-python:3.13
ravios-runtime-nodejs:22
ravios-runtime-go:1.x
ravios-runtime-java:21
```

Exact versions and image naming should be finalized when each Runtime is implemented.

Runtime images should contain:
- language runtime,
- standard package tooling,
- essential development utilities,
- VS Code Server prerequisites or the supported remote-server bootstrap,
- a non-project-specific baseline.

They should not contain every dependency for every project.

### 7.2 Project-specific environment

Each project receives an execution environment based on its selected Runtime.

Project dependencies must not leak into other projects merely because they share the same Runtime base.

For example:

```text
Python Runtime Base
       |
       +---- Project A image
       |       +---- Project A Python dependencies
       |
       +---- Project B image
               +---- Project B Python dependencies
```

A project's image may be:
- built from a generated Dockerfile,
- built from a user-provided Dockerfile,
- prepared from a Runtime base plus a declared dependency-installation procedure.

The initial implementation should choose one predictable default strategy and leave room for alternatives.

### 7.3 Dependency persistence

The design must distinguish:
- dependencies baked into an image,
- dependencies installed into a persistent project environment,
- temporary container-layer changes.

The recommended default is reproducibility: project dependencies should be described in project-native files such as `requirements.txt`, `pyproject.toml`, `package.json`, lockfiles, or equivalent files, and installed during image preparation/build.

A user should not lose source code when rebuilding an image. Whether package caches or virtual environments are retained is a separate implementation choice.

### 7.4 Runtime selection

If `project.json` already declares a Runtime, `ravi code <project>` should prepare the environment using that Runtime without asking the user to select it again.

If a newly created project has no Runtime selected and a Runtime is necessary for the requested operation, the future UX may prompt the user to choose one.

The system should not force a Runtime selection merely to register or open a source directory if no Runtime is needed yet.

### 7.5 General Workspace Runtime

The Workspace-wide VS Code environment is separate from project-specific Runtime environments.

It should contain only the baseline tools required to:
- run VS Code Server,
- browse and edit Workspace files,
- perform general terminal operations,
- open a project-specific remote environment.

It must not become an oversized image containing every supported language and service client.

---

## 8. RaviOS Integration Layer

### 8.1 Purpose

The Integration Layer provides generic service discovery and connection resolution for project environments.

It is not a hardcoded collection of special cases for Ollama and Chromium.

Its responsibilities are:

1. Discover applications that publish `service.json`.
2. Validate service definitions.
3. Determine whether the provider application is registered and available.
4. Resolve service endpoints for the consumer's network context.
5. Provide environment variables and other connection metadata to the project environment.
6. Optionally perform readiness checks.
7. Report clear errors when a requested service cannot be resolved.

### 8.2 Service discovery

The Integration Layer should discover services from registered application bundles.

It should not maintain a separate fixed registry that must be manually updated every time a service is added.

The authoritative service definition should be the service manifest associated with the provider application.

The discovery implementation must account for:
- missing service manifests,
- invalid service manifests,
- disabled or unavailable applications,
- multiple versions or instances where supported,
- endpoint overrides,
- services that are already running,
- services that are not running.

### 8.3 Requested service semantics

Example:

```json
{
  "services": {
    "ollama": true,
    "postgres": true,
    "redis": false
  }
}
```

Interpretation:

- `ollama: true`: this project requests connection information for Ollama.
- `postgres: true`: this project requests connection information for PostgreSQL.
- `redis: false`: this project does not request Redis.

A request does not automatically imply that RaviOS must create another copy of a service.

The normal behavior should be to resolve the already registered system service and make it accessible to the project environment.

If the service is not available, the system should report the missing/unavailable dependency and follow the selected lifecycle policy. The initial implementation should avoid silently launching duplicate stateful services.

### 8.4 Service connectivity

The current Application Manager uses a shared Docker network (`ravios-net` by default, configurable through the existing network mechanism).

The Integration Layer should reuse the existing network model where appropriate.

It should resolve the actual service host and port from service metadata and the provider application's runtime configuration. It must not assume that every service uses the same hostname or port.

For a container-to-container connection, the resolved hostname should be reachable from the consumer container.

For Unix sockets or host-side services, the service manifest may describe the necessary mount or connection mechanism.

### 8.5 Example services

The architecture should be able to describe services such as:

| Service | Possible integration |
|---|---|
| Ollama | HTTP API endpoint and environment variable. |
| Chromium | Browser endpoint, remote debugging endpoint, or browser automation connection, depending on implementation. |
| PostgreSQL | TCP host/port and database environment variables. |
| Redis | TCP host/port and connection URL. |
| Docker Engine | Docker socket or another configured Docker endpoint. |
| Git | Executable/tool availability or a shared host integration. |
| Playwright | Browser automation tooling and browser endpoint. |
| MQTT | Broker host/port and protocol metadata. |
| RabbitMQ | AMQP endpoint and management endpoint. |
| MinIO | S3-compatible endpoint and optional credentials/configuration references. |
| Prometheus | HTTP query endpoint. |
| Grafana | HTTP endpoint. |

This list is illustrative, not a fixed supported-services enum.

### 8.6 No unnecessary security framework

The initial goal is local development convenience and consistent integration.

The Integration Layer should not be designed as an elaborate authorization gateway. It should provide discovery and configuration.

Where a service requires a socket mount or direct local access, the implementation may support it. Such access should be explicit in the service definition and project resolution output so that behavior remains understandable.

---

## 9. VS Code Integration

### 9.1 Client/server model

Use VS Code Client with VS Code Remote Development.

- The client provides the graphical editor UI.
- VS Code Server and the extension host execute in the selected remote environment.
- Language extensions, language servers, debuggers, terminals, and build tools operate inside the project Runtime container.

This avoids the limitations of running language tooling in a separate container while merely forwarding individual commands to it.

### 9.2 Project-specific workflow

For:

```sh
ravi code my-ai-project
```

The intended flow is:

1. Resolve the project name.
2. If the project does not exist, create its directory and initial manifests.
3. Validate `app.json` and `project.json`.
4. Read the selected Runtime, if present.
5. Resolve requested services through the Integration Layer.
6. Prepare/build the project execution image if needed.
7. Create or start the project execution container.
8. Ensure the Workspace is mounted.
9. Ensure VS Code Server/Remote Development can attach to that container.
10. Open the project in VS Code using the supported remote connection mechanism.

If the project already exists, do not overwrite its source files or replace its manifests with templates.

If a Runtime is already defined, do not ask the user to select it again.

### 9.3 Workspace-wide workflow

For:

```sh
ravi code
```

The intended flow is:

1. Verify Workspace readiness.
2. Ensure the general Workspace development environment is available.
3. Open `/workspace` in VS Code.
4. Allow the user to browse all registered projects.
5. Provide a clear way to open a project in its own Runtime environment.

### 9.4 Remote connection mechanism

The implementation must select and document a reliable mechanism for opening a specific container in VS Code Remote Development.

Potential approaches include:
- VS Code Dev Containers integration.
- A generated `.devcontainer/devcontainer.json`.
- A supported Remote SSH or equivalent connection mechanism.
- A RaviOS-specific helper/extension that selects and opens the correct environment.

The first implementation should use the most maintainable supported mechanism rather than building a custom VS Code protocol implementation.

A generated `.devcontainer/devcontainer.json` may be appropriate, but it must not become a second source of truth. It should be generated from `project.json` and Runtime/service resolution data, or be explicitly user-owned with a documented precedence model.

### 9.5 Extensions

Projects may declare recommended extensions.

Examples:
- Python extension.
- JavaScript/TypeScript tooling.
- Go extension.
- Rust Analyzer.
- Continue.
- Cline.
- Roo Code.
- Other AI coding extensions.

The architecture should support convenient installation and configuration of AI coding extensions.

However:
- extension availability may depend on VS Code Marketplace access and licensing,
- extension installation may be user-controlled,
- extensions that require host-side GUI integration must be distinguished from remote extension-host extensions,
- system services such as Ollama should be exposed through Integration Layer connection settings rather than hardcoded into one extension.

### 9.6 Browser-based editor

`code-server` may be offered as an optional future access method.

It is not the core architecture and must not replace the VS Code Client + Remote Development design.

---

## 10. Unified CLI Specification

### 10.1 `ravi code`

This is the single user-facing development entry point.

```sh
ravi code
ravi code <project-name>
```

Behavior:

| Command | Expected behavior |
|---|---|
| `ravi code` | Open the entire `/workspace` in VS Code using the general Workspace environment. |
| `ravi code <existing-project>` | Prepare the project's declared environment and open that project in VS Code. |
| `ravi code <new-project>` | Create the project and its initial manifests, then open it in VS Code. |

No separate `ravi dev` command family should be introduced.

### 10.2 Existing Application Manager commands

Projects use the same commands as other Applications:

| Command | Project behavior |
|---|---|
| `ravi list` | Show all managed Applications and registered projects. |
| `ravi status <name>` | Show project registration, Runtime, image, container, and execution state. |
| `ravi start <name>` | Prepare/build the required execution environment if necessary, then start the project container. |
| `ravi stop <name>` | Stop the project container. |
| `ravi restart <name>` | Restart the project execution environment. |
| `ravi logs <name>` | Show logs from the project container. |
| `ravi remove <name>` | Remove the execution container/resources according to default safe behavior; preserve project source. |

The implementation should not introduce duplicate commands such as `ravi project start` or `ravi dev stop`.

### 10.3 `ravi remove` semantics

The agreed design uses optional flags to distinguish routine environment cleanup from complete project deletion.

| Command | Behavior |
|---|---|
| `ravi remove my-project` | Remove the project's execution container and associated transient execution resources. Preserve Workspace and project manifests. |
| `ravi remove my-project --force` | Force removal of the execution environment, including stopping a running container if necessary. Preserve Workspace. |
| `ravi remove my-project --clean` | Completely remove the project, including its project-owned execution resources and Workspace files. Ask for explicit confirmation. |
| `ravi remove my-project --clean --force` | Completely remove the project without interactive confirmation; force-stop/remove execution resources as necessary. |

The flags are independent:

- `--clean` controls **what is deleted**.
- `--force` controls **whether the operation may proceed without normal interactive safeguards / graceful handling**.

`--force` alone must never mean delete source files.

`--clean` must not delete shared Runtime base images or shared service data.

The exact behavior of `--clean --force` should be documented in help output because it is destructive.

#### 10.3.1 Default removal

Default removal should:
- stop/remove the project container as required,
- remove project-specific transient execution resources where safe,
- preserve the project directory,
- preserve `app.json`,
- preserve `project.json`,
- preserve user source files,
- preserve user-managed project configuration,
- preserve shared Runtime images,
- preserve shared service containers and volumes.

The project remains registered and visible in `ravi list`.

#### 10.3.2 Clean removal

`--clean` should:
- stop/remove the project container,
- remove the project-specific image if it is exclusively owned by that project,
- remove project-owned volumes only when ownership is established,
- remove generated project environment artifacts,
- remove the project Workspace directory,
- remove its project registration/manifests,
- refresh CLI/application registration as required.

The implementation must never infer ownership from a name alone if that could delete shared resources.

#### 10.3.3 Force behavior

`--force` should:
- allow removal when a project container is running,
- stop or forcibly remove the container according to the implementation's lifecycle policy,
- bypass interactive confirmation when combined with `--clean`,
- report any resource that could not be removed.

`--force` should not silently delete shared data or unrelated resources.

#### 10.3.4 Confirmation

Recommended behavior:

- `ravi remove project` — safe default, no Workspace deletion.
- `ravi remove project --force` — force execution-environment removal, still preserve Workspace.
- `ravi remove project --clean` — show a clear destructive summary and request confirmation.
- `ravi remove project --clean --force` — non-interactive complete deletion.

A future `--yes` alias could be considered, but should not be added unless it provides a distinct, useful automation behavior. Avoid unnecessary flag proliferation.

### 10.4 Command dispatch compatibility

The current `ravi` dispatcher may treat an unknown command as an application CLI name/start request.

Therefore `code` must be implemented as an explicit built-in command before the generic application fallback.

The new command must not break:
- existing application CLI shortcuts,
- `ravi import`,
- `ravi refresh`,
- `ravi install-cli`,
- existing start/stop/remove behavior for ordinary applications.

### 10.5 Help and errors

`ravi --help` and `ravi help` should document the new `code` command and the removal flags.

Error messages should distinguish:
- project not found,
- invalid project manifest,
- Runtime not registered,
- Runtime image unavailable,
- requested service not found,
- requested service unavailable,
- Workspace not mounted,
- VS Code not installed or not reachable,
- image build failure,
- container creation/start failure.

---

## 11. Project Creation Lifecycle

### 11.1 Creation through `ravi code`

When the user runs:

```sh
ravi code sample-project
```

and the project does not exist, RaviOS should:

1. Validate the project name.
2. Verify Workspace readiness.
3. Check that the target directory does not already contain unrelated data.
4. Create `/workspace/sample-project`.
5. Create `.ravios/`.
6. Generate a valid `app.json`.
7. Generate a valid initial `project.json`.
8. Create the initial project structure, such as `README.md`.
9. Register the project with the existing Application Manager.
10. Validate the new manifests.
11. Resolve a Runtime if one is already declared or selected.
12. Prepare the environment when sufficient information exists.
13. Open the project in VS Code.

A project must be registered before its image is built.

### 11.2 Existing project

If the project already exists:
- do not overwrite source files,
- do not reset user configuration,
- do not replace its manifests with defaults,
- validate its current manifests,
- use its declared Runtime,
- resolve its requested services,
- prepare the environment if needed,
- open the existing project.

### 11.3 Project names

Project-name validation should prevent:
- empty names,
- path traversal,
- absolute paths,
- path separators where not allowed,
- names that collide with built-in `ravi` commands where problematic,
- unsafe Docker resource names.

The user-facing project name and sanitized Docker resource identifiers may be stored separately if necessary.

### 11.4 Registration and discovery

The Application Manager must discover project bundles through the same general mechanism used for applications, with project-aware validation where needed.

`ravi refresh` should refresh registration/CLI links for valid project bundles as well as ordinary app bundles, without inventing projects from arbitrary directories.

---

## 12. Application Manager Integration

### 12.1 Preserve existing responsibilities

The Application Manager remains responsible for:
- discovering application bundles,
- validating application manifests,
- resolving image archives,
- loading images,
- resolving providers/resources,
- creating and starting containers,
- stopping and removing containers,
- logs and status,
- CLI registration,
- import and refresh.

Project-specific logic should be implemented as an extension or a well-defined layer invoked by the Application Manager, not as a second independent lifecycle manager.

### 12.2 Project-aware lifecycle hooks

The existing runtime may need project-aware preparation hooks:

- Resolve `project.json`.
- Resolve Runtime base image.
- Resolve requested services.
- Generate or validate project build configuration.
- Build project image if required.
- Resolve Workspace mount.
- Resolve editor/server integration.
- Then hand the final container configuration to the existing Application Manager lifecycle implementation.

The exact module boundaries should follow the current `app-runtime.sh` architecture.

### 12.3 Reuse Config Files Manager

The Config Files Manager remains responsible for managed configuration file lifecycle.

Project-specific configuration should use the existing manager where the semantics fit.

Do not create a second generic configuration-file manager for projects.

The existing behavior that preserves managed configuration on ordinary application removal should remain compatible. Project `--clean` is an explicit higher-level deletion operation and must deliberately decide which project-owned managed configuration is removed.

### 12.4 Reuse resource providers

Existing resource providers should continue to resolve resources such as:
- volumes,
- network,
- display,
- GPU,
- audio,
- other supported system capabilities.

Project execution environments should use these providers where applicable.

New service resolution should be integrated cleanly without duplicating existing network or volume logic.

### 12.5 Import and refresh

Runtime images should be registered using the existing import/refresh mechanism where possible.

Do not make Runtime images a completely separate image-management subsystem.

A Runtime definition may be stored with the corresponding Runtime application bundle, and the Application Manager can associate the `runtime.json` metadata with that registered image.

---

## 13. Proposed Repository and Bundle Layout

### 13.1 System application bundles

```text
artifacts/ravios-apps/
├── ollama/
│   ├── app.json
│   ├── service.json
│   ├── config/
│   └── image/
│
├── chromium/
│   ├── app.json
│   ├── service.json
│   ├── config/
│   └── image/
│
├── postgres/
│   ├── app.json
│   ├── service.json
│   └── config/
│
├── python/
│   ├── app.json
│   ├── runtime.json
│   └── image/
│
└── nodejs/
    ├── app.json
    ├── runtime.json
    └── image/
```

The examples are target structure proposals. Existing bundles must be migrated incrementally and remain valid during the transition.

### 13.2 User project Workspace

```text
/workspace/
├── .ravios/
│   └── workspace.json
│
├── project-a/
│   ├── app.json
│   ├── .ravios/
│   │   └── project.json
│   ├── Dockerfile
│   └── source files...
│
└── project-b/
    ├── app.json
    ├── .ravios/
    │   └── project.json
    └── source files...
```

### 13.3 Generated artifacts

Generated files should be distinguishable from user-authored files.

For example:
- generated Dockerfiles should be marked or stored in a generated subdirectory,
- generated Dev Container configuration should have a clear ownership policy,
- generated environment files should be reproducible from manifests,
- user-authored files must not be overwritten during `ravi code` or `ravi start`.

---

## 14. Phased Implementation Roadmap

Implementation should proceed in small, testable phases. Each phase should preserve the existing working OS and Application Manager behavior.

### Phase 0 — Repository audit and compatibility baseline

**Purpose:** Establish the exact current behavior before changing code.

Tasks:
1. Inspect the current `ravi` dispatcher.
2. Inspect `app-runtime.sh`.
3. Inspect bundle validation and manifest parsing.
4. Inspect `ravi list`, `status`, `start`, `stop`, `restart`, `logs`, `remove`.
5. Inspect import/refresh and CLI link registration.
6. Inspect Config Files Manager integration.
7. Inspect Docker Data startup and user-data initialization order.
8. Inspect current shared network and volume provider behavior.
9. Record the current test commands and known limitations.
10. Identify assumptions in the current implementation that would conflict with project bundles.

Deliverables:
- Current-state architecture notes.
- Compatibility checklist.
- Test baseline.
- Explicit list of files/modules requiring extension.

Acceptance criteria:
- Existing applications can be listed, started, stopped, inspected, and removed exactly as before.
- No current app behavior is changed merely to prepare for project support.

### Phase 1 — Persistent Workspace foundation

**Purpose:** Establish a stable source-code location independent of RootFS.

Tasks:
1. Define the canonical Workspace path under Docker Data.
2. Add a Workspace initialization script or extend the existing user-data initialization component.
3. Ensure initialization occurs after Docker Data is mounted and verified.
4. Create `/workspace` as a stable symlink.
5. Create the Workspace metadata directory.
6. Define ownership and permissions consistent with the current desktop/user model.
7. Add a readiness check usable by the `ravi` CLI.
8. Ensure no RootFS fallback is used when Docker Data is unavailable.
9. Add diagnostics for missing mount, broken symlink, and permission errors.

Acceptance criteria:
- Workspace survives OS rebuild/reinstall when Docker Data is preserved.
- `/workspace` always resolves to the canonical persistent location when ready.
- If Docker Data is unavailable, project creation fails with a clear error.
- No project files are written to RootFS as a fallback.

### Phase 2 — Project manifest model and first-class registration

**Purpose:** Make a project a valid Application before an image exists.

Tasks:
1. Define and document the project `app.json` fields.
2. Define `project.json` schema version 1.
3. Extend bundle validation to recognize project bundles.
4. Extend discovery/listing to include registered projects.
5. Extend status output to distinguish Registered, Prepared, Built, Running, Stopped, and Error states where practical.
6. Ensure a missing image is valid for a registered project.
7. Ensure project manifests are not treated as ordinary container manifests until execution preparation is requested.
8. Add project-name validation.
9. Ensure refresh can validate and register projects without creating projects from arbitrary folders.

Acceptance criteria:
- A project containing valid `app.json` and `project.json` appears in `ravi list` without an image.
- `ravi status <project>` reports a meaningful registered/not-built state.
- Invalid project manifests produce actionable errors.
- Existing application bundles remain valid.

### Phase 3 — Unified `ravi code` command and project creation

**Purpose:** Introduce the single user-facing development command.

Tasks:
1. Add `code` as an explicit built-in command in the `ravi` dispatcher before generic app fallback.
2. Implement `ravi code` Workspace-wide behavior.
3. Implement `ravi code <project-name>` lookup.
4. Implement project directory creation when the project does not exist.
5. Generate initial `app.json` and `project.json`.
6. Create a README and minimal starter structure.
7. Preserve existing project files and manifests when the project already exists.
8. Register the project through the Application Manager.
9. Add clear help output and error handling.
10. Initially allow opening the Workspace/project with the available editor mechanism even before full Runtime integration is complete.

Acceptance criteria:
- `ravi code` opens `/workspace`.
- `ravi code new-project` creates and registers the project.
- Running the same command again opens the existing project without overwriting files.
- `code` is not interpreted as an application name by the generic fallback.
- Existing application CLI shortcuts continue to work.

### Phase 4 — Runtime definitions and Runtime registry

**Purpose:** Add reusable language/toolchain foundations.

Tasks:
1. Define `runtime.json` schema.
2. Decide the canonical Runtime bundle layout.
3. Add Runtime discovery through existing Application Manager bundles.
4. Associate Runtime definitions with registered Runtime applications/images.
5. Implement Runtime validation and status output.
6. Add one initial Runtime (recommended: a general Python Runtime or another agreed first target).
7. Ensure Runtime images can be imported/refreshed through existing mechanisms.
8. Define image versioning and update behavior.
9. Keep Runtime base images reusable and independent from project-specific dependencies.

Acceptance criteria:
- A Runtime can be registered and discovered.
- A project can refer to a registered Runtime by name/version.
- Runtime image availability is reported clearly.
- Runtime base images are not removed when an individual project is removed.

### Phase 5 — Project execution image and container lifecycle

**Purpose:** Turn a registered project into an executable development environment.

Tasks:
1. Define the default project image build strategy.
2. Support a generated Dockerfile or user-provided Dockerfile with clear precedence.
3. Build a project-specific image from its Runtime base.
4. Install project dependencies using project-native dependency files.
5. Mount the persistent project Workspace into the container.
6. Use the existing Application Manager to create/start/stop/restart/remove the container.
7. Reuse existing network, volume, and resource providers.
8. Implement project-aware status and logs.
9. Ensure image rebuilds do not delete source files.
10. Ensure container recreation preserves project source and managed configuration.

Acceptance criteria:
- `ravi start <project>` builds/prepares the image if needed and starts the project container.
- `ravi stop`, `restart`, `status`, and `logs` operate through the existing Application Manager.
- Project dependencies do not leak into another project using the same Runtime.
- Removing the project container does not delete the Workspace.

### Phase 6 — Generic Integration Layer and service manifests

**Purpose:** Allow project environments to consume RaviOS services through declarative metadata.

Tasks:
1. Define `service.json` schema.
2. Add service manifest validation.
3. Discover service definitions from registered application bundles.
4. Resolve service endpoints from provider manifests/runtime state.
5. Support HTTP, TCP, Unix socket, and environment-variable metadata as required.
6. Reuse the current shared Docker network model where appropriate.
7. Implement requested-service resolution from `project.json`.
8. Define behavior for unavailable services.
9. Support explicit endpoint overrides.
10. Add diagnostic output showing which services were resolved and how.
11. Add a service manifest to Ollama as the first integration example.
12. Add Chromium integration only after its intended connection model is defined.
13. Add further service manifests incrementally (PostgreSQL, Redis, etc.).

Acceptance criteria:
- A project can request a service by manifest name.
- The project schema does not need to be changed to add a new service type.
- The Integration Layer resolves the provider's actual endpoint.
- No duplicate service container is started merely because a project requests access.
- Missing services generate clear diagnostics.
- Existing applications without `service.json` continue to work.

### Phase 7 — VS Code Remote Development integration

**Purpose:** Make the project Runtime the actual development environment used by VS Code.

Tasks:
1. Confirm the supported VS Code Remote Development connection mechanism.
2. Prepare the Workspace-wide general development environment.
3. Add VS Code Server/remote prerequisites to the appropriate environment.
4. Generate or manage Dev Container metadata if that is the selected mechanism.
5. Ensure the remote extension host runs in the project Runtime container.
6. Ensure project Workspace mounts use stable paths.
7. Implement `ravi code` opening behavior for Workspace and project contexts.
8. Add Runtime-aware extension recommendations.
9. Add connection diagnostics and recovery behavior.
10. Document the one-window/one-remote-environment limitation.
11. Add a convenient project switching workflow.

Acceptance criteria:
- `ravi code` opens the Workspace in VS Code.
- `ravi code <project>` opens the project in its own Runtime environment.
- Terminal, language server, debugger, and build tools execute in the project environment.
- The source path is consistent between host Workspace and remote container.
- A failed remote connection does not damage the project or its container data.

### Phase 8 — Project removal and resource ownership

**Purpose:** Implement safe cleanup and explicit complete deletion.

Tasks:
1. Define ownership metadata for project images, containers, and volumes.
2. Implement default `ravi remove <project>` behavior.
3. Preserve Workspace and project manifests on default removal.
4. Implement `--force` for execution-environment removal.
5. Implement `--clean` for complete project deletion.
6. Implement `--clean --force` for non-interactive complete deletion.
7. Ensure shared Runtime images are never deleted as part of project cleanup.
8. Ensure shared service containers and volumes are never deleted.
9. Ensure only project-owned volumes are eligible for clean deletion.
10. Provide a destructive-operation summary and confirmation for `--clean`.
11. Refresh application registration and CLI links after deletion.
12. Add tests for partial failures and resource ownership ambiguity.

Acceptance criteria:

| Command | Required result |
|---|---|
| `ravi remove project` | Remove execution environment; preserve Workspace and registration. |
| `ravi remove project --force` | Force execution-environment removal; preserve Workspace. |
| `ravi remove project --clean` | Ask confirmation, then remove project and project-owned resources. |
| `ravi remove project --clean --force` | Remove the complete project without interactive confirmation. |

No project cleanup operation may delete shared Runtime or service data.

### Phase 9 — Developer experience and AI tooling

**Purpose:** Make the environment convenient for real development workflows.

Tasks:
1. Add Runtime templates for additional languages.
2. Add extension recommendations for supported language Runtimes.
3. Document installation of AI coding extensions such as Continue, Cline, and Roo Code.
4. Integrate Ollama endpoint discovery into project environments.
5. Define Chromium/browser automation integration.
6. Add Playwright support and clarify whether it uses a managed browser service or a project-local browser.
7. Add optional templates for databases, caches, queues, and object storage.
8. Add project templates and starter layouts.
9. Improve `ravi status` to show Runtime and service resolution.
10. Improve logs and diagnostics for environment preparation.

Acceptance criteria:
- A developer can create a project and use its Runtime without manually managing Docker.
- AI coding extensions can connect to the configured local AI service using resolved connection information.
- Browser automation can use the configured Chromium/Playwright integration.
- Additional services can be added primarily through manifests.

### Phase 10 — Documentation, regression, and release

**Purpose:** Stabilize the feature and make it maintainable.

Tasks:
1. Document all manifest schemas.
2. Document the full project lifecycle.
3. Document Runtime authoring and registration.
4. Document service manifest authoring.
5. Document Workspace storage and recovery.
6. Document VS Code connection behavior.
7. Document remove/clean/force semantics.
8. Add automated tests for parser, validation, discovery, lifecycle, and cleanup.
9. Add integration tests for representative Runtime and service combinations.
10. Test OS upgrades and Docker Data preservation.
11. Test failure recovery.
12. Verify that existing applications remain compatible.
13. Publish a release checklist and migration notes.

Acceptance criteria:
- All documented commands match actual behavior.
- Existing applications pass regression tests.
- Project source survives OS upgrades and environment rebuilds.
- Clean removal deletes only project-owned resources.
- The feature can be reproduced from a clean build.

---

## 15. Detailed Lifecycle Workflows

### 15.1 New project

```text
User
 |
 | ravi code demo
 v
CLI command dispatcher
 |
 v
Workspace readiness check
 |
 v
Project lookup
 |
 +-- Not found
 |     |
 |     v
 |  Create project directory
 |     |
 |     v
 |  Generate app.json + project.json
 |     |
 |     v
 |  Validate and register project
 |
 v
Resolve Runtime (if declared)
 |
 v
Resolve requested services
 |
 v
Prepare project environment when possible
 |
 v
Open VS Code
```

If the project has no Runtime yet, it can still be registered and opened for editing. Runtime selection can be deferred until execution is requested or until the user chooses a development template.

### 15.2 Existing project

```text
ravi code existing-project
          |
          v
   Resolve project bundle
          |
          v
   Validate manifests
          |
          v
   Read project.json
          |
          v
   Resolve declared Runtime
          |
          v
   Resolve requested services
          |
          v
   Prepare/start environment
          |
          v
   Open VS Code remote window
```

### 15.3 Start project

```text
ravi start project
        |
        v
Validate project manifests
        |
        v
Resolve Runtime base image
        |
        v
Resolve service requirements
        |
        v
Build/prepare project image if needed
        |
        v
Resolve Workspace mount and providers
        |
        v
Application Manager creates/starts container
        |
        v
Project environment ready
```

### 15.4 Default remove

```text
ravi remove project
        |
        v
Resolve project and owned container
        |
        v
Stop container if required
        |
        v
Remove execution container
        |
        v
Preserve project image unless policy says it is transient
        |
        v
Preserve Workspace and manifests
        |
        v
Project remains registered
```

### 15.5 Complete remove

```text
ravi remove project --clean
        |
        v
Show destructive summary
        |
        v
Require confirmation
        |
        v
Stop/remove project container
        |
        v
Remove project-owned image/resources
        |
        v
Remove project Workspace directory
        |
        v
Remove project registration
        |
        v
Refresh application links
```

With `--clean --force`, the confirmation step is skipped and forced execution-environment removal is allowed.

---

## 16. State and Resource Ownership Model

### 16.1 Resource categories

| Resource | Owner | Default `remove` | `remove --clean` |
|---|---|---|---|
| Project source files | Project | Preserve | Delete |
| `project.json` | Project | Preserve | Delete |
| Project `app.json` | Project | Preserve | Delete |
| Project container | Project | Remove | Remove |
| Project-specific image | Project, if exclusively owned | Policy-dependent; may preserve for faster restart | Remove |
| Runtime base image | Runtime/Application | Preserve | Preserve |
| Shared service container | Service application | Preserve | Preserve |
| Shared service volume | Service application | Preserve | Preserve |
| Project-owned volume | Project | Preserve unless explicitly transient | Remove |
| Shared Docker network | System/Application Manager | Preserve | Preserve |
| Generated editor metadata | Project or generated environment | Preserve or regenerate | Remove if project-owned |

The exact default treatment of project images and project-owned volumes must be finalized during implementation. The invariant is that ordinary removal never deletes source files and clean removal never deletes shared resources.

### 16.2 Ownership metadata

The implementation should track resource ownership explicitly.

Possible approaches:
- Docker labels such as `ravios.project=<project-id>`.
- A generated resource manifest stored with the project.
- Existing Application Manager metadata extended with owner identifiers.

Labels are useful for identifying containers and images, but they must be validated before destructive cleanup.

Do not delete resources merely because their names happen to contain a project name.

### 16.3 Idempotency

Lifecycle operations should be safe to repeat where practical:

- `start` on an already running project should report or reuse the running environment.
- `stop` on an already stopped project should succeed or report a clear no-op.
- `remove` on an already removed container should not delete Workspace.
- `refresh` should not duplicate project registration.
- failed builds should leave the source Workspace intact.

---

## 17. Error Handling and Recovery

The system should provide actionable errors for at least these cases:

| Failure | Expected behavior |
|---|---|
| Docker Data not mounted | Refuse Workspace operations; do not fall back to RootFS. |
| Workspace symlink invalid | Report and offer a safe repair path. |
| Invalid `app.json` | Do not register/start the project. |
| Invalid `project.json` | Do not prepare the project environment. |
| Runtime not found | Report missing Runtime and available registered alternatives where practical. |
| Runtime image missing | Attempt the documented import/pull/build path or report how to install it. |
| Service manifest invalid | Report provider and manifest validation error. |
| Requested service missing | Report the unresolved service name. |
| Requested service stopped | Report unavailable state and apply the documented service policy. |
| Image build failure | Preserve source and project manifests. |
| Container creation failure | Preserve Workspace and report Docker error. |
| VS Code unavailable | Preserve environment and report editor integration issue. |
| Clean deletion partially fails | Report each resource removed and each resource retained; never claim full deletion if incomplete. |

For destructive operations, partial failure must be visible. The system must not report success if project files or owned resources remain unexpectedly.

---

## 18. Compatibility Requirements

The new architecture must preserve current RaviOS behavior.

In particular:

1. Existing ordinary app manifests must remain valid.
2. Existing `ravi list`, `status`, `start`, `stop`, `restart`, `logs`, and `remove` behavior must remain compatible.
3. Existing app CLI shortcuts must continue to work.
4. The generic unknown-command application fallback must remain, with `code` registered explicitly before it.
5. Existing `ravi import` and `ravi refresh` behavior must remain compatible.
6. Existing Config Files Manager behavior must remain compatible.
7. Existing shared network reference behavior must remain compatible.
8. Existing volume/resource providers must remain compatible.
9. Existing Ollama, Chromium, WebUI, and other application bundles must continue to work.
10. No current app should be forced into the new project Runtime architecture.
11. The new Workspace must use persistent Docker Data and must not change existing Docker Data selection behavior.
12. The project implementation must not require changing Chromium's current sandbox or launch behavior.

---

## 19. Testing Strategy

### 19.1 Unit-level tests

Test:
- project-name validation,
- manifest parsing,
- schema validation,
- service manifest parsing,
- Runtime manifest parsing,
- service resolution,
- resource ownership checks,
- CLI flag parsing,
- generated manifest correctness.

### 19.2 Application Manager tests

Test:
- project discovery,
- listing a project without an image,
- status for registered/built/running projects,
- project start and stop,
- image build failure,
- container recreation,
- CLI link registration,
- refresh behavior,
- compatibility with ordinary apps.

### 19.3 Workspace tests

Test:
- Docker Data mounted,
- Docker Data missing,
- Workspace already exists,
- Workspace symlink missing,
- Workspace symlink points to wrong path,
- permissions and ownership,
- persistence across simulated OS replacement,
- no RootFS fallback.

### 19.4 Integration tests

At minimum, test these combinations:

1. Python project with no requested services.
2. Python project with Ollama.
3. Node.js project with PostgreSQL.
4. Project requesting an unavailable service.
5. Project using a custom Dockerfile.
6. Project using generated environment configuration.
7. Two projects sharing one Runtime base but using different dependencies.
8. Two projects accessing the same shared service.

### 19.5 Removal tests

Test all four commands:

```sh
ravi remove demo
ravi remove demo --force
ravi remove demo --clean
ravi remove demo --clean --force
```

Verify:
- source preservation for default remove,
- source preservation for force-only remove,
- confirmation for clean,
- no confirmation for clean+force,
- project-owned resource cleanup,
- shared Runtime preservation,
- shared service and volume preservation,
- accurate reporting on partial failure.

### 19.6 Regression tests

Run the existing Application Manager test suite and smoke tests for:
- Ollama,
- Chromium,
- WebUI,
- other currently bundled applications,
- import/refresh,
- config lifecycle,
- Docker Data readiness.

---

## 20. Operational and UX Examples

### Create/open a project

```sh
ravi code my-python-project
```

If it does not exist, RaviOS creates and registers it. If it exists, RaviOS opens it without overwriting its files.

### Open all projects

```sh
ravi code
```

Opens `/workspace`.

### Inspect projects and applications

```sh
ravi list
ravi status my-python-project
```

### Start and operate a project

```sh
ravi start my-python-project
ravi logs my-python-project
ravi stop my-python-project
ravi restart my-python-project
```

### Remove only the execution environment

```sh
ravi remove my-python-project
```

The project source and manifests remain available. The project can be started again later.

### Force-remove the execution environment

```sh
ravi remove my-python-project --force
```

The execution environment is forcibly removed as needed, but the Workspace is preserved.

### Completely delete a project

```sh
ravi remove my-python-project --clean
```

RaviOS displays what will be deleted and asks for confirmation.

### Completely delete without interactive confirmation

```sh
ravi remove my-python-project --clean --force
```

This is the explicit non-interactive destructive operation.

---

## 21. Decisions Already Agreed

The following decisions are considered established design decisions for this project:

1. The user-facing development command is `ravi code`, not a separate `ravi dev` command family.
2. `ravi code` opens the entire Workspace.
3. `ravi code <project-name>` opens an existing project or creates it if it does not exist.
4. A project is a first-class Application from creation, even before an image exists.
5. `app.json` and `project.json` are sufficient for initial project registration.
6. Project source files and project execution images/containers are separate resources.
7. Project removal must preserve source files by default.
8. Complete project deletion is explicit through `--clean`.
9. `--force` controls forced execution/removal behavior; by itself it must not delete Workspace data.
10. `--clean --force` performs complete non-interactive deletion.
11. Projects use the existing Application Manager lifecycle commands.
12. No parallel Project Manager or Docker lifecycle manager should be created.
13. The existing Application Manager remains the foundation.
14. Runtime base images are reusable across projects.
15. Project-specific dependencies belong to project-specific environments.
16. VS Code Client + Remote Development is the primary editor architecture.
17. The remote extension host should execute inside the relevant project Runtime container.
18. One VS Code window connects to one remote environment at a time.
19. A Workspace-wide general environment is distinct from project-specific Runtime environments.
20. A generic RaviOS Integration Layer is required for service discovery and connection configuration.
21. Service definitions are independent manifests (`service.json`) associated with application bundles.
22. Projects request service names dynamically; the project schema must not hardcode a fixed service list.
23. Requesting a service means requesting access to its existing service instance by default, not launching a duplicate.
24. The Integration Layer is primarily a discovery/configuration abstraction, not an elaborate security gateway.
25. The initial scope should not impose unnecessary local-user security restrictions.
26. Existing Ollama, Chromium, WebUI, and other application behavior must remain compatible.
27. The Workspace must live on persistent Docker Data, not RootFS.
28. Workspace initialization must happen only after Docker Data is mounted and verified.

---

## 22. Implementation Decisions and Adopted Defaults

This section closes the architectural questions raised during design. The decisions below are the defaults implementation must follow. They are not placeholders. If repository inspection proves that a decision is incompatible with the current implementation, document the evidence and update this section before changing behavior.

### 22.1 Project Application manifest

**Decision:** A project is represented by the existing Application Manager manifest with `type: "project"`. Its `app.json` references `.ravios/project.json` through a `project_manifest` field and identifies its canonical Workspace path. The Application Manager validator must explicitly support these fields. A project manifest is valid before an image or container exists.

**Why:** This keeps one application registry and enables project-aware behavior without introducing a parallel Project Manager.

### 22.2 Canonical `project.json` location

**Decision:** The only canonical path is:

```text
<project-root>/.ravios/project.json
```

Do not maintain a duplicate at the project root. `app.json` points to this relative path.

**Why:** A single source of truth prevents duplicated manifests from drifting and keeps RaviOS metadata grouped under `.ravios/`.

### 22.3 Project image build strategy

**Decision:** Use this precedence:

1. If a user-authored `Dockerfile` exists in the project root, use it.
2. Otherwise, generate a Dockerfile/build definition from the selected Runtime and project dependency files.
3. Never overwrite user-authored build files.
4. Clearly mark generated files and regenerate them only when they are known to be RaviOS-generated.
5. Default build context is the project root.
6. Tag and label the resulting image as owned by that project.

**Why:** Beginners get a convenient default, while advanced users retain full Docker control. Runtime base images remain reusable and project dependencies remain project-specific.

### 22.4 VS Code remote mechanism

**Decision:** Use the official VS Code Dev Containers workflow as the initial remote connection mechanism.

- Generate `.devcontainer/devcontainer.json` only when no user-owned Dev Container configuration exists.
- Mark generated configuration so RaviOS can safely recognize and refresh it.
- Never silently overwrite a user-authored configuration.
- `project.json` is authoritative for Runtime selection, service resolution, and Workspace mapping.
- User-owned Dev Container settings may customize editor behavior. Conflicts with RaviOS-managed Runtime, mount, or service settings must be detected and reported.
- Verify the exact VS Code CLI and Dev Containers invocation supported by the installed VS Code distribution during Phase 0.

**Why:** Dev Containers is a standard, maintainable way to run the remote extension host inside the actual project environment. It avoids implementing a custom remote protocol.

### 22.5 Workspace-wide environment

**Decision:** Provide a dedicated, lightweight, long-running Workspace development application/container. It mounts `/workspace`, contains VS Code Server prerequisites and general editing tools, and is managed as an ordinary RaviOS Application. It is not a substitute for project-specific Runtime containers.

`ravi code` opens `/workspace` through this environment. A project-specific VS Code window attaches to that project's Runtime environment.

**Why:** Users can browse and edit projects before choosing a Runtime, without creating one oversized image containing every language toolchain.

### 22.6 Default image and volume behavior for `ravi remove`

**Decision:** Default removal removes the project execution container but retains reusable project resources.

| Resource | `ravi remove <project>` | `ravi remove <project> --clean` |
|---|---|---|
| Project container | Remove | Remove |
| Project image | Preserve | Remove if project-owned |
| Project named volumes | Preserve | Remove if project-owned |
| Runtime base image | Preserve | Preserve |
| Shared service containers/volumes | Preserve | Preserve |
| Workspace, source, and manifests | Preserve | Remove |

`--force` changes execution/confirmation behavior, not deletion scope. `--clean` expands deletion to project-owned resources and Workspace data.

**Why:** Default removal is reversible and useful for environment cleanup. Complete deletion remains explicit.

### 22.7 Resource ownership

**Decision:** Track ownership with Docker labels and a project resource record. At minimum, project-created resources should carry labels equivalent to:

```text
ravios.managed=true
ravios.resource_type=project
ravios.project_id=<stable-project-id>
ravios.project_name=<project-name>
```

Apply equivalent ownership metadata to project images and named volumes where supported. The project resource record lists generated resource names and types.

Cleanup must verify ownership. A resource name containing the project name is not sufficient evidence. If ownership is uncertain, retain the resource and report it.

**Why:** This prevents project cleanup from deleting shared Runtime images, shared service data, or unrelated Docker resources.

### 22.8 Requested service unavailable

**Decision:** In version 1, project service requests resolve existing registered services; they do not automatically start providers. If a requested service is missing, stopped, unhealthy, or has no resolvable endpoint, preparation/start fails with a diagnostic identifying the service and provider. The user starts the provider through the existing Application Manager command and retries.

Do not silently create duplicate stateful service instances.

**Why:** Service lifecycle remains owned by the provider application, avoiding accidental duplicate databases, queues, and other stateful services. Automatic provider startup can be a later explicit opt-in feature.

### 22.9 Service credentials and secrets

**Decision:** Never store actual passwords, API keys, or secret values in `project.json` or `service.json`.

Service manifests may declare required variable names and credential references. Actual values are supplied through the existing Config Files Manager or a dedicated host-side configuration resource and injected when preparing/running the consumer environment. Secret values must not appear in `ravi status`, diagnostics, or logs.

Reuse existing configuration facilities; do not introduce a large secrets-management subsystem in this project phase.

**Why:** Manifests remain safe to inspect, version, and share, while the implementation stays aligned with the current local-first scope.

### 22.10 Chromium and browser automation

**Decision:** Do not change the existing interactive Chromium application's launch behavior as part of this work.

Treat desktop Chromium and an automation browser endpoint as different service roles. Do not publish a remote automation endpoint unless the provider actually exposes and maintains one. Add browser automation through a dedicated Playwright-compatible service/container or another explicitly configured automation endpoint. A Chromium `service.json` may advertise that endpoint only after it exists and has been tested. Project-local Playwright installation remains supported.

**Why:** The current desktop Chromium application does not automatically provide a stable remote automation API. This avoids destabilizing it or advertising a nonexistent endpoint.

### 22.11 Initial Runtime order and versions

**Decision:** Implement Python first and Node.js second.

- First Runtime: Python 3.13, subject to image/package compatibility verification.
- Second Runtime: Node.js 22, after the Python path is stable.
- Pin exact image tags or digests in the finalized Runtime bundles.
- Do not claim support for other languages until their Runtime definitions, images, and tests exist.

**Why:** One well-tested Runtime validates the architecture before the maintenance cost of multiple toolchains is introduced.

### 22.12 New project with no Runtime

**Decision:** Runtime selection is not required for project creation or editing.

`ravi code <new-project>` creates and registers the project. If no Runtime is declared, open it in the general Workspace environment; do not silently assign a language Runtime. When the user requests `ravi start <project>` or another Runtime-dependent operation, report that a Runtime is required and provide the supported configuration/selection path. If a Runtime is already declared, prepare it automatically without asking again.

**Why:** A project may start as an empty folder, documentation project, or multi-language project. Registration and editing must not be blocked by an early language decision.

### 22.13 Version 1 service request schema

**Decision:** Version 1 uses a boolean map:

```json
{
  "services": {
    "ollama": true,
    "postgres": false
  }
}
```

Version the schema so a later revision can accept objects with endpoint overrides or service-specific options. Do not implement speculative override complexity before there is a concrete use case.

**Why:** Boolean requests are simple and sufficient for initial service discovery.

### 22.14 Confirmation flags

**Decision:** Do not add a separate `--yes` flag in the initial implementation.

- `--clean` requires interactive confirmation in an interactive terminal.
- `--clean --force` is the explicit non-interactive destructive operation.
- `--force` without `--clean` force-removes the execution environment but preserves Workspace.
- In a non-interactive context, `--clean` without `--force` fails safely and explains the required command.

**Why:** This avoids redundant flags and keeps destructive intent explicit.

### 22.15 How to handle a necessary decision change

If repository inspection or a prototype proves that a default cannot be implemented safely or compatibly:

1. Record the concrete incompatibility and evidence.
2. Propose the smallest compatible adjustment.
3. Update this section and the relevant phase checklist.
4. Add or update tests for the changed behavior.

Do not silently leave an architectural question unresolved or implement a different behavior without recording it.

---

## 23. Preparation and Execution Checklists

These checklists are the working progress tracker. Keep them in the project documentation and commit updates as work is completed. Check an item only when evidence exists, such as a test result, successful build, reviewed implementation, or documented manual verification.

### 23.1 Project preparation

- [ ] Confirm target branch and create a dedicated feature branch.
- [ ] Record current RaviOS commit and working-tree state.
- [ ] Review the current Application Manager implementation and documentation.
- [ ] Identify the `ravi` dispatcher and generic application fallback.
- [ ] Identify manifest parsing and validation entry points.
- [ ] Identify application discovery and registration paths.
- [ ] Identify Docker network and resource-provider interfaces.
- [ ] Identify Config Files Manager integration points.
- [ ] Identify Docker Data mount and boot initialization ordering.
- [ ] Record existing Application Manager test commands and baseline results.
- [ ] Record smoke-test results for existing managed applications.
- [ ] Confirm the persistent Docker Data path on the target OS.
- [ ] Confirm how VS Code is installed and launched in the target desktop environment.
- [ ] Verify the supported VS Code Dev Containers workflow and required extension/CLI.
- [ ] Approve the manifest schemas and examples in this document.
- [ ] Create a compatibility checklist for Ollama, Chromium, WebUI, and other existing apps.

### 23.2 Phase 1 — Persistent Workspace

- [ ] Define canonical Workspace path under Docker Data.
- [ ] Implement initialization after Docker Data mount verification.
- [ ] Create the persistent Workspace directory.
- [ ] Create or validate the `/workspace` symlink.
- [ ] Create Workspace metadata directory and initial metadata file.
- [ ] Define and apply ownership and permissions.
- [ ] Add a CLI-callable Workspace readiness check.
- [ ] Fail safely when Docker Data is not mounted.
- [ ] Verify that no fallback writes to RootFS occur.
- [ ] Test persistence across a simulated RootFS replacement/rebuild.
- [ ] Document Workspace recovery and diagnostics.

### 23.3 Phase 2 — Project manifests and registration

- [ ] Finalize project `app.json` schema.
- [ ] Finalize `project.json` schema version 1.
- [ ] Implement project manifest parsing and validation.
- [ ] Implement project-name and Docker-resource-name validation.
- [ ] Extend Application Manager discovery to recognize project bundles.
- [ ] Allow project registration without an image.
- [ ] Add project state reporting to `ravi list` and `ravi status`.
- [ ] Ensure `ravi refresh` recognizes valid project bundles.
- [ ] Ensure arbitrary Workspace folders are not automatically registered as projects.
- [ ] Add invalid/missing manifest tests.
- [ ] Verify ordinary application manifests remain compatible.

### 23.4 Phase 3 — Unified `ravi code`

- [ ] Add `code` as an explicit built-in before generic application fallback.
- [ ] Implement `ravi code` to open the full `/workspace`.
- [ ] Implement existing-project lookup.
- [ ] Implement safe creation of a new project directory.
- [ ] Generate initial `app.json`.
- [ ] Generate initial `.ravios/project.json`.
- [ ] Generate minimal README and starter structure.
- [ ] Register the project through Application Manager.
- [ ] Ensure repeated `ravi code <name>` does not overwrite existing files.
- [ ] Open a project without Runtime in the general Workspace environment.
- [ ] Add help text and error handling.
- [ ] Test that application CLI fallback behavior is unchanged.

### 23.5 Phase 4 — Runtime registry

- [ ] Finalize `runtime.json` schema version 1.
- [ ] Define Runtime bundle directory conventions.
- [ ] Implement Runtime manifest validation.
- [ ] Implement Runtime discovery through Application Manager.
- [ ] Define Runtime image naming and version pinning.
- [ ] Build and register the first Python 3.13 Runtime.
- [ ] Verify Python interpreter and package manager.
- [ ] Verify VS Code Server prerequisites in the Runtime.
- [ ] Implement Runtime status and missing-image diagnostics.
- [ ] Verify multiple projects can reference the same Runtime base image.
- [ ] Add Node.js 22 after the first Runtime path is stable.

### 23.6 Phase 5 — Project execution environment

- [ ] Finalize default project image build workflow.
- [ ] Implement user-Dockerfile detection and precedence.
- [ ] Implement safe generated Dockerfile behavior when no user Dockerfile exists.
- [ ] Ensure generated files are marked and never overwrite user-owned files.
- [ ] Implement project image naming, labels, and ownership metadata.
- [ ] Implement project dependency installation from native dependency files.
- [ ] Implement stable Workspace bind mounting.
- [ ] Route container creation/start through existing Application Manager.
- [ ] Route stop/restart/status/logs through existing lifecycle code.
- [ ] Ensure project dependencies are isolated between projects.
- [ ] Test image rebuild without source loss.
- [ ] Test container recreation without source loss.
- [ ] Test build and startup failure recovery.

### 23.7 Phase 6 — Integration Layer

- [ ] Finalize `service.json` schema version 1.
- [ ] Implement service manifest validation.
- [ ] Discover service manifests from registered application bundles.
- [ ] Resolve provider identity and runtime state.
- [ ] Resolve HTTP and TCP endpoints.
- [ ] Define Unix socket/mount representation where required.
- [ ] Resolve service environment variables for a consumer project.
- [ ] Reuse existing Docker network configuration.
- [ ] Implement boolean service requests in `project.json`.
- [ ] Fail clearly when a requested service is missing or unavailable.
- [ ] Ensure requesting a service does not create a duplicate provider.
- [ ] Implement secret/configuration references without storing secret values in manifests.
- [ ] Add `service.json` to Ollama and verify project connectivity.
- [ ] Add a PostgreSQL service definition and integration test.
- [ ] Document service-authoring process.
- [ ] Keep Chromium automation integration out until a real supported endpoint exists.

### 23.8 Phase 7 — VS Code Remote Development

- [ ] Verify VS Code Dev Containers support in the target distribution.
- [ ] Define the Workspace-wide development application/container.
- [ ] Build the lightweight Workspace development image.
- [ ] Verify the Workspace container mounts `/workspace`.
- [ ] Verify VS Code Server starts in the Workspace environment.
- [ ] Generate Dev Container configuration when absent.
- [ ] Mark generated configuration and preserve user-owned configuration.
- [ ] Validate conflicts between project manifest and user Dev Container configuration.
- [ ] Verify remote extension host runs inside the project Runtime.
- [ ] Verify terminal, language server, debugger, and build tools use the project Runtime.
- [ ] Implement `ravi code <project>` remote opening.
- [ ] Implement `ravi code` Workspace-wide opening.
- [ ] Test connection recovery and unavailable VS Code behavior.
- [ ] Document the one-window/one-remote-environment model.

### 23.9 Phase 8 — Removal and cleanup

- [ ] Define stable project IDs.
- [ ] Add ownership labels to project containers.
- [ ] Add ownership labels to project images.
- [ ] Add ownership labels/records for project named volumes.
- [ ] Implement default `ravi remove <project>` preserving Workspace.
- [ ] Implement `--force` without expanding deletion scope.
- [ ] Implement `--clean` with destructive summary and confirmation.
- [ ] Implement `--clean --force` as non-interactive complete deletion.
- [ ] Make non-interactive `--clean` without `--force` fail safely.
- [ ] Remove only resources whose ownership is verified.
- [ ] Preserve Runtime base images.
- [ ] Preserve shared service containers and volumes.
- [ ] Remove project registration and CLI links after successful clean deletion.
- [ ] Report partial cleanup failures accurately.
- [ ] Test all four removal command combinations.

### 23.10 Phase 9 — Developer experience and AI tools

- [ ] Add Python project template.
- [ ] Add Node.js project template after Runtime support is stable.
- [ ] Document language extension recommendations.
- [ ] Document Continue setup with local Ollama.
- [ ] Document Cline setup with local Ollama.
- [ ] Document Roo Code setup with local Ollama.
- [ ] Verify service endpoint injection into an AI-enabled project.
- [ ] Define a dedicated Playwright/browser automation service.
- [ ] Test Playwright connectivity from a project Runtime.
- [ ] Add optional database/cache/queue templates after service manifests are validated.
- [ ] Add Runtime/service information to project status output.

### 23.11 Phase 10 — Regression and release

- [ ] Run unit tests for new manifest parsers and validators.
- [ ] Run Application Manager lifecycle regression tests.
- [ ] Run Workspace persistence and missing-Docker-Data tests.
- [ ] Run project creation and repeat-open tests.
- [ ] Run Runtime isolation tests across two projects.
- [ ] Run service discovery and unavailable-service tests.
- [ ] Run VS Code Remote Development end-to-end tests.
- [ ] Run all removal and ownership tests.
- [ ] Smoke-test Ollama.
- [ ] Smoke-test Chromium without changing its existing launch behavior.
- [ ] Smoke-test WebUI.
- [ ] Test `ravi import` and `ravi refresh`.
- [ ] Test Config Files Manager lifecycle behavior.
- [ ] Test upgrade/rebuild while preserving Docker Data.
- [ ] Update user and developer documentation.
- [ ] Update architecture diagrams and manifest examples.
- [ ] Record final test results and known limitations.
- [ ] Tag the completed milestone.

### 23.12 Overall progress summary

Update this table as implementation progresses:

| Phase | Deliverable | Status |
|---|---|---|
| 0 | Repository audit and compatibility baseline | Not started |
| 1 | Persistent Workspace | Not started |
| 2 | Project manifests and first-class registration | Not started |
| 3 | Unified `ravi code` and project creation | Not started |
| 4 | Runtime registry and first Runtime | Not started |
| 5 | Project image/container lifecycle | Not started |
| 6 | Generic Integration Layer | Not started |
| 7 | VS Code Remote Development | Not started |
| 8 | Ownership-aware remove/clean/force | Not started |
| 9 | Developer experience and AI tooling | Not started |
| 10 | Regression, documentation, and release | Not started |

Use only these status values: `Not started`, `In progress`, `Blocked`, and `Complete`. A phase becomes `Complete` only when its acceptance criteria and relevant checklist items are satisfied.

---

## 24. Recommended Implementation Order (v3 — authoritative)

The following sequence is authoritative for implementation. It incorporates the approved Host VS Code Client and Offline-First requirements. The older phase numbering above is retained as historical planning context; use this sequence when deciding what to implement next.

1. **Phase 0 — Repository audit and compatibility baseline.** Inspect the current Application Manager, Docker Data, Buildroot external tree, desktop session, existing app manifests, and test harness. Verify VS Code Remote/Dev Containers behavior and licensing/distribution assumptions before committing to an implementation mechanism.
2. **Phase 1 — Persistent Workspace and editor-state storage.** Establish Docker-Data-backed Workspace and VS Code user-data/client-extension directories with safe mount readiness checks.
3. **Phase 2 — Native VS Code Client package.** Add the official Client to RootFS as a Buildroot external package; validate dependencies, Wayland/Niri launch, CLI wrapper, desktop entry, and persistent user data. Do not add project Docker behavior yet.
4. **Phase 3 — Project manifest model and first-class registration.** Define and validate `app.json` and `project.json`; discover projects through the existing Application Manager before any image exists.
5. **Phase 4 — Unified `ravi code` and project creation.** Add explicit command dispatch before generic app CLI fallback; create safe starter files and open the project or Workspace in the native Client.
6. **Phase 5 — Runtime definitions and general Workspace environment.** Define Runtime metadata, reusable base images, and a general-purpose Workspace environment. Start with Python; add Node.js after the first Runtime is stable.
7. **Phase 6 — Project image/container lifecycle.** Build or use project Dockerfiles, create isolated project containers, and manage them only through Application Manager lifecycle code.
8. **Phase 7 — Generic Integration Layer.** Implement service manifests, discovery, endpoint resolution, health/readiness checks, and project environment injection. Keep providers independent of project schema.
9. **Phase 8 — Remote Development and offline preparation.** Validate and implement matching VS Code Server bootstrap/transfer, Remote Extension Host, per-project remote extensions/settings, Dev Containers behavior, and network-disabled attach/start. Implement the preparation command only after its exact semantics are proven.
10. **Phase 9 — Ownership-aware removal.** Implement default remove, `--force`, `--clean`, and `--clean --force` with Docker labels and resource records. Never delete uncertain or shared resources.
11. **Phase 10 — AI tooling and additional Runtime/service templates.** Add local Ollama integrations, Continue/Cline/Roo Code guidance, Playwright-compatible automation, and additional services.
12. **Phase 11 — Regression, documentation, and release.** Run full regression, offline acceptance, upgrade/persistence checks, document final behavior, and tag the milestone.

Do not skip the compatibility experiments in Phase 0. In particular, do not claim offline support until a clean, network-disabled test proves that the matching VS Code Server and Remote extensions can be installed/used in the target container.

## 25. Definition of Done

The development-environment feature can be considered complete when all of the following are true:

- [ ] `/workspace` is persistent and backed by Docker Data.
- [ ] Workspace initialization is correctly ordered after Docker Data readiness.
- [ ] `ravi code` opens the complete Workspace.
- [ ] `ravi code <project>` creates or opens a project without overwriting existing files.
- [ ] Projects are registered and listed before an image exists.
- [ ] `app.json`, `project.json`, `runtime.json`, and `service.json` have documented schemas.
- [ ] Runtime bases are reusable.
- [ ] Project dependencies are isolated.
- [ ] Project images and containers are managed through the existing Application Manager.
- [ ] Requested services are resolved from service manifests.
- [ ] New services can be integrated without changing a hardcoded project service enum.
- [ ] VS Code Client is installed natively in RootFS and runs in the host desktop session.
- [ ] Each project has an isolated Remote Extension Host and project-specific remote extensions/settings.
- [ ] The matching VS Code Server is staged/installed through a tested mechanism; no unverified assumption about Client cache reuse remains.
- [ ] VS Code Remote Development uses the project's actual Runtime environment.
- [ ] A prepared project starts, opens, edits, debugs, and runs with networking disabled.
- [ ] Offline readiness is explicitly reported and missing cached dependencies are diagnosed.
- [ ] Workspace-wide editing and project-specific editing both work.
- [ ] `ravi remove` preserves Workspace by default.
- [ ] `ravi remove --force` does not delete Workspace.
- [ ] `ravi remove --clean` deletes only the selected project's owned resources after confirmation.
- [ ] `ravi remove --clean --force` performs complete non-interactive project deletion.
- [ ] Shared Runtime images and shared service data are preserved during project cleanup.
- [ ] Existing RaviOS applications and Application Manager workflows pass regression tests.
- [ ] Documentation and operational examples match the implemented behavior.

---

## 26. Final Architectural Direction

RaviOS should provide a unified development experience without turning the operating system into one enormous development container.

The intended model is:

- **One persistent Workspace** for all user projects.
- **One unified `ravi code` command** for entering the development workflow.
- **One Application Manager** for application and project lifecycle operations.
- **Reusable Runtime base images** for language/toolchain foundations.
- **Project-specific execution environments** for dependency isolation.
- **Independent service manifests** for generic OS service discovery.
- **One Integration Layer** for resolving service connections.
- **VS Code Remote Development** for editing inside the correct environment.
- **Explicit cleanup semantics** that preserve source by default and delete it only when the user requests `--clean`.

This architecture keeps the system modular and extensible while preserving the existing RaviOS application model. It allows new languages, tools, services, and editor integrations to be added incrementally without redesigning the core Application Manager or changing the user's primary workflow.
