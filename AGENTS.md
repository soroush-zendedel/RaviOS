# RaviOS Agent Rules

This file is the entry point for every coding agent working in RaviOS. Keep it short; detailed policies live under `docs/development/`.

## Mission

Make the smallest correct change that advances RaviOS while preserving its architecture, existing behavior and documented contracts. A change is not complete until its implementation, validation evidence and required documentation are delivered together.

## Read only what the task requires

1. Read this file.
2. Read `README.md` and `docs/README.md` for project orientation and navigation.
3. Read `docs/status/current-state.md` before changing behavior or describing project capabilities.
4. Read `docs/architecture/system-architecture.md` when touching boot, storage, Docker, desktop, networking or system boundaries.
5. Read `docs/development/agent-development-standard.md` and the relevant checklist for the task.
6. Read the nearest applicable `AGENTS.md` and module `README.md`.
7. Open only the specific source files and central documents relevant to the change.

Do not read the whole repository by default. Follow links selectively. If a source-of-truth file is unclear, search for the implementation before guessing.

## Non-negotiable rules

- Treat current source and active Buildroot configuration as implementation authority; documentation is not proof that code behaves as described.
- Preserve unrelated behavior. Do not replace large files or whole directories when a targeted change is sufficient.
- Never infer runtime, boot, hardware or security success from source inspection or a successful build.
- Report validation precisely: `not run`, `passed`, `failed`, or `not applicable`, with commands and relevant environment.
- Do not claim a test passed unless it was actually executed and its result observed.
- Do not silently change architecture, storage layout, boot flow, Docker security, app contracts or installer safety gates. Record the decision and update affected canonical docs.
- Treat physical-disk writes, partitioning, firmware changes and destructive Docker-volume operations as high risk. Prefer read-only inspection and loop/VM tests.
- Keep generated outputs generated. In particular, do not hand-edit `docs/system-inventory.md`.
- Do not add secrets, credentials, personal machine state, build output or large image archives to a source patch unless explicitly required.
- Keep documentation concise, factual, linked and scoped. Do not duplicate canonical instructions in multiple places.

## Documentation is part of the change

Before editing, classify documentation impact using `docs/development/documentation-policy.md`.

- Every meaningful branch has a branch record under `docs/development/branches/<branch-slug>/`.
- Every meaningful commit/change unit has a branch-local commit record. Trivial formatting-only or typo-only commits may be grouped in the branch worklog.
- Update the nearest module README when its purpose, interface, configuration, build/run process, dependencies, tests or limitations change.
- Update central architecture, operations, development or current-state docs only when their canonical subject changes.
- Record significant design choices in `docs/decisions/`.
- Use the templates in `docs/development/templates/` and the relevant checklists.

A branch record is development history, not the canonical description of current behavior. Do not use it as a substitute for updating central docs when behavior changes.

## Efficient implementation protocol

1. Identify the requested outcome, constraints and source-of-truth files.
2. Inspect the smallest relevant code and docs surface.
3. For a new branch, create the branch and its initial documentation scaffold with `scripts/development/create-branch.sh <branch-name>`; do not create the initial scaffold manually. For an existing branch, update its branch record and change record before substantial implementation.
4. Implement one coherent change at a time.
5. Run cheap, targeted checks first; then relevant integration checks.
6. Update docs and record exact evidence, limitations and unverified areas.
7. Review the final diff for scope, regressions, accidental files and broken links.
8. Deliver a patch artifact using `docs/development/agent-development-standard.md`.

## Required agent handoff

Prefer a ZIP patch deliverable. It must contain:
- a unified patch generated from the repository root with paths that apply using `patch -p1`;
- a `PATCH-README.md` stating the expected base revision/branch, scope, files, application instructions and validation status;
- the branch-local documentation and any central/module documentation changes inside the patch itself;
- a validation report listing exact commands, outcomes and anything not tested.

Do not claim that a patch applies cleanly unless `patch --dry-run -p1` was run against a clean copy of the stated base. If Git metadata is unavailable, state that the patch is based on the supplied source snapshot and identify that limitation.

## Completion gate

Do not mark work complete while any applicable item remains unresolved:
- implementation and documentation agree;
- relevant checks have actual recorded results;
- branch/commit records are updated;
- no unrelated changes are included;
- remaining risks and unverified behavior are explicit;
- patch archive and application instructions are available.

<!-- RAVIOS_AGENT_DELIVERY_PROTOCOL -->

## Agent task and delivery workflow

For assigned implementation tasks, follow [the RaviOS Agent Development Protocol](docs/development/agent-protocol/README.md). Agents must work on an isolated branch, record actual validation results, and deliver a standard ZIP using `scripts/development/create-patch.sh`. The integration maintainer must run `scripts/development/validate-patch.sh` and review the patch before applying it. Delivery validation does not replace code review or task-specific tests.
