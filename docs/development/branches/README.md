# Branch development records

This directory contains branch-scoped development documentation. It is separate from canonical project documentation:

- Canonical docs describe the verified, current RaviOS implementation.
- Branch docs capture the intent, investigation, implementation history, validation evidence, and limitations of work in progress.

## Required workflow

Create the branch and its documentation scaffold with the official generator; do not create the initial directory or files manually:

```bash
scripts/development/create-branch.sh <branch-name>
```

For each meaningful commit, generate a numbered record:

```bash
scripts/development/create-commit-record.sh "Commit title"
```

Complete the record with factual implementation and validation details, then commit it with the corresponding code. Minor mechanical changes may be summarized in the branch work log instead.

See:

- [`Development workflow`](../workflow.md)
- [`Development helper scripts`](../../../scripts/development/README.md)
