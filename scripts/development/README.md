# RaviOS development helpers

Host-side Bash utilities for creating consistent branch and commit documentation. These scripts are for the development repository, not the target RootFS.

## Create a branch and its documentation

Run from any directory inside the repository:

```bash
scripts/development/create-branch.sh feature/vulkan-runtime
```

Optionally select a base ref:

```bash
scripts/development/create-branch.sh feature/vulkan-runtime --base linux-host-development
```

The script requires a clean working tree, creates and switches to the branch, and generates:

```text
docs/development/branches/feature-vulkan-runtime/
├── README.md
├── change-record.md
├── worklog.md
├── commits/
│   └── README.md
└── evidence/
    └── README.md
```

It refuses to overwrite an existing local branch or documentation directory. It does not push the branch or commit the generated documentation.

## Create a meaningful commit record

After implementing a coherent change and before committing it, run:

```bash
scripts/development/create-commit-record.sh "Add Vulkan kernel configuration"
```

The script creates the next numbered file in the current branch's `commits/` directory and captures a working-tree status snapshot. Complete the record with actual implementation and validation details, then commit it together with the code change. Add the final commit hash after committing.

## Scope and limitations

- The branch documentation directory uses a normalized branch slug. If two branch names normalize to the same slug, the generator refuses to overwrite the existing directory.
- The scripts scaffold documentation; they do not judge whether a change is architecturally correct or whether a test result is valid.
- Records are intentionally not auto-committed. Review and edit them before committing.
- Do not create individual records for trivial changes that do not affect behavior or project understanding.

<!-- RAVIOS_AGENT_DELIVERY_TOOLS -->

## Agent delivery tools

- `create-patch.sh <base-commit> [output.zip]` — package committed branch changes as a standard delivery ZIP.
- `validate-patch.sh <delivery.zip>` — validate structure, manifest, digest, exact base commit, and `git apply --check` without applying changes.
- See `README-agent-delivery.md` and `docs/development/agent-protocol/` for the full protocol.
