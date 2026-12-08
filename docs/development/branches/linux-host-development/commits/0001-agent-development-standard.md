# Commit Record — Agent Development Standard

- **Sequence:** `0001`
- **Commit subject:** `docs: add RaviOS agent development standard`
- **Commit SHA:** Not available; this record is delivered in the patch and the supplied ZIP has no Git metadata.
- **Date:** 2026-12-09
- **Change ID:** `linux-host-development/agent-development-standard`
- **Type:** Docs / Integration
- **Status:** Implemented in patch; validation pending

## Intent

Establish a consistent, low-token way for agents to navigate RaviOS, modify scoped modules, document branch/commit work and deliver reviewable patch ZIPs.

## Problem or context

The repository had useful central docs and archived branch patch history, but no single agent entry point, local module instructions, commit-level record format, unified checklists or standard patch handoff contract.

## Changes

- Added root `AGENTS.md` and focused local `AGENTS.md` files.
- Added development standard, documentation policy, branch workflow and current-state maintenance rules.
- Added change, commit, milestone and module README templates.
- Added branch/development/commit/review/merge/patch-delivery checklists.
- Added branch-local documentation for `linux-host-development`.
- Added README guides for key modules and the Chromium Bundle.
- Updated the Ollama Bundle README and central navigation/workflow links.

## Files and interfaces

The change adds documentation and agent instructions only. No runtime CLI, manifest, build, boot, installer or storage interface is intentionally changed.

## Decisions

- Branch records live under `docs/development/branches/<branch-slug>/`.
- Meaningful commits receive branch-local records; trivial formatting/typo commits may be grouped in the worklog.
- The stable sequence and exact commit subject identify a record created in the same commit; a self-referential Git hash is not required.
- Agent deliverables use a ZIP containing `PATCH-README.md`, `changes.patch` and `validation-report.md`.

## Validation evidence

Pending final automated link/path checks and clean-copy patch dry-run. No Buildroot build or runtime test is applicable.

## Documentation impact

Central development/navigation docs and module READMEs are included. Architecture, operational behavior and current implementation status are unchanged.

## Limitations and risks

The supplied ZIP has no Git metadata, so its base commit and actual branch status cannot be independently confirmed. The patch must be applied to the same source snapshot or a compatible working tree.

## Follow-up

Implement the documentation validator only after this standard has been reviewed and accepted.
