# Development workflow

This page is a short entry point. The detailed, enforceable process is defined in the [RaviOS Agent Development Standard](agent-development-standard.md) and [Branch Development Workflow](branch-workflow.md).

## 1. Repository boundaries

| Change type | Preferred location |
|---|---|
| Target package recipe | `buildroot-external/package/<package>/` |
| Target package selection | `buildroot-external/configs/ravios_x86_64_defconfig` |
| Kernel options | `buildroot-external/board/ravios/x86_64/linux.config` |
| Target files and service scripts | `buildroot-external/rootfs-overlay/` |
| Image/partition generation | `buildroot-external/board/ravios/x86_64/` |
| Host build behavior | `build.sh`, `docker/`, `docker-compose.yml` |
| Installer and maintenance tools | `scripts/` |
| App Bundle sources | `artifacts/ravios-apps/` |
| Host-only inventory and helpers | `tools/` |
| Current architecture/status | `docs/architecture/`, `docs/status/` |

Read the closest module README and local `AGENTS.md` before changing a subsystem.

## 2. Short change cycle

1. Inspect the working tree and preserve existing user changes.
2. Identify the source-of-truth files and relevant callers.
3. Create/update a focused branch record under `docs/development/branches/`.
4. Implement the smallest coherent change.
5. Run targeted validation, then relevant integration checks.
6. Update module and central docs according to the documentation impact level.
7. Record meaningful commit units and actual validation evidence.
8. Review the full diff and deliver a patch ZIP when handing work to another person/agent.

### Branch and commit documentation

For a new branch, use the repository helper rather than manually creating the initial
documentation directory and files:

```bash
scripts/development/create-branch.sh feature/<short-topic>
```

The helper requires a clean working tree, creates and switches to the branch, and
initializes `docs/development/branches/<branch-slug>/` from the maintained templates.
It does not push the branch or commit the generated files. Complete the generated
branch README and change record before substantial implementation.

Before each meaningful commit, generate its branch-local record:

```bash
scripts/development/create-commit-record.sh "Concise commit title"
```

Complete the record with the actual changes and validation evidence, then commit it
with the corresponding code. Trivial formatting-only or typo-only changes may be
summarized in the branch work log. Do not invent validation results.

Branch records preserve development history; they do not replace canonical module,
architecture, operations or current-state documentation. Promote verified outcomes
to the relevant canonical documents before merging.

## 3. Validation and safety

Useful low-cost checks include:

```bash
bash -n build.sh tools/generate-system-inventory.sh
find scripts -maxdepth 1 -type f -name '*.sh' -print0 | xargs -0 -r -n1 bash -n
find buildroot-external/rootfs-overlay -type f -name '*.sh' -print0 | xargs -0 -r -n1 sh -n
./build.sh --status
```

These are examples, not universal test commands. Check the module instructions and script interpreter before selecting a syntax checker. They do not substitute for a Buildroot build, target runtime test or hardware validation.

For installer changes, begin with read-only disk discovery and loop-device/VM testing. Never start with a physical disk write.

## 4. Build logs and inventory

`build.sh` captures timestamped logs under `artifacts/logs/`. `tools/generate-system-inventory.sh` reads the active Buildroot output and updates `docs/system-inventory.md` atomically. Treat the inventory as generated output; do not hand-edit it.

## 5. Required detailed policies

- [Agent Development Standard](agent-development-standard.md)
- [Documentation Policy](documentation-policy.md)
- [Branch Development Workflow](branch-workflow.md)
- [Current-state maintenance](current-state-maintenance.md)
- [Checklists](checklists/)
- [Templates](templates/)

<!-- RAVIOS_AGENT_WORKFLOW -->

## Agent task delivery

For work delegated to an implementation agent, use the [Agent Development Protocol](agent-protocol/README.md). The agent must generate a delivery archive with `scripts/development/create-patch.sh <exact-base-commit>`. The integration maintainer validates it with `scripts/development/validate-patch.sh <delivery.zip>` from a clean checkout at that exact base commit. Review and apply only after validation; then run integration checks and promote verified results to canonical documentation.
