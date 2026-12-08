# Change Record — RaviOS Agent Development Standard

- **Change ID:** `linux-host-development/agent-development-standard`
- **Branch:** `linux-host-development`
- **Base:** Supplied ZIP snapshot; Git commit metadata was not included.
- **Class:** Documentation / Integration
- **Documentation impact:** D2 (development workflow and project navigation)
- **Status:** In progress until patch review and application
- **Owner/agent:** Coding agent
- **Started:** 2026-12-09
- **Updated:** 2026-12-09

## Objective

Introduce a low-token, progressive-disclosure development standard so future human contributors and agents can understand RaviOS efficiently, make scoped changes, document meaningful commits and return reviewable ZIP patch artifacts.

## Context and current behavior

The repository already has central architecture, build, operations, status and milestone documentation. It also contains module READMEs and archived `linux-host-development` patch history. The prior workflow does not yet define a consistent root/local agent instruction hierarchy, branch-local commit records, documentation impact levels, checklists or a standard agent ZIP handoff.

## Scope

### Included
- Root and local `AGENTS.md` instructions.
- Agent development, documentation and branch workflow policies.
- Templates and checklists.
- Branch-local records for this standard change.
- README files for key modules that lacked a concise navigation/ownership guide.
- Updates to root and docs navigation.

### Excluded
- Source/runtime/build/installer behavior changes.
- Documentation validator implementation.
- Migration or rewriting of historical archived branch patch notes.
- Full Buildroot build, installation or runtime testing.

## Design and implementation plan

1. Use progressive disclosure rather than requiring every agent to read all project docs.
2. Keep current project documentation separate from branch and commit history.
3. Require records for meaningful commits, while grouping trivial edits in the worklog.
4. Standardize agent patch ZIP contents and clean-base applicability checks.
5. Add local instructions only at meaningful module boundaries.

## Affected areas

| Area/path | Expected change | Documentation required |
|---|---|---|
| `AGENTS.md` | Root agent policy | Included |
| `docs/development/` | Policies, workflow, templates and checklists | Included |
| Module directories | Local agent instructions and README navigation | Included |
| `README.md`, `docs/README.md`, `docs/development/workflow.md` | Navigation and workflow links | Included |

## Risks and compatibility

- This is a documentation/process change only; no application or system runtime contract should change.
- Local agent instruction files must remain concise to avoid token overhead.
- Existing archived branch history must remain intact.

## Validation plan

- Check Markdown relative links and referenced paths.
- Check new and modified text files for accidental empty/truncated content.
- Generate a unified diff relative to repository root.
- Apply the diff to a clean copy of this exact source snapshot using `patch --dry-run -p1`.
- No Buildroot build or target runtime test is applicable to this documentation-only change.

## Documentation plan

- [x] Branch README/worklog
- [x] Commit record
- [x] Module README files
- [x] Central development/navigation docs
- [ ] Architecture / ADR — no architecture boundary changes; not applicable.
- [ ] `current-state.md` — implementation/runtime state unchanged; not applicable.
- [ ] Milestone — this is a process-standard patch, not a system milestone.
- **No-change rationale:** The change establishes documentation policy and agent workflow but does not change RaviOS runtime architecture, build output or operational behavior.

## Results

Pending final patch validation.

## Remaining work / limitations

- Apply the patch to the intended working tree and review the result.
- Git base commit cannot be identified from the supplied ZIP because it contains no `.git` metadata.

## Final disposition

Pending patch delivery.
