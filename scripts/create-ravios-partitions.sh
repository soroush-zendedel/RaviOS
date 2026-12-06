#!/usr/bin/env bash
# RaviOS Phase 4 — create RaviOS partition set + installation identity.
#
# SAFE DEFAULT: --loop-test writes only to a sparse file under artifacts/
# Real block devices require --confirm-token YES-WRITE-PARTITIONS
#
# Usage:
#   ./scripts/create-ravios-partitions.sh --loop-test
#   ./scripts/create-ravios-partitions.sh --loop-test --size 8G
#   ./scripts/create-ravios-partitions.sh --device /dev/nvme0n1 --max --dry-run
#   ./scripts/create-ravios-partitions.sh --device /dev/nvme0n1 --max --confirm-token YES-WRITE-PARTITIONS
#
set -Eeuo pipefail

PROJECT_ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$PROJECT_ROOT"
ARTIFACTS="$PROJECT_ROOT/artifacts"
mkdir -p "$ARTIFACTS"

ALIGN_MiB=1
PROV_EFI_MiB=256
PROV_ROOTFS_EACH_MiB=2048
PROV_STATE_MiB=512
PROV_MIN_DOCKER_MiB=1024
PROV_MIN_TOTAL_MiB=$((PROV_EFI_MiB + 2 * PROV_ROOTFS_EACH_MiB + PROV_STATE_MiB + PROV_MIN_DOCKER_MiB))

die() { echo "ERROR: $*" >&2; exit "${2:-1}"; }
info() { echo "$*"; }
need_cmd() { command -v "$1" >/dev/null 2>&1 || die "missing command: $1 (install util-linux / dosfstools / e2fsprogs)"; }

MODE=""          # loop | device
DEVICE=""
SIZE_ARG=""
USE_MAX=0
DRY_RUN=0
CONFIRM_TOKEN=""
LOOP_SIZE_DEFAULT="8G"

usage() {
  sed -n '1,16p' "$0" | tail -n +2
  exit 2
}

bytes_from_size() {
  local s="${1^^}"
  if [[ "$s" =~ ^([0-9]+)([KMGT]I?B?)?$ ]]; then
    local n="${BASH_REMATCH[1]}"
    local u="${BASH_REMATCH[2]:-}"
    case "$u" in
      "" ) echo "$n" ;;
      K|KB) echo $((n * 1000)) ;;
      KI|KIB) echo $((n * 1024)) ;;
      M|MB) echo $((n * 1000 * 1000)) ;;
      MI|MIB) echo $((n * 1024 * 1024)) ;;
      G|GB) echo $((n * 1000 * 1000 * 1000)) ;;
      GI|GIB) echo $((n * 1024 * 1024 * 1024)) ;;
      T|TB) echo $((n * 1000 * 1000 * 1000 * 1000)) ;;
      TI|TIB) echo $((n * 1024 * 1024 * 1024 * 1024)) ;;
      *) die "bad size: $1" 2 ;;
    esac
  else
    die "bad size: $1" 2
  fi
}

human_bytes() {
  local b="$1"
  if (( b >= 1024*1024*1024 )); then echo "$((b/1024/1024/1024)).$(( (b/1024/1024) % 1024 * 100 / 1024 )) GiB"
  elif (( b >= 1024*1024 )); then echo "$((b/1024/1024)) MiB"
  else echo "$b B"
  fi
}

gen_uuid() {
  if command -v uuidgen >/dev/null 2>&1; then
    uuidgen -r
  else
    cat /proc/sys/kernel/random/uuid
  fi
}

# --- parse args ---
while [[ $# -gt 0 ]]; do
  case "$1" in
    --loop-test) MODE=loop; shift ;;
    --device) MODE=device; DEVICE="${2:-}"; shift 2 ;;
    --size) SIZE_ARG="${2:-}"; shift 2 ;;
    --max) USE_MAX=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --confirm-token) CONFIRM_TOKEN="${2:-}"; shift 2 ;;
    -h|--help) usage ;;
    *) die "unknown option: $1" 2 ;;
  esac
done

[[ -n "$MODE" ]] || die "specify --loop-test or --device /dev/DISK" 2
if [[ "$USE_MAX" -eq 1 && -n "$SIZE_ARG" ]]; then
  die "use either --max or --size, not both" 2
fi

need_cmd lsblk
need_cmd sfdisk
need_cmd mkfs.vfat
need_cmd mkfs.ext4
need_cmd blkid

# ---------- loop-test path (entire disk image is the RaviOS layout) ----------
run_loop_test() {
  local size_h="${SIZE_ARG:-$LOOP_SIZE_DEFAULT}"
  local size_b
  size_b="$(bytes_from_size "$size_h")"
  local min_b=$((PROV_MIN_TOTAL_MiB * 1024 * 1024))
  (( size_b >= min_b )) || die "loop size $(human_bytes "$size_b") < minimum $(human_bytes "$min_b")" 4

  local install_id id8 img
  install_id="$(gen_uuid)"
  id8="$(echo "$install_id" | tr -d '-' | cut -c1-8 | tr 'a-f' 'A-F')"
  img="$ARTIFACTS/ravios-phase4-loop-${id8}.img"

  info "=== Phase 4 loop-test ==="
  info "  image:      $img"
  info "  size:       $(human_bytes "$size_b")"
  info "  install_id: $install_id"
  info "  PARTLABEL prefix: RAVIOS-${id8}-*"
  info ""

  local sector=512
  local align=$((ALIGN_MiB * 1024 * 1024 / sector))
  local total_sectors=$((size_b / sector))
  # leave 33 sectors at end for GPT backup roughly; use aligned usable
  local usable_end=$(( (total_sectors - 34) / align * align ))
  local start=$align

  alloc_mib() { echo $(( $1 * 1024 * 1024 / sector )); }
  local efi_s root_s state_s used docker_s
  efi_s="$(alloc_mib "$PROV_EFI_MiB")"
  root_s="$(alloc_mib "$PROV_ROOTFS_EACH_MiB")"
  state_s="$(alloc_mib "$PROV_STATE_MiB")"
  used=$((efi_s + 2 * root_s + state_s))
  docker_s=$((usable_end - start - used))
  (( docker_s >= $(alloc_mib "$PROV_MIN_DOCKER_MiB") )) || die "loop image too small for docker-data floor" 4

  local p=$start
  local efi_start=$p; p=$((p + efi_s))
  local roota_start=$p; p=$((p + root_s))
  local rootb_start=$p; p=$((p + root_s))
  local state_start=$p; p=$((p + state_s))
  local docker_start=$p

  info "Provisional layout (sectors):"
  info "  EFI     start=$efi_start size=$efi_s"
  info "  ROOTA   start=$roota_start size=$root_s"
  info "  ROOTB   start=$rootb_start size=$root_s"
  info "  STATE   start=$state_start size=$state_s"
  info "  DOCKER  start=$docker_start size=$docker_s"
  info ""

  if [[ "$DRY_RUN" -eq 1 ]]; then
    info "DRY-RUN: no file created."
    return 0
  fi

  info "Creating sparse image..."
  rm -f "$img"
  truncate -s "$size_b" "$img"

  info "Writing GPT via sfdisk..."
  # type codes: U=EFI, L=linux
  sfdisk "$img" <<SFDISK
label: gpt
unit: sectors

start=${efi_start}, size=${efi_s}, type=U, name="RAVIOS-${id8}-EFI"
start=${roota_start}, size=${root_s}, type=L, name="RAVIOS-${id8}-ROOTA"
start=${rootb_start}, size=${root_s}, type=L, name="RAVIOS-${id8}-ROOTB"
start=${state_start}, size=${state_s}, type=L, name="RAVIOS-${id8}-STATE"
start=${docker_start}, size=${docker_s}, type=L, name="RAVIOS-${id8}-DOCKER"
SFDISK

  info "Attaching loop device..."
  local loop
  loop="$(sudo losetup -fP --show "$img")"
  info "  loop: $loop"
  # wait for partitions
  sleep 1
  sudo partprobe "$loop" 2>/dev/null || true
  sleep 1

  # partition nodes: loopXp1..p5
  local p1="${loop}p1" p2="${loop}p2" p3="${loop}p3" p4="${loop}p4" p5="${loop}p5"
  if [[ ! -b "$p1" ]]; then
    # some systems use loopX + p without partition support naming
    p1="${loop}p1"; p2="${loop}p2"; p3="${loop}p3"; p4="${loop}p4"; p5="${loop}p5"
  fi
  for n in 1 2 3 4 5; do
    [[ -b "${loop}p$n" ]] || die "missing partition node ${loop}p$n — is loop partition scanning enabled?"
  done

  info "Formatting filesystems..."
  sudo mkfs.vfat -F32 -n "RAVIOS-EFI" "$p1"
  sudo mkfs.ext4 -F -L "RAVIOS-ROOTA" "$p2"
  sudo mkfs.ext4 -F -L "RAVIOS-ROOTB" "$p3"
  sudo mkfs.ext4 -F -L "RAVIOS-STATE" "$p4"
  sudo mkfs.ext4 -F -L "RAVIOS-DOCKER" "$p5"

  # Collect IDs
  read_partuuid() { lsblk -n -o PARTUUID "$1" 2>/dev/null | head -n1; }
  read_fsuuid() { blkid -s UUID -o value "$1" 2>/dev/null || true; }
  read_plabel() { lsblk -n -o PARTLABEL "$1" 2>/dev/null | head -n1; }

  local pu1 pu2 pu3 pu4 pu5 fu1 fu2 fu3 fu4 fu5
  pu1="$(read_partuuid "$p1")"; fu1="$(read_fsuuid "$p1")"
  pu2="$(read_partuuid "$p2")"; fu2="$(read_fsuuid "$p2")"
  pu3="$(read_partuuid "$p3")"; fu3="$(read_fsuuid "$p3")"
  pu4="$(read_partuuid "$p4")"; fu4="$(read_fsuuid "$p4")"
  pu5="$(read_partuuid "$p5")"; fu5="$(read_fsuuid "$p5")"

  # Identity on host
  local idfile="$ARTIFACTS/install-identity-${install_id}.json"
  local created
  created="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  cat > "$idfile" << JSON
{
  "identity_version": 1,
  "install_id": "${install_id}",
  "created_at": "${created}",
  "architecture": "x86_64",
  "mode": "loop-test",
  "disk_image": "${img}",
  "loop_device": "${loop}",
  "partition_roles": ["efi", "rootfs-a", "rootfs-b", "persistent-state", "docker-data"],
  "partitions": {
    "efi": {
      "device": "${p1}",
      "partlabel": "RAVIOS-${id8}-EFI",
      "partuuid": "${pu1}",
      "fsuuid": "${fu1}",
      "size_bytes": $((efi_s * sector))
    },
    "rootfs-a": {
      "device": "${p2}",
      "partlabel": "RAVIOS-${id8}-ROOTA",
      "partuuid": "${pu2}",
      "fsuuid": "${fu2}",
      "size_bytes": $((root_s * sector))
    },
    "rootfs-b": {
      "device": "${p3}",
      "partlabel": "RAVIOS-${id8}-ROOTB",
      "partuuid": "${pu3}",
      "fsuuid": "${fu3}",
      "size_bytes": $((root_s * sector))
    },
    "persistent-state": {
      "device": "${p4}",
      "partlabel": "RAVIOS-${id8}-STATE",
      "partuuid": "${pu4}",
      "fsuuid": "${fu4}",
      "size_bytes": $((state_s * sector))
    },
    "docker-data": {
      "device": "${p5}",
      "partlabel": "RAVIOS-${id8}-DOCKER",
      "partuuid": "${pu5}",
      "fsuuid": "${fu5}",
      "size_bytes": $((docker_s * sector))
    }
  },
  "notes": {
    "uuid_policy": "All PARTUUID and filesystem UUIDs generated at install time.",
    "ubuntu": "Loop-test does not touch physical Ubuntu partitions."
  }
}
JSON

  # Also place identity on EFI volume
  local mnt
  mnt="$(mktemp -d)"
  sudo mount "$p1" "$mnt"
  sudo mkdir -p "$mnt/ravios"
  sudo cp "$idfile" "$mnt/ravios/identity.json"
  sudo umount "$mnt"
  rmdir "$mnt"

  info ""
  info "=== Verification ==="
  lsblk -o NAME,SIZE,FSTYPE,LABEL,PARTLABEL,PARTUUID "$loop"
  info ""
  info "Identity written:"
  info "  host: $idfile"
  info "  efi:  ${p1} → /ravios/identity.json"
  info ""
  info "Loop device left attached: $loop"
  info "Detach when done:  sudo losetup -d $loop"
  info "Image file:        $img"
  info ""
  info "Phase 4 loop-test completed successfully."
}

# ---------- real device: dry-run or gated write ----------
run_device() {
  local name
  name="$(basename "$DEVICE")"
  [[ -b "/dev/$name" ]] || die "not a block device: $DEVICE" 3
  lsblk -dn -o TYPE "/dev/$name" 2>/dev/null | grep -qx disk || die "not a whole-disk path: $DEVICE" 3

  info "=== Phase 4 device mode ==="
  info "  kernel: /dev/$name"
  if lsblk -n -o MOUNTPOINT "/dev/$name" 2>/dev/null | grep -Eqx '/|/boot/efi'; then
    info "WARNING: this disk hosts the running system (/ and/or /boot/efi)."
  fi

  if [[ "$DRY_RUN" -eq 1 ]]; then
    info "DRY-RUN only. Suggest using Phase 3 planner first:"
    info "  ./scripts/discover-disks.sh plan /dev/$name --max"
    info "Real writes are not implemented in this prototype beyond loop-test."
    info "Next micro-step after loop success: implement free-extent sfdisk append for real disks."
    return 0
  fi

  if [[ "$CONFIRM_TOKEN" != "YES-WRITE-PARTITIONS" ]]; then
    die "refusing to write real disks. Re-run with --dry-run, or after loop-test success implement real-disk path with --confirm-token YES-WRITE-PARTITIONS" 2
  fi

  die "real-disk partition write is intentionally not enabled in this Phase 4 deliverable. Complete --loop-test first; real-disk append will be a follow-up patch." 2
}

case "$MODE" in
  loop) run_loop_test ;;
  device) run_device ;;
  *) die "internal mode error" ;;
esac
