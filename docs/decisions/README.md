# Architecture decisions

This folder records decisions that constrain future implementation. It is intentionally short: a decision should explain the chosen direction, why it was selected, what alternatives were rejected and what evidence could cause it to change.

## Current decisions

### ADR-001 — Build with Buildroot external tree

**Decision:** Keep RaviOS configuration, packages, board hooks and RootFS overlay in `buildroot-external/`, while pinning the Buildroot release in `buildroot-version.txt`.

**Reason:** This keeps project-specific integration separate from upstream Buildroot source and makes the target configuration reviewable in Git.

### ADR-002 — Docker is the application/service runtime

**Decision:** Run supported application workloads as Docker containers and manage them through RaviOS Bundles and the `ravi` CLI. Keep kernel, device, storage, networking, init and graphical-session foundations on the host.

**Reason:** Docker provides a common application packaging/runtime boundary without requiring every application runtime to be installed directly into RootFS.

### ADR-003 — Docker Data is separate persistent storage

**Decision:** Mount a dedicated ext4 Docker Data partition at `/var/lib/docker`; start Docker only after its readiness and identity checks pass.

**Reason:** Replacing or updating RootFS must not overwrite container images, volumes and application state. Failing closed avoids silently writing Docker state to the wrong filesystem.

### ADR-004 — A/B RootFS slots

**Decision:** Provision RootFS A and B and use explicit slot-management tooling for staging, activation, confirmation and rollback.

**Reason:** System updates should be staged into the inactive slot while preserving a known bootable slot. The behavior still requires repeatable end-to-end validation on target hardware.

### ADR-005 — Native Wayland/Niri desktop

**Decision:** Run Niri as a host graphical session after local login rather than as a Dockerized compositor or boot-time daemon.

**Reason:** The compositor needs direct ownership of the seat, input and DRM/KMS path. Starting it before login can race with getty and seat ownership.

### ADR-006 — Bash inventory and build logging

**Decision:** Use Bash for host-side build logging and system inventory generation rather than Python.

**Reason:** These tasks are orchestration and text/report generation over Buildroot outputs; Bash and standard host utilities are sufficient and avoid an extra host-side Python dependency for these functions.

## Decision maintenance

Add a dated ADR when changing a core boundary (build system, application runtime, storage, boot/update model or desktop ownership). Update the architecture guide and current-state page in the same change. A decision record is not proof that its implementation is complete or verified.
