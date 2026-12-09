# Commit record: Add agent development and patch delivery workflow

| Field | Value |
|---|---|
| Intended commit title | `Add agent development and patch delivery workflow` |
| Branch | `linux-host-development` |
| Record created | 2026-12-09 |
| Parent commit at record creation | `291e9ba5d064` |
| Final commit | Optional; not recorded |

## Objective

Establish a standard workflow for assigning development tasks to agents, implementing changes independently, packaging deliverables, validating patches, and integrating verified changes into RaviOS.

## Problem or context

The project already had basic agent instructions and branch/commit documentation automation, but lacked a complete and consistent contract for task intake, agent implementation, patch delivery, and integration review.

## Implementation

- Added the Agent Development Protocol and task specification template.
- Defined implementation, documentation, and validation expectations for agents.
- Defined the standard patch delivery archive, manifest, and validation requirements.
- Added integration review guidance for maintainers.
- Added `create-patch.sh` for packaging committed branch changes.
- Added `validate-patch.sh` and `agent-delivery.py` for delivery validation.
- Connected the new protocol to the root agent instructions, documentation index, development workflow, and development scripts README.
- Kept all additions within development tooling and documentation; no OS runtime components were intentionally changed.

## Files changed

- `AGENTS.md` — reference the agent development and delivery protocol.
- `docs/README.md` — add navigation to the protocol.
- `docs/development/workflow.md` — document the agent delivery and integration workflow.
- `docs/development/agent-protocol/` — add task, development, delivery, and integration specifications.
- `scripts/development/README.md` — document the new delivery tools.
- `scripts/development/README-agent-delivery.md` — explain delivery tool usage.
- `scripts/development/create-patch.sh` — provide the patch packaging entry point.
- `scripts/development/validate-patch.sh` — provide the validation entry point.
- `scripts/development/agent-delivery.py` — implement delivery packaging and validation operations.

## Design decisions and compatibility

- Agents work on isolated branches and deliver changes against an explicit base commit.
- Delivery validation and patch application are separate operations.
- Validation checks the delivery structure, manifest, digest, exact base commit, and patch applicability without applying changes.
- Patch application requires an explicit action by the integration maintainer.
- Delivery tools remain development-only and are not part of the RaviOS runtime.
- A successful delivery validation does not replace code review or integration testing.

## Validation

| Check | Exact command/procedure | Actual result | Evidence |
|---|---|---|---|
| Package installation | `bash /tmp/ravios-agent-package/ravios-agent-workflow/apply.sh` | Passed | Installation completed; no commit created |
| Automated test suite | `bash /tmp/ravios-agent-package/ravios-agent-workflow/tests/run-tests.sh` | Passed: 7 tests | All agent-delivery tests passed |
| Delivery creation | Automated test: create delivery | Passed | Test suite |
| Exact base and read-only validation | Automated test: validate exact base and remain read-only | Passed | Test suite |
| Corrupt digest rejection | Automated test: reject corrupt patch digest | Passed | Test suite |
| Explicit patch application | Automated test: explicit patch application | Passed | Test suite |
| Wrong base rejection | Automated test: reject wrong base | Passed | Test suite |
| Dirty source tree rejection | Automated test: reject dirty source tree | Passed | Test suite |
| Payload installation and documentation links | Automated test: install payload and connect documentation indexes | Passed | Test suite |
| Whitespace check | `git diff --check` | Passed | No errors reported |
| Real RaviOS end-to-end delivery | Not yet performed | Pending | Requires a separate branch and independent checkout |
| Build | Not applicable | Not run | Development tooling and documentation only |
| Runtime | Not applicable | Not run | No runtime components intentionally changed |
| Hardware | Not applicable | Not run | No hardware-dependent changes |

## Documentation impact

- [x] Branch documentation updated
- [x] Module README updated, if needed
- [x] Canonical project documentation updated
- [ ] No additional documentation required

## Limitations and follow-up

- The automated test suite passed in an isolated test environment.
- A complete delivery and integration cycle using an actual RaviOS development branch and an independent checkout remains to be tested.
- Validation does not determine whether a patch is architecturally correct or whether its implementation meets the assigned task.
- Integration maintainers must review the patch and run relevant project-specific tests.

## Completion checklist

- [x] The record describes the implemented changes.
- [x] Validation results reflect procedures actually run.
- [x] Documentation impact is explicitly addressed.
- [x] Final commit hash is optional and is not required.

## Working-tree snapshot at record creation

```text
 M AGENTS.md
 M docs/README.md
 M docs/development/workflow.md
 M scripts/development/README.md
?? docs/development/agent-protocol/
?? scripts/development/README-agent-delivery.md
?? scripts/development/agent-delivery.py
?? scripts/development/create-patch.sh
?? scripts/development/validate-patch.sh
```