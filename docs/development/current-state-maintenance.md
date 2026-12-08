# Maintaining `current-state.md`

`docs/status/current-state.md` is the concise, evidence-aware snapshot of the current repository. It is not a diary and must not become a copy of the branch worklog.

## Update it when

- a capability is added, removed or materially changes;
- a system boundary or module contract changes;
- build, install, boot, update or recovery behavior changes;
- validation status materially changes (for example, a VM boot is now verified);
- a major limitation is resolved or a new one affects users/contributors;
- a milestone establishes a new project baseline.

Do not update it for every commit, internal refactor, comment or isolated experiment that does not change the current project state.

## Required method

1. Inspect the current source/configuration that proves the claim.
2. Check whether the behavior is implemented, configured or only proposed.
3. Check the strongest available evidence: syntax, build, runtime, boot or hardware.
4. Update only the relevant rows/sections; preserve the concise overview.
5. Include source references (paths) for implementation claims.
6. State snapshot date and review scope.
7. Keep unverified areas explicit; do not infer runtime behavior from configuration.
8. Update links to relevant milestone/ADR/operations docs.
9. Record the update in the branch worklog and commit record.

## Status vocabulary

Use the evidence labels in `documentation-policy.md`. A source file proves presence in source, not successful execution. A user-reported test is not agent-verified; label it accordingly. Do not state a feature is fully supported unless the scope and test environment are clear.

## Generated inventory boundary

`docs/system-inventory.md` is generated from the active Buildroot output. Do not manually edit it or use it as a substitute for `current-state.md`. The current-state page summarizes the system; the inventory records build-specific configuration and package data.

## Review checklist

- [ ] Every changed claim has a current source reference.
- [ ] Evidence level is explicit and truthful.
- [ ] No branch-only experiment is presented as integrated behavior.
- [ ] No stale or contradictory links remain.
- [ ] The page remains a concise snapshot rather than a development log.
