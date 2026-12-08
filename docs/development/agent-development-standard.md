# RaviOS Agent Development Standard

**Status:** Active development standard
**Audience:** Human contributors and coding agents
**Scope:** All source, build, installer, application, documentation and maintenance changes

## 1. Core principles

1. **Understand before editing.** Locate the implementation authority and read only the relevant documentation and source.
2. **Small, reviewable changes.** One branch or patch should have one coherent objective.
3. **Documentation travels with code.** A patch that changes behavior includes the corresponding documentation in the same deliverable.
4. **Evidence over assertion.** State exactly what was inspected, built, executed or tested.
5. **Separate current truth from development history.** Central docs describe the current supported project; branch docs explain how a change was developed.
6. **Preserve the project.** Do not discard existing behavior, safety gates, local conventions or unrelated work.
7. **Minimize context and tokens.** Use the reading map and local instructions; do not load every document or every module by default.

## 2. Agent reading protocol

Use progressive disclosure:

| Task | Required reading |
|---|---|
| Any task | Root `AGENTS.md`, root `README.md`, `docs/README.md` |
| Behavior or capability change | `docs/status/current-state.md` and relevant module README |
| Architecture boundary | `docs/architecture/system-architecture.md`, relevant ADRs and module instructions |
| Build/Buildroot | `docs/getting-started/building.md`, `buildroot-external/AGENTS.md` |
| Installer/storage | `docs/operations/installation.md`, `scripts/AGENTS.md`, architecture guide |
| Application Bundle | `docs/operations/application-management.md`, `artifacts/ravios-apps/AGENTS.md`, app README |
| Host build tooling | `docs/development/workflow.md`, `tools/AGENTS.md` or `docker/AGENTS.md` |
| Documentation-only task | Documentation policy, current relevant docs and applicable templates |

Read additional material only when the task touches it or a link/reference requires it. Prefer opening a specific file or section over recursively reading a directory.

## 3. Work classification

Choose one primary class and record it in the branch/change record.

- **Documentation:** wording, navigation, examples or policy without source behavior changes.
- **Maintenance:** refactor, portability, build cleanup or internal correction.
- **Feature:** new or changed user-visible behavior or module capability.
- **Integration:** changes crossing module boundaries or changing an interface/contract.
- **Architecture:** boot, storage, RootFS, Docker runtime/security, desktop ownership, networking foundation, update/installer model or other system-wide boundary.
- **Experiment:** a time-boxed test whose result may be rejected rather than integrated.

The class determines the documentation depth. When uncertain, use the higher-impact class until review resolves it.

## 4. Branch and change records

Every non-trivial workstream uses `docs/development/branches/<branch-slug>/`.

Required files:
- `README.md`: branch purpose, base, scope, status and links.
- `worklog.md`: chronological summary of work, decisions and validation.
- `commits/NNNN-<topic>.md`: one record per meaningful commit/change unit.
- Optional supporting notes or test evidence, kept small and relevant.

The branch slug is the branch name lowercased, with `/` replaced by `--`, spaces replaced by `-`, and other unsafe characters removed. Example: `feature/app-import` becomes `feature--app-import`.

A commit record is required for each meaningful commit. Tiny typo, formatting-only or mechanical commits may be grouped in `worklog.md`; explain the grouping. Use the commit template. Do not invent a commit hash: when the record is committed together with the change, identify it by branch-local sequence and exact commit subject. A hash may be added later if known.

Branch documentation records the development process; it does not replace central documentation. If a branch is merged, retain its branch record when the history is useful. Experimental work that is rejected need not be merged into the main branch; preserve its record only when it has future reference value.

## 5. Documentation impact levels

| Level | Typical change | Required documentation |
|---|---|---|
| D0 — None | Internal typo or formatting with no behavior/interface impact | No standalone doc; mention in worklog if part of a larger task |
| D1 — Local | Internal script/module behavior, config or usage changes | Branch/commit record + affected module README |
| D2 — Product | New capability, changed CLI, Bundle, install or build workflow | D1 + relevant central operations/development guide + current-state review |
| D3 — Architecture | Boot, partition, RootFS, Docker lifecycle/security, desktop ownership or cross-system contract | D2 + architecture guide + ADR (new or updated) + current-state update; milestone when it changes a project stage |

A checklist does not replace judgment. If a document is unaffected, state `No change` with a short reason in the change record rather than editing it mechanically.

## 6. Commit discipline

- Keep each commit focused on one coherent unit.
- Include code and the documentation that explains its changed behavior in the same commit where practical.
- Update the branch worklog and create a commit record for meaningful commits.
- The commit record should list changed paths, rationale, validation commands/results, documentation impact and unresolved risks.
- Never state `passed` for a command that was not executed.
- Prefer descriptive imperative commit subjects; follow the repository's established style if one exists.
- Before committing, inspect `git diff --check`, `git status --short` and the full diff.

## 7. Current docs versus branch docs

Central documentation is the current project interface:
- `README.md` and `docs/README.md`: orientation and navigation.
- `docs/architecture/`: current system design and contracts.
- `docs/operations/`: current user/operator procedures.
- `docs/development/`: contributor and agent policy.
- `docs/status/current-state.md`: concise current implementation and validation state.
- `docs/decisions/`: durable architectural decisions.
- `docs/milestones/`: significant project stages and evidence.
- `docs/system-inventory.md`: generated build inventory; never hand-edit.

Branch docs are the local record of work in progress, experiments, commit units and patch handoffs. Do not put temporary hypotheses in canonical docs as if they were implemented facts.

## 8. Patch delivery standard

The preferred agent output is a ZIP archive containing:
```text
<change-id>.zip
├── PATCH-README.md
├── changes.patch
└── validation-report.md
```

`changes.patch` is a unified diff generated from the repository root. Paths must be relative to that root and apply with `patch -p1`. The diff must include branch-local records and all required central/module docs.

`PATCH-README.md` states:
- patch/change ID and purpose;
- expected base branch and commit, or supplied snapshot identity if Git metadata is absent;
- files/areas affected;
- prerequisites and application commands;
- validation performed and not performed;
- known limitations and rollback guidance when relevant.

`validation-report.md` records exact commands, exit status and concise output/result. Distinguish syntax/static checks, builds, VM/boot tests and physical hardware tests.

Before packaging, apply the patch to a clean copy of the stated base and run `patch --dry-run -p1`. Do not include the whole project ZIP, generated build output, Docker image tarballs, caches or private machine state in the patch archive.

## 9. Completion definition

A work item is complete only when:
- the requested source change is implemented, or the experiment is explicitly concluded;
- documentation impact has been resolved;
- required module and central docs are synchronized;
- branch and commit records are present;
- relevant validation has been executed and recorded;
- the final diff is scoped and reviewed;
- the patch ZIP and clear application instructions are ready.

See `branch-workflow.md`, `documentation-policy.md` and the checklists in `checklists/`.
