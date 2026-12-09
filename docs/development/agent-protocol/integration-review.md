# Integration and Review Protocol

## 1. Preconditions

- Use a clean integration checkout on the intended target branch.
- Confirm that its HEAD equals the `base_commit` in the delivery manifest. If it differs, do not force the patch; ask for a refreshed delivery or explicitly review a rebase strategy.
- Read the task specification, branch README, change record, commit records, and validation report.
- Validate the ZIP before extracting or applying anything.

## 2. Review checklist

Review the patch for:

- scope alignment and acceptance criteria;
- correctness, maintainability, and consistency with existing RaviOS patterns;
- unexpected or unrelated file changes;
- security boundaries, permissions, secrets, and dependency changes;
- build/runtime/storage/boot impact where relevant;
- documentation completeness and consistency;
- truthful validation evidence and known limitations;
- license and provenance of newly introduced code/assets.

A clean `git apply --check` is necessary but not sufficient for approval.

## 3. Apply

After review and on the exact declared base commit:

```bash
scripts/development/validate-patch.sh /path/to/delivery.zip
unzip -p /path/to/delivery.zip patches/changes.patch | git apply --index
```

Inspect the staged result before committing:

```bash
git diff --cached --check
git diff --cached --stat
git status --short
```

Run the integration-level checks required by the task. The maintainer owns conflict resolution and final acceptance. Do not apply a patch with `--reject`, `--unsafe-paths`, or by blindly overwriting files.

## 4. Canonical documentation and commit

After successful review and validation:

1. Promote only verified, durable outcomes into canonical docs.
2. Update module README and `docs/status/current-state.md` where warranted.
3. Add/update ADRs for accepted architectural decisions.
4. Preserve branch development records according to the project's branch-retention policy.
5. Create the integration commit with a descriptive message and its commit record.

## 5. Rejection and rework

If rejected, provide a concise review report containing the blocking findings, affected paths, reproduction/validation details, and required changes. The agent should update its branch and produce a new delivery archive. Do not silently edit the agent's patch during review; any maintainer changes must be explicit and traceable.
