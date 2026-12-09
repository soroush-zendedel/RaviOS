# Commit record: @@RECORD_TITLE@@

| Field | Value |
|---|---|
| Intended commit title | `@@RECORD_TITLE@@` |
| Branch | `@@BRANCH_NAME@@` |
| Record created | @@DATE@@ |
| Parent commit at record creation | `@@PARENT_COMMIT@@` |
| Final commit | Optional; record if available |

## Objective

What single coherent change does this commit make, and why?

## Problem or context

Describe the previous behavior or limitation. Link to relevant source files or the branch change record.

## Implementation

Summarize what changed and explain non-obvious implementation details. Do not merely repeat the commit title.

## Files changed

List the important paths and the reason each changed. The automatically captured working-tree snapshot is at the end of this file; update this section to identify the actual committed files.

## Design decisions and compatibility

Record relevant decisions, interface changes, dependencies, security implications, and compatibility considerations. Write `None` if not applicable.

## Validation

| Check | Exact command/procedure | Actual result | Evidence |
|---|---|---|---|
| Syntax/static checks | TBD | Not run | — |
| Build | TBD | Not run | — |
| Runtime | TBD | Not run | — |
| Hardware | TBD | Not run / Not applicable | — |

## Documentation impact

- [ ] Branch documentation updated
- [ ] Module README updated, if needed
- [ ] Canonical project documentation updated, if needed
- [ ] No additional documentation required (explain why):

## Limitations and follow-up

List known limitations, unverified behavior, and follow-up work. Distinguish `not implemented`, `not tested`, and `failed`.

## Completion checklist

- [ ] The record describes the actual change, not the intended change only.
- [ ] Validation results are based on commands/procedures actually run.
- [ ] Documentation impact is explicitly addressed.
- [ ] Final commit hash is recorded if available; it is not required.
