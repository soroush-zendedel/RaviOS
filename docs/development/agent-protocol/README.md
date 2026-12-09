# RaviOS Agent Development Protocol

This protocol defines the hand-off between a task owner, an implementation agent, and the RaviOS integration maintainer. It is development infrastructure only; none of these files or scripts are part of the target OS runtime.

## Workflow

1. The task owner creates a task from `templates/task.md` and supplies the exact base commit.
2. The agent reads the root `AGENTS.md`, this protocol, the current-state/architecture documents relevant to the task, and the target module README.
3. The agent creates a branch with `scripts/development/create-branch.sh` and completes its branch README and change record before implementation.
4. The agent works only within the task scope, records meaningful progress, and creates a commit record for each meaningful commit.
5. The agent runs the required checks and records exact commands, outcomes, and evidence. A check that was not run must remain `Not run`.
6. The agent commits the completed work and creates a delivery archive with `scripts/development/create-patch.sh <base-commit> [output.zip]`.
7. The integration maintainer validates the archive with `scripts/development/validate-patch.sh <delivery.zip>` from a clean checkout at the exact base commit.
8. The maintainer reviews the patch, applies it, runs integration checks, updates canonical documentation, and commits the integrated result.

## Roles and boundaries

- **Task owner:** defines scope, base commit, acceptance criteria, constraints, and required validation.
- **Implementation agent:** investigates, implements, documents, tests, and packages the change. It does not merge into the canonical branch.
- **Integration maintainer:** independently reviews and validates the delivery, decides whether to apply it, resolves integration conflicts, and owns the final merge/commit.

An agent must not claim that a build, runtime, hardware, or security test passed unless it actually ran and the result is recorded. Do not include secrets, credentials, private keys, personal data, generated build trees, Docker image archives, or unrelated local files in a delivery.

## Required reading

Read in this order, then expand only as the task requires:

1. `/AGENTS.md`
2. `/docs/README.md` and `/docs/development/README.md` if present
3. `/docs/status/current-state.md` and relevant architecture/ADR documents if present
4. The target module's README and local instructions
5. This protocol and the task specification

If a referenced file does not exist in the checkout, report that fact; do not invent its contents.

## Related documents

- [Task specification](templates/task.md)
- [Agent development protocol](development-protocol.md)
- [Patch delivery specification](patch-delivery.md)
- [Integration and review protocol](integration-review.md)
