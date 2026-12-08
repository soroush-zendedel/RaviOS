# Documentation Policy

## 1. Purpose and authority

Documentation is part of the RaviOS implementation interface. It must help a new contributor or agent understand the relevant subsystem without reading the entire repository.

When sources disagree, use this authority order:
1. Current source code, active Buildroot configuration and generated build facts.
2. Tests and observed runtime evidence.
3. Current central documentation.
4. Branch worklogs, patch notes and archived historical documents.

If documentation is wrong, correct it as part of the change. Do not silently change code merely to match an outdated document.

## 2. Documentation layers

| Layer | Location | What it answers |
|---|---|---|
| Project orientation | Root `README.md` | What RaviOS is and where to start |
| Agent policy | Root and local `AGENTS.md` | How an agent must work in this scope |
| Central project docs | `docs/` | Current architecture, operations, status and workflow |
| Module docs | Module-local `README.md` | What this module owns and how to work on it |
| Branch history | `docs/development/branches/<branch-slug>/` | Why/how this branch changed the project |
| Commit records | Branch `commits/` | What one meaningful change unit changed and how it was validated |
| Decisions | `docs/decisions/` | Durable architectural choices and rationale |
| Milestones | `docs/milestones/` | Significant project states and acceptance evidence |
| Archive | `docs/archive/` | Superseded material retained for historical reference |

## 3. One source of truth; link instead of copying

- Keep current architecture in `docs/architecture/`, not repeated in every module README.
- Keep operator procedures in `docs/operations/`.
- Keep build instructions in `docs/getting-started/building.md`.
- Module READMEs explain local ownership, paths, interfaces, commands, tests and caveats; link to central guides for shared procedures.
- Branch records explain the delta and evidence; do not copy whole central documents into a branch.
- Mark historical material as historical and link to the current replacement where known.

## 4. When documentation must change

Use the impact levels in `agent-development-standard.md`.

Always review documentation when changing:
- CLI commands, flags, exit behavior or output contract;
- configuration keys, defaults, manifest schema or file layout;
- build, package, install, boot, update, recovery or rollback procedure;
- module ownership, public interfaces or dependencies;
- Docker mounts, capabilities, namespaces, security settings or persistence;
- generated outputs, inventory semantics or validation claims;
- known limitations, supported hardware or verification status.

A change record must explicitly state either the docs updated or why no central/module doc changes are needed.

## 5. Evidence and status language

Use precise evidence labels:
- `Source-inspected`: source/config was reviewed; no execution implied.
- `Syntax-checked`: relevant parser/compiler syntax check ran successfully.
- `Build-verified`: relevant build completed successfully.
- `Runtime-verified`: feature executed in a runtime environment.
- `Boot-verified`: system booted through the relevant path.
- `Hardware-verified`: tested on identified physical hardware.
- `Not tested`: no execution evidence.
- `Failed`: attempted and failed; include the failure context.

Do not convert user-reported results into agent-verified evidence. Attribute them as user-reported when relevant. A successful build does not prove boot, hardware, security or application behavior.

## 6. Generated and external artifacts

- Never manually edit `docs/system-inventory.md`; use `tools/generate-system-inventory.sh`.
- Do not commit Buildroot output, Docker volumes, temporary logs, local downloads, image tarballs or generated payloads unless the task explicitly requires them.
- If a generated artifact is required for offline installation, document its origin, reproducibility and exact destination.
- Never include secrets, tokens, private keys or machine-specific identifiers.

## 7. Links and maintenance

- Use repository-relative Markdown links.
- Prefer links to canonical documents over duplicated explanations.
- When moving or renaming a document, update inbound links and navigation.
- Keep titles, headings and terminology consistent.
- Remove stale instructions only after preserving useful history in `docs/archive/`.
- A doc should be concise enough to scan, but complete enough that a new agent can act without guessing.

## 8. Review questions

Before completing a change, ask:
1. Would a new agent know which source files implement this behavior?
2. Can it find the correct build/test command without reading unrelated modules?
3. Are current behavior and unverified assumptions clearly separated?
4. Are branch history and canonical docs separated?
5. Are all links and paths valid?
