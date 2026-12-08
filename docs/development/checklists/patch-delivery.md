# Agent Patch Delivery Checklist

- [ ] Patch is generated from the repository root.
- [ ] ZIP contains `PATCH-README.md`, `changes.patch` and `validation-report.md`.
- [ ] Patch includes all source and required documentation changes.
- [ ] Patch paths apply with `patch -p1`; no extra repository-folder prefix.
- [ ] Expected base branch/commit or source snapshot is identified.
- [ ] Patch dry-run performed against a clean copy of that base.
- [ ] Exact validation commands/results and not-run checks are recorded.
- [ ] No full source archive, build output, caches, secrets or private state included.
- [ ] User is given the ZIP link and concise application instructions.
