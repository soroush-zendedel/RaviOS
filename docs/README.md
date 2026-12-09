# RaviOS documentation

This directory is the navigation point for RaviOS's current architecture, operations, development process and historical records.

## Start here

1. Read the repository [README](../README.md) for project orientation.
2. Read the root [AGENTS.md](../AGENTS.md) before making an agent-assisted change.
3. Read [Current project state](status/current-state.md) for the implementation and validation snapshot.
4. Open only the relevant subsystem guide and module README; do not read the entire documentation tree by default.

## Directory layout

```text
docs/
├── README.md
├── architecture/       # Current system architecture and contracts
├── decisions/          # Durable architecture decisions and rationale
├── development/
│   ├── agent-development-standard.md
│   ├── documentation-policy.md
│   ├── branch-workflow.md
│   ├── current-state-maintenance.md
│   ├── checklists/
│   ├── templates/
│   └── branches/       # Branch-local worklogs and meaningful commit records
├── getting-started/    # Host requirements and build instructions
├── milestones/         # Significant project stages and evidence
├── operations/         # Installation, storage and app operations
├── status/             # Current implementation and validation status
├── archive/            # Superseded designs, patch notes and historical notes
└── system-inventory.md # Generated from active Buildroot output
```

## Main guides

| Topic | Document |
|---|---|
| System design | [Architecture](architecture/system-architecture.md) |
| Build | [Building RaviOS](getting-started/building.md) |
| Installation/storage | [Installation and storage operations](operations/installation.md) |
| Application Bundles | [Application management](operations/application-management.md) |
| Contributor workflow | [Development workflow](development/workflow.md) |
| Branch and commit records | [Branch development records](development/branches/README.md) |
| Agent rules and low-token navigation | [Agent Development Standard](development/agent-development-standard.md) |
| Documentation requirements | [Documentation Policy](development/documentation-policy.md) |
| Branch and commit process | [Branch Development Workflow](development/branch-workflow.md) |
| Updating project status | [Current-state maintenance](development/current-state-maintenance.md) |
| Architecture decisions | [Decisions](decisions/README.md) |
| Current implementation snapshot | [Current state](status/current-state.md) |
| Build inventory | [System inventory](system-inventory.md) |

## Component documentation

Subsystems maintain focused READMEs next to their implementation. Examples include:
- [Buildroot external tree](../buildroot-external/README.md)
- [Host scripts](../scripts/README.md)
- [Docker components](../docker/README.md)
- [Application Bundles](../artifacts/ravios-apps/README.md)
- [Chromium Bundle](../artifacts/ravios-apps/chromium/README.md)
- [Ollama Bundle](../artifacts/ravios-apps/ollama/README.md)
- [Host developer tools](../tools/README.md)

Read the local `AGENTS.md` when present. Local instructions add scope-specific constraints; they do not replace the root rules.

## Documentation rules

1. Describe implemented behavior in the present tense; label proposals and future work explicitly.
2. Treat source code and active Buildroot configuration as the implementation authority.
3. Do not claim runtime validation from source inspection or a successful build alone.
4. Keep current project truth in central docs and development history in branch records.
5. Update the current-state page only when implementation or evidence state materially changes.
6. `system-inventory.md` is generated. Do not edit it manually.
7. Keep superseded proposals and historical patch notes under `archive/`; do not silently discard useful history.
8. Prefer canonical links over duplicated explanations.

<!-- RAVIOS_AGENT_PROTOCOL_LINK -->

## Agent development and patch delivery

- [RaviOS Agent Development Protocol](development/agent-protocol/README.md) — task intake, implementation rules, patch packaging, and integration review.
