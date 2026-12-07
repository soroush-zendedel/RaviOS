#!/usr/bin/env bash
# =============================================================================
# RaviOS One-Click Setup
# =============================================================================
# Interactive driver:
#   - First install (free space → partitions → payload → EFI)
#   - OS-style A/B update (rewrite inactive RootFS slot only, update GRUB)
#   - Uninstall / status / build-only
#
# After success you typically only reboot (and pick RaviOS in firmware if needed).
#
# Safety:
#   - No disk writes without interactive "yes"
#   - Underlying scripts still require their confirm tokens
#   - Ubuntu partitions are never resized/deleted by this flow
#
# Usage (Ubuntu host + Docker, from project root):
#   sudo ./scripts/ravios-oneclick.sh
#   sudo ./scripts/ravios-oneclick.sh --status
#   sudo ./scripts/ravios-oneclick.sh --build-only
#   sudo ./scripts/ravios-oneclick.sh --update          # A/B inactive slot only
#   sudo ./scripts/ravios-oneclick.sh --install-only    # full install on free space
#   sudo ./scripts/ravios-oneclick.sh --uninstall
# =============================================================================
set -Eeuo pipefail

PROJECT_ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$PROJECT_ROOT"
ARTIFACTS="$PROJECT_ROOT/artifacts"
SCRIPTS="$PROJECT_ROOT/scripts"
mkdir -p "$ARTIFACTS"

die()  { echo "ERROR: $*" >&2; exit "${2:-1}"; }
info() { echo "→ $*"; }
ok()   { echo "✓ $*"; }
warn() { echo "WARNING: $*" >&2; }
hdr()  { echo; echo "======== $* ========"; echo; }

need_cmd() { command -v "$1" >/dev/null 2>&1 || die "missing command: $1"; }

ask_yes() {
  local prompt="$1" ans
  while true; do
    read -r -p "$prompt [yes/no]: " ans
    case "${ans,,}" in
      yes|y) return 0 ;;
      no|n)  return 1 ;;
      *) echo "Please type yes or no." ;;
    esac
  done
}

MODE="menu"   # menu | full | build-only | install-only | update | status | uninstall
while [[ $# -gt 0 ]]; do
  case "$1" in
    --build-only)   MODE="build-only"; shift ;;
    --install-only) MODE="install-only"; shift ;;
    --update)       MODE="update"; shift ;;
    --status)       MODE="status"; shift ;;
    --uninstall)    MODE="uninstall"; shift ;;
    --full)         MODE="full"; shift ;;
    -h|--help)
      sed -n '1,28p' "$0" | tail -n +2
      exit 0
      ;;
    *) die "unknown option: $1 (try --help)" 2 ;;
  esac
done

need_cmd docker
need_cmd python3
need_cmd lsblk
need_cmd blkid

if [[ "$(id -u)" -ne 0 ]]; then
  die "Run with sudo. Example: sudo $0"
fi

run_as_user() {
  if [[ "$(id -u)" -eq 0 && -n "${SUDO_USER:-}" ]]; then
    sudo -u "$SUDO_USER" -H -- "$@"
  else
    "$@"
  fi
}

# ---------------------------------------------------------------------------
# Discovery helpers
# ---------------------------------------------------------------------------
list_ravios_identities() {
  find "$ARTIFACTS" -maxdepth 1 -type f -name 'install-identity-*.json' 2>/dev/null | sort
}

find_live_ravios_partlabels() {
  lsblk -nrpo NAME,PARTLABEL 2>/dev/null | awk '
    $2 ~ /^RAVIOS-[0-9A-Fa-f]+-(EFI|ROOTA|ROOTB|STATE|DOCKER)$/ { print $1, $2 }
  '
}

ravios_seems_installed() {
  local live idf
  live="$(find_live_ravios_partlabels)"
  idf="$(latest_identity)"
  [[ -n "$live" && -n "$idf" && -f "$idf" ]]
}

find_best_free_disk() {
  local min_bytes=$((6 * 1024 * 1024 * 1024))
  python3 - "$min_bytes" <<'PY'
import json, subprocess, sys
min_b = int(sys.argv[1])
out = subprocess.check_output(["lsblk", "-J", "-b", "-o", "NAME,TYPE,SIZE"], text=True)
data = json.loads(out)
disks = {}
for d in data.get("blockdevices", []):
    if d.get("type") != "disk":
        continue
    name = d["name"]
    size = int(d.get("size") or 0)
    free = 0
    try:
        j = subprocess.check_output(["sfdisk", "--json", f"/dev/{name}"], text=True, stderr=subprocess.DEVNULL)
        sj = json.loads(j)
        table = sj.get("partitiontable", {})
        sector = int(table.get("sectorsize") or 512)
        last = 0
        for p in table.get("partitions") or []:
            start = int(p.get("start") or 0)
            sz = int(p.get("size") or 0)
            last = max(last, start + sz)
        total_sectors = int(table.get("lastlba") or table.get("sectors") or 0)
        if total_sectors <= 0:
            total_sectors = size // sector
        free = max(0, (total_sectors - last) * sector)
    except Exception:
        free = 0
    if free >= min_b:
        disks[name] = (free, size)
for name, (free, size) in sorted(disks.items(), key=lambda x: -x[1][0]):
    print(f"{name}\t{free}\t{size}")
PY
}

latest_payload_dir() {
  find "$ARTIFACTS" -maxdepth 1 -type d -name 'install-payload-*' 2>/dev/null | sort | tail -n1
}

latest_identity() {
  list_ravios_identities | tail -n1
}


# ---------------------------------------------------------------------------
# Interactive payload picker / cleanup (host)
# ---------------------------------------------------------------------------
list_payloads() {
  find "$ARTIFACTS" -maxdepth 1 -type d -name 'install-payload-*' 2>/dev/null | sort
}

payload_label() {
  local d="$1"
  local sz="?"
  [[ -f "$d/rootfs.ext4" ]] && sz="$(du -h "$d/rootfs.ext4" 2>/dev/null | awk '{print $1}')"
  local when
  when="$(basename "$d" | sed 's/install-payload-//')"
  echo "$when  rootfs=$sz  ($d)"
}

pick_payload() {
  # Sets PICKED_PAYLOAD or returns 1. Prompts go to stderr so $(ensure_payload) is clean.
  local -a dirs=()
  local d i=0
  while IFS= read -r d; do
    [[ -n "$d" && -f "$d/rootfs.ext4" ]] || continue
    dirs+=("$d")
  done < <(list_payloads)

  if [[ "${#dirs[@]}" -eq 0 ]]; then
    warn "No install-payload-* with rootfs.ext4 under artifacts/"
    return 1
  fi

  if [[ "${#dirs[@]}" -eq 1 ]]; then
    PICKED_PAYLOAD="${dirs[0]}"
    ok "Only one payload: $PICKED_PAYLOAD" >&2
    return 0
  fi

  echo "Available payloads (newest last):" >&2
  local idx
  for idx in "${!dirs[@]}"; do
    i=$((idx + 1))
    echo "  $i) $(payload_label "${dirs[$idx]}")" >&2
  done
  echo "  $(( ${#dirs[@]} + 1 ))) Cancel" >&2
  local choice
  read -r -p "Select payload [1-$(( ${#dirs[@]} + 1 ))] (default ${#dirs[@]}): " choice
  choice="${choice:-${#dirs[@]}}"
  if [[ "$choice" == "$(( ${#dirs[@]} + 1 ))" ]]; then
    return 1
  fi
  [[ "$choice" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= ${#dirs[@]} )) || return 1
  PICKED_PAYLOAD="${dirs[$((choice - 1))]}"
  ok "Selected: $PICKED_PAYLOAD" >&2
  return 0
}

cleanup_old_payloads() {
  hdr "Clean up old payloads"
  local -a dirs=()
  local d
  while IFS= read -r d; do
    [[ -n "$d" ]] || continue
    dirs+=("$d")
  done < <(list_payloads)

  if [[ "${#dirs[@]}" -le 1 ]]; then
    info "Nothing to clean (0 or 1 payload)."
    return 0
  fi

  echo "Payloads:"
  local idx i
  for idx in "${!dirs[@]}"; do
    i=$((idx + 1))
    echo "  $i) $(payload_label "${dirs[$idx]}")"
  done
  echo
  echo "  a) Delete all except the newest"
  echo "  b) Pick one to delete"
  echo "  c) Cancel"
  local choice
  read -r -p "Choice [a/b/c]: " choice
  case "$choice" in
    a|A)
      local newest="${dirs[-1]}"
      if ! ask_yes "Delete all payloads except newest ($(basename "$newest"))?"; then
        return 0
      fi
      for d in "${dirs[@]}"; do
        [[ "$d" == "$newest" ]] && continue
        info "Removing $d"
        rm -rf "$d"
      done
      ok "Cleanup done"
      ;;
    b|B)
      read -r -p "Number to delete: " n
      [[ "$n" =~ ^[0-9]+$ ]] && (( n >= 1 && n <= ${#dirs[@]} )) || { warn "bad number"; return 1; }
      d="${dirs[$((n-1))]}"
      if ask_yes "Delete $d ?"; then
        rm -rf "$d"
        ok "Deleted"
      fi
      ;;
    *) info "Cancelled" ;;
  esac
}


human() {
  local b="$1"
  if (( b >= 1024*1024*1024 )); then
    echo "$((b/1024/1024/1024)) GiB"
  elif (( b >= 1024*1024 )); then
    echo "$((b/1024/1024)) MiB"
  else
    echo "$b B"
  fi
}

# Read active slot from manage-ravios-ab-slot --status (JSON blob in output)
get_active_slot() {
  local idf="$1"
  local out active
  out="$("$SCRIPTS/manage-ravios-ab-slot.sh" --identity "$idf" --status 2>/dev/null || true)"
  active="$(printf '%s\n' "$out" | python3 -c '
import sys, json, re
text = sys.stdin.read()
# Find last JSON object in output
start = text.rfind("{")
if start < 0:
    print("a")
    raise SystemExit
try:
    # brace match
    depth = 0
    end = None
    for i, ch in enumerate(text[start:]):
        if ch == "{": depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                end = start + i + 1
                break
    blob = text[start:end] if end else text[start:]
    d = json.loads(blob)
    print(d.get("active_slot") or "a")
except Exception:
    print("a")
' 2>/dev/null || echo a)"
  case "$active" in
    a|b) echo "$active" ;;
    *) echo "a" ;;
  esac
}

inactive_of() {
  case "$1" in
    a) echo b ;;
    b) echo a ;;
    *) echo b ;;
  esac
}

ensure_payload() {
  # Interactive when multiple payloads exist; prints path on stdout
  local payload
  if pick_payload 2>/dev/null; then
    echo "$PICKED_PAYLOAD"
    return 0
  fi
  payload="$(latest_payload_dir)"
  if [[ -n "$payload" && -f "$payload/rootfs.ext4" ]]; then
    echo "$payload"
    return 0
  fi
  return 1
}

# ---------------------------------------------------------------------------
# Status
# ---------------------------------------------------------------------------
do_status() {
  hdr "RaviOS status"
  info "Project: $PROJECT_ROOT"
  echo
  docker info >/dev/null 2>&1 && ok "Docker engine reachable" || warn "Docker not reachable"
  docker ps --format '  container: {{.Names}} ({{.Status}})' --filter name=ravios-dev 2>/dev/null || true
  echo
  info "Identities:"
  local idf any=0
  while IFS= read -r idf; do
    any=1
    python3 - "$idf" <<'PY' 2>/dev/null || echo "  $idf"
import json,sys
p=sys.argv[1]
d=json.load(open(p))
print(f"  {p}")
print(f"    install_id: {d.get('install_id')}")
print(f"    disk: {d.get('disk_kernel') or d.get('disk_by_id')}")
parts=d.get("partitions") or {}
for role in ("efi","rootfs-a","rootfs-b","persistent-state","docker-data"):
    pr=parts.get(role) or {}
    print(f"    {role}: PARTUUID={pr.get('partuuid','?')} LABEL={pr.get('partlabel','?')}")
PY
  done < <(list_ravios_identities)
  [[ "$any" -eq 1 ]] || echo "  (none)"
  echo
  info "Live PARTLABELs matching RAVIOS-*:"
  local live
  live="$(find_live_ravios_partlabels)"
  if [[ -n "$live" ]]; then
    echo "$live" | sed 's/^/  /'
  else
    echo "  (none detected)"
  fi
  echo
  idf="$(latest_identity)"
  if [[ -n "$idf" && -f "$idf" && -x "$SCRIPTS/manage-ravios-ab-slot.sh" ]]; then
    info "A/B slot state:"
    "$SCRIPTS/manage-ravios-ab-slot.sh" --identity "$idf" --status 2>/dev/null | sed 's/^/  /' || warn "Could not read A/B state"
  fi
  echo
  info "Payloads:"
  local p
  p="$(latest_payload_dir)"
  if [[ -n "$p" ]]; then
    ok "Latest: $p"
    ls -lh "$p/rootfs.ext4" "$p/efi/bzImage" 2>/dev/null | sed 's/^/  /' || true
  else
    echo "  (no install-payload-* yet)"
  fi
  echo
  info "Free space candidates (≥ ~6 GiB free at end of disk):"
  local name free size
  while IFS=$'\t' read -r name free size; do
    [[ -n "$name" ]] || continue
    echo "  /dev/$name  free≈$(human "$free")  disk=$(human "$size")"
  done < <(find_best_free_disk)
}

# ---------------------------------------------------------------------------
# Build + package
# ---------------------------------------------------------------------------
do_build_and_package() {
  hdr "Build RaviOS (Buildroot via Docker)"
  info "First full build can take a long time."
  if ! ask_yes "Start / continue Buildroot build now?"; then
    die "Build cancelled by user"
  fi
  run_as_user "$PROJECT_ROOT/build.sh" || die "build.sh failed"
  ok "Build finished"

  hdr "Package install payload"
  run_as_user "$SCRIPTS/package-install-payload.sh" || die "package-install-payload.sh failed"
  local payload
  payload="$(latest_payload_dir)"
  [[ -n "$payload" && -d "$payload" ]] || die "No install-payload-* after packaging"
  if [[ -x "$SCRIPTS/validate-install-payload.sh" ]]; then
    run_as_user "$SCRIPTS/validate-install-payload.sh" "$payload" || die "payload validation failed"
  fi
  ok "Payload ready: $payload"
}

maybe_build() {
  if ask_yes "Build + package a fresh payload before continuing?"; then
    do_build_and_package
  else
    info "Using existing payload (if any)."
  fi
}

# ---------------------------------------------------------------------------
# Uninstall
# ---------------------------------------------------------------------------
do_uninstall() {
  hdr "Remove existing RaviOS installation"
  local idf
  idf="$(latest_identity)"
  if [[ -z "$idf" ]]; then
    warn "No install-identity-*.json in artifacts/."
    local live
    live="$(find_live_ravios_partlabels)"
    if [[ -z "$live" ]]; then
      info "No RaviOS partitions found."
      return 0
    fi
    echo "$live"
    warn "Identity missing — refusing automatic wipe."
    return 1
  fi
  info "Using identity: $idf"
  "$SCRIPTS/manage-ravios-lifecycle.sh" --identity "$idf" --status || true
  echo
  if ! ask_yes "Permanently REMOVE this RaviOS install (partitions + boot entry)?"; then
    info "Uninstall cancelled."
    return 1
  fi
  "$SCRIPTS/manage-ravios-lifecycle.sh" \
    --identity "$idf" \
    --uninstall \
    --confirm-token YES-REMOVE-RAVIOS-INSTALL
  ok "Uninstall finished"
}

# ---------------------------------------------------------------------------
# A/B update (OS-style: inactive slot only)
# ---------------------------------------------------------------------------
do_update_ab() {
  hdr "A/B update — inactive RootFS slot only"

  ravios_seems_installed || die "No existing RaviOS install detected (need identity + RAVIOS-* partitions). Use full install instead."

  local idf payload active inactive
  idf="$(latest_identity)"
  [[ -f "$idf" ]] || die "Missing identity JSON"

  if ! payload="$(ensure_payload)"; then
    warn "No payload found."
    if ask_yes "Build + package now?"; then
      do_build_and_package
      payload="$(ensure_payload)" || die "Still no payload after build"
    else
      die "Need a payload directory under artifacts/install-payload-*"
    fi
  else
    ok "Using payload: $payload"
    if ask_yes "Build a newer payload before updating?"; then
      do_build_and_package
      payload="$(ensure_payload)" || die "No payload after build"
    fi
  fi

  # Ensure A/B state exists on persistent-state
  if [[ -x "$SCRIPTS/manage-ravios-ab-slot.sh" ]]; then
    "$SCRIPTS/manage-ravios-ab-slot.sh" --identity "$idf" --initialize-state --confirm-token YES-INITIALIZE-AB-STATE 2>/dev/null || true
    "$SCRIPTS/manage-ravios-ab-slot.sh" --identity "$idf" --status || true
  fi

  active="$(get_active_slot "$idf")"
  inactive="$(inactive_of "$active")"

  echo
  info "Active slot (running / current):  $active"
  info "Inactive slot (will be updated): $inactive"
  info "Identity: $idf"
  info "Payload:  $payload"
  echo
  warn "Docker Data and Persistent State partitions will NOT be touched."
  warn "Only RootFS slot '$inactive' + EFI/GRUB pointer will be updated."
  echo
  if ! ask_yes "Write new system image to slot $inactive and point next boot there?"; then
    die "Update cancelled"
  fi

  # 1) Write rootfs to inactive slot + refresh EFI/kernel + point GRUB at that slot
  hdr "Write payload to slot $inactive (and sync GRUB)"
  "$SCRIPTS/install-ravios-payload.sh" \
    --identity "$idf" \
    --payload "$payload" \
    --slot "$inactive" \
    --confirm-token YES-WRITE-PAYLOAD
  ok "Payload written to slot $inactive"

  # 2) Record A/B metadata: stage + set next active
  if [[ -x "$SCRIPTS/manage-ravios-ab-slot.sh" ]]; then
    hdr "Update A/B boot state"
    # Mark staged health (also re-dd is avoided if we only set-active; stage would rewrite again)
    # Prefer set-active so GRUB-aligned slot becomes the recorded active for next boots.
    "$SCRIPTS/manage-ravios-ab-slot.sh" \
      --identity "$idf" \
      --set-active "$inactive" \
      --confirm-token YES-UPDATE-AB-BOOT-STATE \
      || warn "A/B state update failed (non-fatal if GRUB already points at slot $inactive)"
  fi

  hdr "A/B update DONE"
  ok "Slot $inactive has the new image; GRUB should boot it next."
  echo
  echo "Next steps:"
  echo "  1. Reboot."
  echo "  2. Boot RaviOS (firmware menu if needed)."
  echo "  3. If the new slot is good, you can later confirm it with:"
  echo "       sudo ./scripts/manage-ravios-ab-slot.sh --identity $idf --confirm-boot --confirm-token YES-UPDATE-AB-BOOT-STATE"
  echo "  4. If it fails, boot the other slot / use:"
  echo "       sudo ./scripts/manage-ravios-ab-slot.sh --identity $idf --rollback --confirm-token YES-UPDATE-AB-BOOT-STATE"
  echo
  echo "Active was: $active   Updated: $inactive"
}

# ---------------------------------------------------------------------------
# Full install on free space
# ---------------------------------------------------------------------------
do_install() {
  hdr "Full install — free disk space"

  local payload
  if ! payload="$(ensure_payload)"; then
    if ask_yes "No payload found. Build + package now?"; then
      do_build_and_package
      payload="$(ensure_payload)" || die "No payload after build"
    else
      die "Need artifacts/install-payload-*"
    fi
  else
    ok "Using payload: $payload"
  fi

  local live
  live="$(find_live_ravios_partlabels)"
  if [[ -n "$live" ]]; then
    warn "Existing RaviOS-looking partitions:"
    echo "$live" | sed 's/^/  /'
    echo
    info "Prefer A/B update instead of wiping? Use: sudo $0 --update"
    if ask_yes "Remove existing RaviOS first (full wipe of RaviOS partitions)?"; then
      do_uninstall || die "Uninstall failed or cancelled"
    else
      if ! ask_yes "Continue full install into remaining free space only?"; then
        die "Install cancelled"
      fi
    fi
  fi

  need_cmd sfdisk
  need_cmd mkfs.ext4
  need_cmd mkfs.vfat

  hdr "Select target disk (free space)"
  local candidates i=0
  candidates="$(find_best_free_disk)"
  [[ -n "$candidates" ]] || die "No disk with ≥ ~6 GiB free space at end. Free space or uninstall first."

  echo "Candidates:"
  local -a names=() frees=()
  local name free size
  while IFS=$'\t' read -r name free size; do
    [[ -n "$name" ]] || continue
    i=$((i + 1))
    names+=("$name")
    frees+=("$free")
    echo "  $i) /dev/$name   free≈$(human "$free")   total=$(human "$size")"
  done <<< "$candidates"

  local choice
  if [[ "$i" -eq 1 ]]; then
    choice=1
    info "Only one candidate — /dev/${names[0]}"
  else
    read -r -p "Select disk number [1-$i]: " choice
  fi
  [[ "$choice" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= i )) || die "Invalid selection"
  local disk_dev="/dev/${names[$((choice-1))]}"

  echo
  info "Target: $disk_dev"
  info "Ubuntu partitions will NOT be resized or deleted."
  if ! ask_yes "Create RaviOS partitions on free space of $disk_dev?"; then
    die "Partitioning cancelled"
  fi

  hdr "Create partitions + identity"
  "$SCRIPTS/create-ravios-partitions.sh" \
    --device "$disk_dev" \
    --max \
    --confirm-token YES-WRITE-PARTITIONS

  local identity
  identity="$(latest_identity)"
  [[ -n "$identity" && -f "$identity" ]] || die "No install-identity-*.json produced"
  ok "Identity: $identity"

  hdr "Write payload (rootfs A+B + EFI)"
  if ! ask_yes "Write RootFS/EFI payload now?"; then
    die "Payload install cancelled (partitions exist — identity: $identity)"
  fi
  "$SCRIPTS/install-ravios-payload.sh" \
    --identity "$identity" \
    --payload "$payload" \
    --slot both \
    --confirm-token YES-WRITE-PAYLOAD
  ok "Payload installed"

  if [[ -x "$SCRIPTS/configure-ravios-immutable-state.sh" ]]; then
    hdr "Persistent state"
    if ask_yes "Configure immutable/persistent state partition?"; then
      "$SCRIPTS/configure-ravios-immutable-state.sh" \
        --identity "$identity" \
        --confirm-token YES-CONFIGURE-IMMUTABLE-STATE \
        || warn "immutable-state configure failed (non-fatal)"
    fi
  fi

  if [[ -x "$SCRIPTS/manage-ravios-ab-slot.sh" ]]; then
    "$SCRIPTS/manage-ravios-ab-slot.sh" \
      --identity "$identity" \
      --initialize-state \
      --confirm-token YES-INITIALIZE-AB-STATE \
      || warn "A/B state init skipped/failed"
  fi

  if [[ -x "$SCRIPTS/configure-ravios-docker-data.sh" ]]; then
    hdr "Docker Data"
    if ask_yes "Initialize Docker Data layout?"; then
      "$SCRIPTS/configure-ravios-docker-data.sh" \
        --identity "$identity" \
        --confirm-token YES-CONFIGURE-DOCKER-DATA \
        || warn "docker-data configure reported an error"
    fi
  fi

  hdr "UEFI boot entry"
  if [[ ! -d /sys/firmware/efi/efivars ]]; then
    warn "Not UEFI — skip efibootmgr. Select RaviOS EFI manually in firmware."
  else
    if ask_yes "Register RaviOS in UEFI (Ubuntu stays first by default)?"; then
      "$SCRIPTS/configure-ravios-efi-boot.sh" \
        --identity "$identity" \
        --confirm-token YES-WRITE-BOOT-ENTRY \
        || warn "EFI entry failed — use firmware Boot Menu"
    fi
  fi

  hdr "DONE — full install"
  ok "RaviOS installed."
  echo
  echo "Reboot → choose RaviOS in firmware Boot Menu if needed."
  echo "Identity: $identity"
  echo "Payload:  $payload"
}

# ---------------------------------------------------------------------------
# Interactive menu (default)
# ---------------------------------------------------------------------------
do_menu() {
  do_status
  echo
  hdr "What do you want to do?"
  local installed=0
  ravios_seems_installed && installed=1

  if [[ "$installed" -eq 1 ]]; then
    echo "  1) Update system (A/B — only inactive RootFS slot, like an OS update)"
    echo "  2) Full reinstall on free space (partition + write)"
    echo "  3) Build + package payload only"
    echo "  4) Manage payloads (pick / delete old)"
    echo "  5) Uninstall RaviOS"
    echo "  6) Status only / quit"
    echo
    local c
    read -r -p "Choice [1-6] (default 1): " c
    c="${c:-1}"
    case "$c" in
      1) do_update_ab ;;
      2) maybe_build; do_install ;;
      3) do_build_and_package ;;
      4)
        echo "  p) Pick default payload for next ops (lists only)"
        echo "  d) Delete old payloads"
        read -r -p "Payload action [p/d]: " pa
        case "$pa" in
          p|P) pick_payload || true ;;
          d|D) cleanup_old_payloads ;;
          *) warn "unknown" ;;
        esac
        ;;
      5) do_uninstall ;;
      6) ok "No changes." ;;
      *) die "Invalid choice" ;;
    esac
  else
    echo "  1) Full install on free space (build if needed)"
    echo "  2) Build + package payload only"
    echo "  3) Status only / quit"
    echo
    local c
    read -r -p "Choice [1-3] (default 1): " c
    c="${c:-1}"
    case "$c" in
      1) maybe_build; do_install ;;
      2) do_build_and_package ;;
      3) ok "No changes." ;;
      *) die "Invalid choice" ;;
    esac
  fi
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
case "$MODE" in
  status)       do_status ;;
  build-only)   do_build_and_package ;;
  uninstall)    do_uninstall ;;
  install-only) do_install ;;
  update)       do_update_ab ;;
  full)         maybe_build; do_install ;;
  menu)         do_menu ;;
  *)            die "internal: bad mode $MODE" ;;
esac

ok "Finished ($MODE)."
