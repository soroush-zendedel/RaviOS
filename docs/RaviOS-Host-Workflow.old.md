# RaviOS — Host Workflow & Architecture Reference (Phases 2–11)

**Status:** Verified end-to-end on target hardware (`Overall status: PASS`)  
**Active Installation ID:** `02508018-f8b5-4c52-a57d-96f92162da4f`  
**Scope:** Project purpose, safety architecture, and complete host-side commands for packaging, partitioning, payload installation, UEFI dual-boot, immutable RootFS & persistent state, Docker data isolation, A/B rollback/recovery, swap safety, lifecycle removal, and end-to-end verification

---

## Project Purpose & Safety Architecture

**RaviOS** is designed for native Ubuntu development and bare-metal dual-boot deployment on Linux hosts without disturbing existing operating systems or bootloaders[cite: 2].

* **Non-Destructive Dual-Boot:** Existing Ubuntu partitions (`nvme0n1p1`–`p4`), Ubuntu EFI files (`\EFI\ubuntu\shimx64.efi`), and existing boot entries remain untouched; RaviOS allocates contiguous unallocated space (`nvme0n1p5`–`p9`)[cite: 2].
* **Identity-Bound Operations:** Every disk, state, and boot operation binds to `artifacts/install-identity-<uuid>.json` and verifies `PARTUUID` + `PARTLABEL` (`RAVIOS-<id8>-*`)[cite: 2].
* **Fail-Closed & Token-Gated Mutations:** Destructive or state-changing actions require explicit confirmation tokens (`YES-WRITE-PARTITIONS`, `YES-WRITE-PAYLOAD`, `YES-WRITE-BOOT-ENTRY`, `YES-CONFIGURE-IMMUTABLE-STATE`, `YES-CONFIGURE-DOCKER-DATA`, `YES-STAGE-AB-SLOT`, `YES-INITIALIZE-AB-STATE`, `YES-UPDATE-AB-BOOT-STATE`, `YES-EVALUATE-SWAP-SAFETY`, `YES-REMOVE-RAVIOS-INSTALL`) and fail closed if required partitions or identifiers are missing or mismatched[cite: 2].

---

## 1. Repository Navigation and Script Permissions

```bash
cd ~/Desktop/RaviOS
find . -type f -name "*.sh" -exec chmod +x {} \;

```

* **`cd ~/Desktop/RaviOS`**: Sets the working directory to the RaviOS repository root so relative script and artifact paths resolve consistently.
* **`find . -type f -name "*.sh" -exec chmod +x {} \;`**: Makes all shell scripts in the repository executable.

---

## 2. Installer Payload Packaging and Validation (Phase 2)

```bash
./scripts/package-install-payload.sh
./scripts/validate-install-payload.sh artifacts/install-payload-*

```

* **`./scripts/package-install-payload.sh`**: Builds an installable payload under `artifacts/` containing `rootfs.ext4`, `efi/`, `manifest.json`, and checksums.
* **`./scripts/validate-install-payload.sh artifacts/install-payload-*`**: Verifies manifest structure, required files, `rootfs` SHA-256 hash, and `SHA256SUMS` before any disk write.

---

## 3. Disk Discovery and Partition Planning (Phase 3)

```bash
./scripts/discover-disks.sh list
./scripts/discover-disks.sh show /dev/nvme0n1
./scripts/discover-disks.sh plan /dev/nvme0n1 --size 8G
./scripts/discover-disks.sh plan /dev/nvme0n1 --max

```

* **`./scripts/discover-disks.sh list` & `show**`: Inspect block devices, partitions, and contiguous unallocated space in read-only mode.
* **`./scripts/discover-disks.sh plan /dev/nvme0n1 --size 8G | --max`**: Plans RaviOS partitions inside contiguous unallocated space without shrinking, moving, or altering existing partitions.

---

## 4. Loop Testing, Partition Creation, and Payload Install (Phases 4 & 4b)

```bash
./scripts/create-ravios-partitions.sh --loop-test --dry-run
./scripts/create-ravios-partitions.sh --loop-test --size 8G
./scripts/create-ravios-partitions.sh --device /dev/nvme0n1 --max --dry-run
./scripts/create-ravios-partitions.sh --device /dev/nvme0n1 --max --confirm-token YES-WRITE-PARTITIONS

./scripts/install-ravios-payload.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json \
  --payload artifacts/install-payload-<id> \
  --dry-run

./scripts/install-ravios-payload.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json \
  --payload artifacts/install-payload-<id> \
  --slot a \
  --confirm-token YES-WRITE-PAYLOAD

```

* Creates RaviOS partitions (`p5`–`p9`), writes `artifacts/install-identity-<uuid>.json` and `/ravios/identity.json`, copies EFI assets safely onto `vfat` EFI, and writes `rootfs.ext4` into target slot `a` (`b` or `both` also supported).

---

## 5. Independent UEFI Boot Registration (Phase 5)

```bash
./scripts/configure-ravios-efi-boot.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json \
  --status

./scripts/configure-ravios-efi-boot.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json \
  --dry-run

./scripts/configure-ravios-efi-boot.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json \
  --confirm-token YES-WRITE-BOOT-ENTRY

```

* Registers an independent `RaviOS (02508018)` UEFI boot entry (`\EFI\BOOT\bootx64.efi` on `p5`) while keeping Ubuntu's EFI files and boot entry intact.

---

## 6. Immutable RootFS and Persistent State (Phase 6)

```bash
./scripts/configure-ravios-immutable-state.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json \
  --status

./scripts/configure-ravios-immutable-state.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json \
  --slot a \
  --confirm-token YES-CONFIGURE-IMMUTABLE-STATE

```

* Validates `rootfs-a` (`p6`), `rootfs-b` (`p7`), and `persistent-state` (`p8`), and prepares `/overlay/{a,b}/{upper,work}`, `/state`, and `/ravios/state-meta.json` on `persistent-state` without writing to immutable RootFS.

---

## 7. Docker Data Integration (Phase 7)

```bash
./scripts/configure-ravios-docker-data.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json \
  --status

./scripts/configure-ravios-docker-data.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json \
  --confirm-token YES-CONFIGURE-DOCKER-DATA

```

* Validates `docker-data` (`p9`) and initializes `/docker` and `/ravios/docker-meta.json` on the dedicated partition with fail-closed behavior (never falling back to RootFS or Ubuntu's Docker directory).

---

## 8. A/B Update, Rollback, and Recovery (Phase 8)

```bash
./scripts/manage-ravios-ab-slot.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json \
  --initialize-state \
  --confirm-token YES-INITIALIZE-AB-STATE

./scripts/manage-ravios-ab-slot.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json \
  --status

./scripts/manage-ravios-ab-slot.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json \
  --recovery-check

./scripts/manage-ravios-ab-slot.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json \
  --confirm-boot \
  --confirm-token YES-UPDATE-AB-BOOT-STATE

```

* Initializes `/ravios/ab-state.json` explicitly and idempotently (`--initialize-state`, token `YES-INITIALIZE-AB-STATE`). The initial active slot A remains unconfirmed (`boot_confirmed: false`, `slot_health.a: unconfirmed`) until a real successful boot is confirmed; no previous-good slot exists initially. Initialization never overwrites existing state. Rollback is refused until a distinct previously confirmed healthy slot exists. The script also supports staging (`--stage-slot`) and recovery checks (`--recovery-check`).

---

## 9. Swap and Hibernation Safety (Phase 9)

```bash
./scripts/check-ravios-swap-safety.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json \
  --status

./scripts/check-ravios-swap-safety.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json \
  --confirm-token YES-EVALUATE-SWAP-SAFETY

```

* Evaluates swap devices conservatively (`allow_swap_reuse: false`, `no_swap_supported: true`) due to non-universal hibernation detection and records `/ravios/swap-safety.json` without modifying swap or other OS partitions.

---

## 10. Lifecycle Removal & End-to-End Verification (Phases 10 & 11)

```bash
./scripts/manage-ravios-lifecycle.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json \
  --status

./scripts/manage-ravios-lifecycle.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json \
  --uninstall \
  --dry-run

./scripts/verify-ravios-end-to-end.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json

```

* `manage-ravios-lifecycle.sh` previews or executes scoped removal of only partitions and UEFI boot entries belonging to `install_id` (behind `YES-REMOVE-RAVIOS-INSTALL`), leaving Ubuntu intact.
* `verify-ravios-end-to-end.sh` runs a read-only end-to-end check across all identity-bound partitions, EFI files, Phase 6–9 metadata, Docker data, and UEFI boot entries.

---

## 11. Final Completion Checklist (Phases 2–11)

* [x] Payload packaged and validated (`Phase 2`).
* [x] Contiguous unallocated space planned and partitioned on `nvme0n1` (`p5`–`p9`) with Ubuntu untouched (`Phases 3–4b`).
* [x] Independent UEFI boot entry registered for RaviOS alongside Ubuntu (`Phase 5`).
* [x] Immutable RootFS slots and `persistent-state` overlay/state metadata configured (`Phase 6`).
* [x] Dedicated `docker-data` partition initialized with fail-closed policy (`Phase 7`).
* [x] A/B slot state, rollback/confirmation logic, and recovery readiness verified (`Phase 8`).
* [x] Conservative swap/hibernation safety policy evaluated and recorded (`Phase 9`).
* [x] Scoped lifecycle removal (`--status` and `--uninstall --dry-run`) and Phase 11 end-to-end verification (`Overall status: PASS`) completed (`Phases 10–11`).
