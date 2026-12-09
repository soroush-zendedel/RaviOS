# RaviOS Agent Task

| Field | Value |
|---|---|
| Task ID | `TASK-YYYY-NNN` |
| Title | `<short imperative title>` |
| Priority | `<low / normal / high / urgent>` |
| Assigned agent | `<agent or role>` |
| Repository | `RaviOS` |
| Target branch | `<target branch>` |
| Base commit | `<full Git SHA>` |
| Created | `<UTC timestamp>` |

## Objective

Describe the outcome, not merely the implementation idea.

## Context and source of truth

- Relevant documentation:
- Relevant source paths:
- Existing behavior:

## Scope

### Included

- [ ] `<specific deliverable>`

### Excluded

- `<explicitly out-of-scope work>`

## Constraints

- Architecture/interface constraints:
- Security and permissions:
- Dependencies/license/footprint:
- Compatibility constraints:
- Files or subsystems that must not change:

## Acceptance criteria

- [ ] `<observable and verifiable criterion>`

## Required validation

| Level | Required check/procedure | Evidence expected |
|---|---|---|
| Static/syntax | `<command>` | `<output/report>` |
| Unit/component | `<command or N/A>` | `<test output>` |
| Build | `<command or N/A>` | `<build log>` |
| Runtime | `<procedure or N/A>` | `<observed result>` |
| Hardware | `<procedure or N/A>` | `<device/result>` |

## Documentation requirements

- Module README:
- Canonical docs/current-state:
- ADR or milestone:

## Delivery

- Required archive: standard RaviOS Agent Delivery ZIP
- Expected output location:
- Additional evidence/artifacts:

## Completion conditions

The task is complete only when acceptance criteria have statuses, validation is truthful, documentation is updated, the branch is committed and clean, and the delivery archive passes `validate-patch.sh` against the declared base commit.
