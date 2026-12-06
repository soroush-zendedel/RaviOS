# RaviOS — Graphical Session and Docker Data Boot Incident Report

**Date:** 2026-12-07  
**Project:** RaviOS  
**Target:** Native UEFI bare-metal installation on `/dev/nvme0n1`  
**Current installation ID:** `f70043b6-007a-4c4e-9746-d8896ab82141`  
**Document type:** Incident report, technical findings, and corrective-work plan  
**Status:** Boot reaches the Buildroot login prompt; graphical-session and Docker Data runtime failures remain unresolved.

---

## 1. Executive Summary

The latest bare-metal boot confirms that RaviOS can pass firmware/GRUB, load its kernel, start the Buildroot init system, and launch a number of base services. The system reaches the `ravios login:` prompt. However, the graphical desktop session based on **Wayland and Niri** does not become usable. The user reports that after attempting to log in, keyboard input stops responding and the machine becomes unusable until the physical power button is pressed. The shutdown path then emits power-off log messages, but normal interaction cannot be recovered.

A separate boot-time failure affects Docker Data. The console reports that Docker storage is not ready and that Docker Engine startup is refused. This fail-closed behavior is intentional: RaviOS must not silently use the immutable RootFS or another filesystem as a fallback for `/var/lib/docker`.

The immediate corrective work must be performed in the **Ubuntu-hosted RaviOS source tree and Buildroot build environment**. The currently installed partitions must not be modified during diagnosis or implementation. Once the source changes have been reviewed, built, packaged, and validated, a separate deployment plan can be selected for updating an inactive RootFS slot.

The current evidence does **not** prove a single root cause for the keyboard/session failure or Docker Data discovery failure. The code review identifies high-priority design risks that need to be instrumented and tested rather than treated as proven causes.

## 2. Scope and Safety Boundaries

This work concerns two runtime issues:

1. Login-to-graphical-session lifecycle and input/VT ownership.
2. Docker Data discovery, validation, mounting, and Docker Engine gating.

The following boundaries apply throughout this work:

- Do not repartition, format, resize, or repair any physical partition as part of this incident response.
- Do not change the Ubuntu partitions (`/dev/nvme0n1p1`–`p4`) or Ubuntu EFI files.
- Do not change UEFI `BootOrder` as part of the software fix.
- Do not overwrite the currently active RootFS merely to test a candidate build.
- Do not mark the A/B slot as boot-confirmed until the corrected image has completed the agreed runtime health checks.
- Preserve the dedicated Docker Data partition and its contents. Do not initialize or format it again unless a separately reviewed procedure proves that necessary and the user explicitly approves it.
- Keep ordinary Buildroot builds isolated from physical disks. Build and packaging must remain separate from deployment.

## 3. Confirmed Installation and Boot Facts

The current installation identity is:

```text
f70043b6-007a-4c4e-9746-d8896ab82141
```

Relevant RaviOS partition identifiers recorded for this installation:

| Partition | Purpose | PARTUUID |
|---|---|---|
| `/dev/nvme0n1p5` | RaviOS EFI | `77da2cff-ed9e-47e6-a722-a5a3d98d67ca` |
| `/dev/nvme0n1p6` | RootFS-A | `8d3588a4-cbd9-4366-8868-b10f00856d19` |
| `/dev/nvme0n1p7` | RootFS-B | `027c3f71-59d7-4a65-888c-09477ac54b7e` |
| `/dev/nvme0n1p8` | Persistent State | `98bda2b6-b9ba-4d5f-935f-962eae989090` |
| `/dev/nvme0n1p9` | Docker Data | `3a4f6348-c07b-4666-b603-842160af4c1e` |

Ubuntu partitions `/dev/nvme0n1p1`–`p4` are outside the RaviOS-owned partition set and must remain untouched.

### 3.1 EFI kernel packaging incident — resolved

The first UEFI boot attempt failed because the installed EFI partition did not contain `/bzImage`, although GRUB referenced that path. The payload packaging script had exported an incomplete EFI directory and the validator had not required the kernel file.

The packaging and validation path was corrected so that:

- `scripts/package-install-payload.sh` places the Buildroot kernel at `efi/bzImage`.
- `scripts/validate-install-payload.sh` requires `efi/bzImage`, `efi/EFI/BOOT/bootx64.efi`, and `efi/EFI/BOOT/grub.cfg`.

The generated payload was validated. Its kernel SHA-256 was:

```text
5d2cc14dc80dfea814d211474101e76f3d9a74fa40a9f4cd2c4220bb49d3eda8
```

An EFI-only repair operation copied only `/bzImage` to `/dev/nvme0n1p5` and reported:

```text
PASS: EFI kernel repaired and SHA256 verified.
```

A subsequent read-only mount independently confirmed the file size (`9,954,304` bytes), the same SHA-256, and the GRUB configuration pointing to RootFS-A PARTUUID `8d3588a4-cbd9-4366-8868-b10f00856d19`.

**Result:** The missing-kernel EFI issue is resolved. It is not the cause of the current graphical-session or Docker Data failures.

### 3.2 Current boot reaches userspace

The photographed boot output shows that the system proceeds beyond kernel loading and starts several services. Visible messages include successful startup of `syslogd`, `acpid`, `klogd`, `udevd`, network-related services, and Dropbear. The console eventually displays:

```text
Welcome to Buildroot
ravios login:
```

This confirms that the system reaches the text login stage. It does not, by itself, prove that the graphical session is healthy or that the system is fully operational.

### 3.3 User-observed input lockup

The user reports that after attempting to log in, keyboard input becomes unavailable and the machine appears frozen. The machine remains unusable until the physical power button is pressed. The resulting power-off log output is not evidence that the desktop session or keyboard recovered.

The exact point of failure still needs to be established: whether the lockup occurs during authentication, immediately after successful authentication, while the graphical session is starting, or after Niri takes control of a VT/input device.

## 4. Source-Code Findings: Graphical Session

The uploaded source archive contains these relevant files:

```text
buildroot-external/rootfs-overlay/etc/init.d/S90ravios-session
buildroot-external/rootfs-overlay/usr/bin/ravios-session
buildroot-external/package/ravios-session/
buildroot-external/configs/ravios_x86_64_defconfig
```

### 4.1 Current init service behavior

`S90ravios-session` is a Buildroot/SysV-style init script. Its `start()` function launches `/usr/bin/ravios-session` in the background using `start-stop-daemon`:

```sh
start-stop-daemon -S -b -m -p "$PIDFILE" -x /usr/bin/ravios-session
```

The script's condition is:

```sh
if [ "$(tty)" = "/dev/tty1" ] || [ -z "$SSH_CONNECTION" ]; then
```

Because this is an init service rather than a post-authentication login hook, it can start the graphical-session process during system boot, independently of a successful local user login. The condition also treats an unset `SSH_CONNECTION` as sufficient to start the session. This needs to be reviewed in the context of how Buildroot invokes init scripts; it must not be mistaken for a reliable test that a user has logged in on the local console.

The Buildroot configuration assigns the text getty to `tty1`:

```text
BR2_TARGET_GENERIC_GETTY_PORT="tty1"
```

Therefore, the current design has a potential ownership/lifecycle conflict: the text login service and a graphical compositor/session manager may both be associated with the primary local console/VT. This is a **high-priority hypothesis**, not yet a proven root cause.

### 4.2 Current session launcher behavior

`ravios-session` currently:

- Requires UID 0; non-root sessions exit with an error.
- Uses `/run/user/0` as `XDG_RUNTIME_DIR`.
- Exports Wayland/Niri session environment variables.
- Sets `LIBSEAT_BACKEND=seatd`.
- Starts a `dbus-run-session` shell.
- Starts PipeWire and WirePlumber in the background.
- Starts `/usr/bin/niri --session` in the background.
- Searches for a Niri IPC socket for up to ten seconds.
- Starts executable scripts under `/etc/ravios/session.d/` when the socket is found.
- Waits for the Niri process and cleans up audio and hook processes when the session exits.

This script does not, in its current form, establish a complete login-manager/session-manager contract. In particular, the project needs an explicit design for:

- Which component authenticates the user.
- Which component owns the active VT and seat.
- How the compositor is started only after a valid local session is established.
- How the user's environment and runtime directory are created and cleaned up.
- How session termination returns control to a usable text console.
- How a failed compositor startup is reported without leaving the machine apparently frozen.
- How logs from the session, compositor, seat management, and input stack are retained.

### 4.3 Required architectural correction

The graphical session must not be started unconditionally as an ordinary boot-time background daemon while a getty independently owns the local login console.

The project must define one coherent lifecycle. The preferred behavior to implement and validate is:

1. Boot starts hardware, device management, seat management, networking, storage discovery, and other system services.
2. The local login/authentication mechanism owns the login console before a user session exists.
3. Only after successful authentication does a session launcher create the user session environment and start the Wayland compositor on the intended VT/seat.
4. PipeWire, WirePlumber, and desktop/session hooks are started as components of that session, with explicit dependency and cleanup handling.
5. If Niri or a required component fails, the user receives a visible diagnostic and can return to a working text console. A failed graphical session must not permanently consume keyboard input or make the host unrecoverable.
6. Logout, compositor crash, VT switch, and shutdown have defined behavior and clean up session-owned processes and sockets.

The exact implementation mechanism (for example, a carefully designed getty login program, a dedicated session launcher, or a display/login manager) must be selected after inspecting the full package configuration and intended product UX. Do not simply move the existing command to another init script or add another background process.

## 5. Source-Code Findings: Docker Data

The uploaded source archive contains:

```text
buildroot-external/rootfs-overlay/etc/init.d/S50docker-data
buildroot-external/rootfs-overlay/etc/init.d/S60dockerd
buildroot-external/rootfs-overlay/usr/sbin/ravios-docker-data
```

### 5.1 Current boot ordering and fail-closed behavior

`S50docker-data` runs:

```sh
/usr/sbin/ravios-docker-data discover
```

It records or displays the discovery result. `S60dockerd` checks the Docker Data status and refuses to start Docker unless storage is ready. This is the correct safety policy: Docker must not fall back to writing into the RootFS when its dedicated data partition is unavailable or unvalidated.

The boot photo reports that Docker Data is not ready and Docker startup is refused. Thus the failure is in discovery/validation/mount readiness or its state handoff, not evidence that Docker Engine itself is necessarily broken.

### 5.2 High-priority discovery risk

In the current `ravios-docker-data` source, `get_root_disk()` begins with:

```sh
ROOT_SOURCE="$(findmnt -n -o SOURCE / 2>/dev/null)"
ROOT_PARENT="$(lsblk -ndo PKNAME "$ROOT_SOURCE" 2>/dev/null)"
```

It then derives the parent disk and its `ID-LINK`.

This logic assumes that the source reported by `findmnt` for `/` is directly understood by `lsblk` and has a resolvable parent block device. That assumption must be tested against the actual installed runtime root arrangement, including any OverlayFS or device-mapper layers. If `/` is an overlay or another stacked filesystem, `findmnt` may report a source that does not directly map to a physical partition, and the current `lsblk PKNAME` lookup may fail with `cannot_identify_boot_disk`.

This is a plausible failure path, not a confirmed diagnosis. The boot photograph does not show the contents of `/var/lib/ravios/docker-data/status` or `candidates`, so the precise status/reason is not yet known.

### 5.3 Required Docker Data correction

The discovery algorithm must identify the physical boot disk from a reliable, explicit source rather than assuming that the root mount source is a simple block partition. Candidate approaches to evaluate include:

- Passing or persisting the boot disk identity/PARTUUID through installation-specific metadata or the kernel command line.
- Resolving the actual lower/root backing device through the mount topology when OverlayFS is used.
- Using a verified RootFS slot PARTUUID from the installation identity and resolving its parent disk through `lsblk`/sysfs.

The implementation must continue to validate the selected Docker Data partition using the installation's expected identifiers and metadata. It must preserve boot-disk priority, explicit-selection semantics, ambiguity rejection, and fail-closed behavior. It must never format the partition or silently choose an unrelated external disk.

## 6. Work Plan

### Workstream A — Reconstruct and instrument the graphical-session lifecycle

- [ ] Inspect all relevant init scripts, getty configuration, login shell configuration, `seatd` startup, Niri package options, udev rules, permissions, and input-device groups/ACLs.
- [ ] Inspect the full `ravios-session` package and all session hooks, not only the two scripts cited above.
- [ ] Establish the exact boot-time process tree and determine whether `ravios-session` starts before authentication.
- [ ] Add persistent, timestamped logs for session startup, environment setup, D-Bus, PipeWire, WirePlumber, seat acquisition, Niri startup, IPC socket detection, hooks, and cleanup.
- [ ] Ensure failures are reported to a persistent log and, where possible, to the visible console.
- [ ] Select and document one owner for local authentication, VT allocation, seat ownership, and compositor startup.
- [ ] Implement the login-success → session-start transition.
- [ ] Implement logout/session-exit → usable console transition.
- [ ] Define behavior for Niri crash, failed startup, keyboard/input initialization failure, VT switch, and shutdown.
- [ ] Verify that keyboard input remains usable at the login prompt and after login.

### Workstream B — Diagnose and correct Docker Data discovery

- [ ] Review the complete `ravios-docker-data` script and the `S50docker-data`/`S60dockerd` interaction.
- [ ] Reproduce the current `findmnt /` and `lsblk PKNAME` behavior against the actual RootFS/OverlayFS mount layout.
- [ ] Add explicit status reasons and diagnostic logging for every discovery stage: config read, boot disk identification, candidate enumeration, PARTUUID match, filesystem UUID/label validation, mount, and readiness publication.
- [ ] Replace the fragile root-source assumption with a verified installation-identity/boot-device resolution method.
- [ ] Confirm that the intended Docker Data partition is selected on the boot disk and that external candidates do not override it.
- [ ] Preserve the existing fail-closed behavior when the partition is absent, invalid, ambiguous, or cannot be mounted.
- [ ] Confirm that Docker Engine starts only after the dedicated data filesystem is mounted and validated.
- [ ] Confirm that `/var/lib/docker` resolves to the dedicated Docker Data filesystem and never to RootFS.

### Workstream C — Build and validate without touching the installed disk

- [ ] Make changes only in the Ubuntu-hosted repository.
- [ ] Review each source diff before building.
- [ ] Run shell syntax checks on modified shell scripts (`sh -n` or the appropriate interpreter check).
- [ ] Run focused tests for the session lifecycle and Docker Data discovery using test fixtures or loop-backed images, not the live system partitions.
- [ ] Build RaviOS inside the existing `ravios-dev` Buildroot container.
- [ ] Package the new install payload using the established packaging script.
- [ ] Validate the payload, including `bzImage`, EFI bootloader/config, RootFS image, manifest, and checksums.
- [ ] Record build configuration, source revision, payload directory, image hashes, and test results.
- [ ] Do not run physical installation or repair scripts during this workstream.

### Workstream D — Controlled deployment and hardware verification

Deployment is a separate, explicitly approved operation. Before any write:

- [ ] Inspect the current A/B state and determine which slot is active and which is inactive.
- [ ] Verify the current active slot is preserved and bootable.
- [ ] Verify the new payload is compatible with the existing persistent-state and Docker Data metadata.
- [ ] Prepare a reviewed update procedure that writes only the inactive RootFS slot.
- [ ] Do not overwrite EFI or alter UEFI BootOrder unless the update specifically requires it and the user separately approves it.
- [ ] Keep a recovery path to the known previous slot.
- [ ] Boot the updated slot through the one-time firmware Boot Menu, preserving the existing BootOrder.
- [ ] Verify login, keyboard input, Wayland, Niri, audio services, session exit/recovery, Docker Data, Docker Engine, and networking.
- [ ] Only after all agreed health checks pass, consider marking the slot boot-confirmed.

## 7. Test Matrix and Acceptance Criteria

### 7.1 Login and graphical session

| Test | Expected result |
|---|---|
| Cold boot with no user logged in | Text login remains responsive; no competing compositor session is started prematurely. |
| Successful local login | Exactly one intended user session starts. |
| Keyboard and pointer input after login | Both remain responsive. |
| Niri starts successfully | Wayland session is usable and required hooks run. |
| PipeWire/WirePlumber failure | Error is logged and surfaced; login/console remains recoverable. |
| Niri fails or exits | User returns to a usable console or login prompt; no permanent input lock. |
| Logout | Session processes, sockets, and runtime state are cleaned up. |
| VT switch and return | Input and display remain functional, according to the chosen session model. |
| Reboot/shutdown | Session is terminated cleanly and system shutdown completes. |

### 7.2 Docker Data and Docker Engine

| Test | Expected result |
|---|---|
| Correct on-disk Docker Data partition present | Exact expected partition is identified, validated, and mounted. |
| Root filesystem uses a stacked/overlay mount | Boot disk is still identified reliably. |
| Docker Data missing | Docker Engine refuses to start; no RootFS fallback. |
| Wrong UUID, label, PARTUUID, or disk identity | Candidate is rejected; no mount or format. |
| Multiple candidates / ambiguity | Fail closed and report candidates/reason. |
| External Docker Data candidate | Boot-disk priority and explicit-selection policy are preserved. |
| Mount failure | Docker Engine remains stopped and reason is logged. |
| Successful startup | `/var/lib/docker` is backed by the dedicated Docker Data partition. |
| Reboot | Discovery and mount are repeatable and deterministic. |

### 7.3 Build and deployment safety

- A normal build must not write to physical disks.
- Payload validation must pass before any deployment is considered.
- The inactive-slot update must not modify Ubuntu partitions, Ubuntu EFI files, Persistent State, or Docker Data unless a separately approved migration explicitly requires it.
- The previous known-good slot must remain available for recovery.
- The active slot must not be marked confirmed merely because the kernel reached the login prompt.

## 8. Current Incident Status

| Area | Status | Evidence / note |
|---|---|---|
| EFI kernel payload omission | **Resolved** | `bzImage` copied to EFI and independently SHA-256 verified. |
| GRUB kernel path and RootFS-A PARTUUID | **Verified** | Read-only EFI inspection showed `/bzImage` and the expected RootFS-A PARTUUID. |
| Kernel and early userspace boot | **Partially verified** | Boot reaches Buildroot login prompt and starts multiple services. |
| Wayland/Niri session | **Unresolved** | User reports keyboard/input lock after login; source shows boot-time background session launch that requires redesign/verification. |
| Login/VT/seat ownership | **Unresolved** | Potential getty/compositor lifecycle conflict; not yet proven. |
| Docker Data discovery/mount | **Failed at runtime** | Boot reports storage not ready. Exact status reason has not yet been captured. |
| Docker Engine | **Correctly blocked by safety gate** | Startup is refused while Docker Data is not ready. |
| A/B boot confirmation | **Not approved** | Do not confirm until runtime health tests pass. |
| Installed physical partitions | **No changes authorized for this corrective work** | Source/build/validation first; deployment later under explicit approval. |

## 9. Immediate Next Actions

1. Review the complete session/getty/seatd/Niri configuration and design the login/session lifecycle before editing.
2. Add durable diagnostics so the next boot records exactly which process starts the session, on which VT, under which UID, and where the failure occurs.
3. Review Docker Data status-file generation and make the boot-disk identification method independent of an unverified assumption about `findmnt /`.
4. Implement and test both fixes in the source tree on Ubuntu.
5. Build and validate a new payload without touching the installed partitions.
6. Present the proposed inactive-slot deployment plan for review and explicit approval.

## 10. Important Clarifications

- RaviOS **does include a graphical environment**. Wayland and Niri are intended components; the current incident is that the graphical session is not becoming usable.
- Reaching `ravios login:` is not equivalent to successful desktop startup or full runtime validation.
- The observed Docker Data refusal is a protective behavior, not a reason to bypass the storage check.
- The possible `getty`/Niri/VT conflict and the possible OverlayFS/root-source discovery issue are investigation hypotheses derived from the reviewed source. They must be confirmed with logs and controlled tests before being described as final root causes.
- The earlier Phase 11 verification result covered identity-bound partitions and expected metadata/EFI/UEFI markers. It did not establish that the current installation's graphical session and Docker Engine runtime had passed these new hardware tests.

---

**End of report.**
