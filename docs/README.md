# RaviOS documentation

This directory is organized around the current source tree. Prefer these documents over material in `archive/` when operating or changing the current implementation.

## Start here

| If you want to… | Read |
|---|---|
| Understand what RaviOS currently is | [Current project state](status/current-state.md) |
| Understand system boundaries and boot/storage design | [System architecture](architecture/system-architecture.md) |
| Build from an Ubuntu host | [Building RaviOS](getting-started/building.md) |
| Package and install on a physical disk | [Installation and storage](operations/installation.md) |
| Add, import or manage Docker applications | [Application management](operations/application-management.md) |
| Change the source safely | [Development workflow](development/workflow.md) |
| Review design choices | [Architecture decisions](decisions/README.md) |

## Directory layout

```text
docs/
├── README.md                         # This index
├── architecture/                     # Current architecture and contracts
├── decisions/                        # Recorded decisions and rationale
├── development/                      # Contributor/build workflow
├── getting-started/                  # Host requirements and build instructions
├── milestones/                       # Dated project milestones and retained screenshots
├── operations/                       # Installation, storage and app operations
├── status/                            # Current implementation and validation status
├── archive/                           # Superseded designs, patch logs and historical notes
└── system-inventory.md                # Generated from the active Buildroot output
```

## Component documentation

Some subsystems also maintain a focused README next to their implementation. Current examples include [`docker/chromium/README.md`](../docker/chromium/README.md) and [`docker/webui/README.md`](../docker/webui/README.md). These documents should describe the component as it exists in the current source and link back to the central operational guides.

## Documentation rules

1. Describe implemented behavior in the present tense; label proposals and future work explicitly.
2. Treat source code and the active Buildroot configuration as the implementation authority. If a document disagrees with them, fix the document or record a deliberate source change.
3. Do not claim runtime validation from source inspection alone. Use separate labels for `implemented`, `source-inspected`, `build-verified`, `boot-verified` and `hardware-verified`.
4. Update the current-state page and the relevant milestone when a user-visible capability or architecture boundary changes.
5. `system-inventory.md` is generated. Do not edit it manually; run a successful build or invoke the Bash generator as described in the build guide.
6. Keep abandoned proposals and old patch reports in `archive/` rather than mixing them with current operational guidance.
