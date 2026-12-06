#!/usr/bin/env bash
# RaviOS Phase 4 / 4b — create RaviOS partition set + installation identity.
#
# SAFE DEFAULT: --loop-test writes only to a sparse file under artifacts/
# Real block devices require --confirm-token YES-WRITE-PARTITIONS
#
# Usage:
#   ./scripts/create-ravios-partitions.sh --loop-test
#   ./scripts/create-ravios-partitions.sh --loop-test --size 8G
#   ./scripts/create-ravios-partitions.sh --device /dev/nvme0n1 --max --dry-run
#   ./scripts/create-ravios-partitions.sh --device /dev/nvme0n1 --max --confirm-token YES-WRITE-PARTITIONS
#   ./scripts/create-ravios-partitions.sh --device /dev/nvme0n1 --size 24G --extent 0 --confirm-token YES-WRITE-PARTITIONS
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
EXTENT_IDX=""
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

disk_by_id() {
  local name="$1"
  local link
  for link in /dev/disk/by-id/*; do
    [[ -e "$link" ]] || continue
    if [[ "$(readlink -f "$link")" == "/dev/$name" ]]; then
      # Prefer non-part links
      if [[ "$link" != *-part* ]]; then
        echo "$link"
        return 0
      fi
    fi
  done
  echo "/dev/$name"
}

disk_size_bytes() {
  local name="$1"
  local b
  b="$(lsblk -bnd -o SIZE "/dev/$name" 2>/dev/null | head -n1)"
  [[ -n "$b" ]] || die "cannot read size of /dev/$name" 3
  echo "$b"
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
    --extent) EXTENT_IDX="${2:-}"; shift 2 ;;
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

# ---------- free-extent helpers (same rules as Phase 3 discover-disks) ----------
collect_regions() {
  local name="$1"
  local sector=512
  local tmp
  tmp="$(mktemp)"

  if command -v sfdisk >/dev/null 2>&1; then
    if sfdisk -d "/dev/$name" 2>/dev/null | awk -F'[, =]+' '
      /start=/ {
        st=""; sz="";
        for(i=1;i<=NF;i++){
          if($i=="start") st=$(i+1);
          if($i=="size") sz=$(i+1);
        }
        if(st!="" && sz!="") print st, st+sz;
      }
    ' | sort -n > "$tmp"; then
      if [[ -s "$tmp" ]]; then
        cat "$tmp"
        rm -f "$tmp"
        return 0
      fi
    fi
  fi

  if lsblk -b -n -o NAME,TYPE,START,SIZE "/dev/$name" 2>/dev/null | awk -v sec="$sector" '
    $2=="part" && $3!="" && $4!="" {
      start=$3+0;
      size_bytes=$4+0;
      end=start + int(size_bytes/sec);
      print start, end;
    }
  ' | sort -n > "$tmp"; then
    if [[ -s "$tmp" ]]; then
      cat "$tmp"
      rm -f "$tmp"
      return 0
    fi
  fi

  rm -f "$tmp"
  return 1
}

build_extents() {
  local name="$1"
  local disk_bytes="$2"
  local sector=512
  local disk_sectors=$((disk_bytes / sector))
  local align_sectors=$((ALIGN_MiB * 1024 * 1024 / sector))
  local regions_file out
  regions_file="$(mktemp)"
  out="$(mktemp)"

  if ! collect_regions "$name" > "$regions_file"; then
    rm -f "$regions_file" "$out"
    echo "UNKNOWN"
    return 1
  fi

  local cursor=$align_sectors
  local st en
  while read -r st en; do
    [[ -z "${st:-}" ]] && continue
    if (( st > cursor )); then
      echo "$cursor $st" >> "$out"
    fi
    if (( en > cursor )); then
      cursor=$en
    fi
  done < "$regions_file"
  rm -f "$regions_file"

  local rem=$((cursor % align_sectors))
  if (( rem != 0 )); then
    cursor=$((cursor + (align_sectors - rem)))
  fi
  if (( disk_sectors > cursor )); then
    echo "$cursor $disk_sectors" >> "$out"
  fi

  if [[ ! -s "$out" ]]; then
    rm -f "$out"
    return 0
  fi
  cat "$out"
  rm -f "$out"
  return 0
}

# Globals: starts[] ends[] largest_bytes largest_idx extent_count
load_extent_arrays() {
  local name="$1"
  local disk_bytes="$2"
  local sector=512
  starts=()
  ends=()
  largest_bytes=0
  largest_idx=-1
  extent_count=0

  local ext_file br
  ext_file="$(mktemp)"
  set +e
  build_extents "$name" "$disk_bytes" > "$ext_file"
  br=$?
  set -e
  if [[ $br -ne 0 ]] || grep -qx UNKNOWN "$ext_file"; then
    rm -f "$ext_file"
    return 1
  fi
  local st en i=0 b
  while read -r st en; do
    [[ -z "${st:-}" || "$st" == "UNKNOWN" ]] && continue
    starts+=("$st")
    ends+=("$en")
    b=$(( (en - st) * sector ))
    if (( b > largest_bytes )); then
      largest_bytes=$b
      largest_idx=$i
    fi
    i=$((i + 1))
  done < "$ext_file"
  rm -f "$ext_file"
  extent_count=${#starts[@]}
  if (( extent_count == 0 )); then
    return 2
  fi
  return 0
}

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

  local p1="${loop}p1" p2="${loop}p2" p3="${loop}p3" p4="${loop}p4" p5="${loop}p5"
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

# ---------- real device: dry-run or gated write (Phase 4b) ----------
run_device() {
  local name
  name="$(basename "$DEVICE")"
  [[ -b "/dev/$name" ]] || die "not a block device: $DEVICE" 3
  lsblk -dn -o TYPE "/dev/$name" 2>/dev/null | grep -qx disk || die "not a whole-disk path: $DEVICE (use e.g. /dev/nvme0n1, not a partition)" 3

  local byid disk_bytes sector align_sectors min_bytes
  byid="$(disk_by_id "$name")"
  disk_bytes="$(disk_size_bytes "$name")"
  sector=512
  align_sectors=$((ALIGN_MiB * 1024 * 1024 / sector))
  min_bytes=$((PROV_MIN_TOTAL_MiB * 1024 * 1024))

  info "=== Phase 4b device mode ==="
  info "  kernel: /dev/$name"
  info "  by-id:  $byid"
  info "  size:   $(human_bytes "$disk_bytes")"
  if lsblk -n -o MOUNTPOINT "/dev/$name" 2>/dev/null | grep -Eqx '/|/boot/efi'; then
    info "WARNING: this disk hosts the running system (/ and/or /boot/efi)."
  fi
  # Also warn if any partition is mounted as / or /boot/efi
  if lsblk -n -o MOUNTPOINT "/dev/$name"* 2>/dev/null | grep -Eqx '/|/boot/efi'; then
    info "WARNING: a partition on this disk is mounted as / or /boot/efi."
  fi
  info ""

  # Recompute free extents (fail closed)
  local rc
  set +e
  load_extent_arrays "$name" "$disk_bytes"
  rc=$?
  set -e
  if (( rc == 1 )); then
    die "cannot compute free extents for /dev/$name (try sudo / check permissions). Refusing." 4
  fi
  if (( rc == 2 || extent_count == 0 )); then
    die "no contiguous unallocated extent on /dev/$name — cannot create without resizing (forbidden)" 4
  fi

  info "Eligible free extents:"
  local i
  for i in "${!starts[@]}"; do
    local b=$(( (ends[i] - starts[i]) * sector ))
    info "  extent-$i: $(human_bytes "$b")  sectors [${starts[i]}, ${ends[i]})"
  done
  info ""

  # Select extent + size
  local use want_sectors want
  if [[ -n "$EXTENT_IDX" ]]; then
    use="$EXTENT_IDX"
  else
    use=$largest_idx
  fi
  if [[ -z "$use" || "$use" -lt 0 || "$use" -ge extent_count ]]; then
    die "--extent out of range (0..$((extent_count-1)))" 4
  fi

  if [[ "$USE_MAX" -eq 1 ]]; then
    local ext_bytes=$(( (ends[use] - starts[use]) * sector ))
    want_sectors=$(( (ext_bytes / sector / align_sectors) * align_sectors ))
    want=$((want_sectors * sector))
    if (( want < min_bytes )); then
      die "selected extent is only $(human_bytes "$ext_bytes"); provisional minimum is $(human_bytes "$min_bytes")" 4
    fi
    info "Using --max on extent-$use → aligned install size $(human_bytes "$want")"
  else
    [[ -n "$SIZE_ARG" ]] || die "specify --size N or --max" 2
    want="$(bytes_from_size "$SIZE_ARG")"
    if (( want < min_bytes )); then
      die "requested size $(human_bytes "$want") < provisional minimum $(human_bytes "$min_bytes")" 4
    fi
    local ext_bytes=$(( (ends[use] - starts[use]) * sector ))
    if (( want > ext_bytes )); then
      die "requested size $(human_bytes "$want") exceeds extent-$use ($(human_bytes "$ext_bytes"))" 4
    fi
    want_sectors=$(( (want / sector / align_sectors) * align_sectors ))
    want=$((want_sectors * sector))
    info "Using --size → aligned install size $(human_bytes "$want") on extent-$use"
  fi

  # Layout inside selected extent
  local pos=${starts[use]}
  local plan_end=$((pos + want_sectors))
  if (( plan_end > ends[use] )); then
    die "internal error: plan end exceeds extent (alignment)" 4
  fi

  alloc_mib() { echo $(( $1 * 1024 * 1024 / sector )); }
  local efi_s root_s state_s used docker_s
  efi_s="$(alloc_mib "$PROV_EFI_MiB")"
  root_s="$(alloc_mib "$PROV_ROOTFS_EACH_MiB")"
  state_s="$(alloc_mib "$PROV_STATE_MiB")"
  used=$((efi_s + 2 * root_s + state_s))
  docker_s=$((want_sectors - used))
  if (( docker_s < $(alloc_mib "$PROV_MIN_DOCKER_MiB") )); then
    die "after provisional EFI/rootA/rootB/state, remaining docker slice is too small — increase size" 4
  fi

  local p=$pos
  local efi_start=$p; p=$((p + efi_s))
  local roota_start=$p; p=$((p + root_s))
  local rootb_start=$p; p=$((p + root_s))
  local state_start=$p; p=$((p + state_s))
  local docker_start=$p

  local install_id id8
  install_id="$(gen_uuid)"
  id8="$(echo "$install_id" | tr -d '-' | cut -c1-8 | tr 'a-f' 'A-F')"

  info ""
  info "=== Plan (will only write inside free extent) ==="
  info "  install_id: $install_id"
  info "  PARTLABEL:  RAVIOS-${id8}-*"
  info "  extent:     extent-$use  [${starts[use]}, ${ends[use]})"
  info "  new range:  [$pos, $plan_end)"
  info "  EFI     start=$efi_start size=$efi_s  (~$(human_bytes $((efi_s*sector))))"
  info "  ROOTA   start=$roota_start size=$root_s  (~$(human_bytes $((root_s*sector))))"
  info "  ROOTB   start=$rootb_start size=$root_s  (~$(human_bytes $((root_s*sector))))"
  info "  STATE   start=$state_start size=$state_s  (~$(human_bytes $((state_s*sector))))"
  info "  DOCKER  start=$docker_start size=$docker_s  (~$(human_bytes $((docker_s*sector))))"
  info "  existing partitions: LEFT UNTOUCHED (no resize/move/delete)"
  info ""

  if [[ "$DRY_RUN" -eq 1 ]]; then
    info "DRY-RUN: nothing written. Re-run without --dry-run and with --confirm-token YES-WRITE-PARTITIONS to apply."
    return 0
  fi

  if [[ "$CONFIRM_TOKEN" != "YES-WRITE-PARTITIONS" ]]; then
    die "refusing to write real disks. Use --dry-run, or pass --confirm-token YES-WRITE-PARTITIONS after reviewing the plan." 2
  fi

  info "Writing GPT partition nodes via sfdisk --append (free space only)..."
  # Append five partitions; do not rewrite existing table entries.
  sudo sfdisk --append --no-reread "/dev/$name" <<SFDISK || die "sfdisk --append failed"
start=${efi_start}, size=${efi_s}, type=U, name="RAVIOS-${id8}-EFI"
start=${roota_start}, size=${root_s}, type=L, name="RAVIOS-${id8}-ROOTA"
start=${rootb_start}, size=${root_s}, type=L, name="RAVIOS-${id8}-ROOTB"
start=${state_start}, size=${state_s}, type=L, name="RAVIOS-${id8}-STATE"
start=${docker_start}, size=${docker_s}, type=L, name="RAVIOS-${id8}-DOCKER"
SFDISK

  info "Informing kernel of partition table change..."
  sudo partprobe "/dev/$name" 2>/dev/null || true
  sleep 2
  # udev may rename; wait a moment for by-partlabel
  udevadm settle 2>/dev/null || sleep 1

  # Resolve partition nodes by PARTLABEL (robust across nvme/sd naming)
  resolve_by_partlabel() {
    local label="$1"
    local path
    path="$(lsblk -n -o PATH,PARTLABEL "/dev/$name"* 2>/dev/null | awk -v l="$label" '$2==l {print $1; exit}')"
    if [[ -z "$path" || ! -b "$path" ]]; then
      # fallback: /dev/disk/by-partlabel
      if [[ -b "/dev/disk/by-partlabel/$label" ]]; then
        path="$(readlink -f "/dev/disk/by-partlabel/$label")"
      fi
    fi
    [[ -n "$path" && -b "$path" ]] || return 1
    echo "$path"
  }

  local p1 p2 p3 p4 p5
  p1="$(resolve_by_partlabel "RAVIOS-${id8}-EFI")"   || die "could not resolve EFI partition node after create"
  p2="$(resolve_by_partlabel "RAVIOS-${id8}-ROOTA")" || die "could not resolve ROOTA partition node after create"
  p3="$(resolve_by_partlabel "RAVIOS-${id8}-ROOTB")" || die "could not resolve ROOTB partition node after create"
  p4="$(resolve_by_partlabel "RAVIOS-${id8}-STATE")" || die "could not resolve STATE partition node after create"
  p5="$(resolve_by_partlabel "RAVIOS-${id8}-DOCKER")"|| die "could not resolve DOCKER partition node after create"

  info "  EFI:    $p1"
  info "  ROOTA:  $p2"
  info "  ROOTB:  $p3"
  info "  STATE:  $p4"
  info "  DOCKER: $p5"
  info ""

  info "Formatting filesystems (RaviOS partitions only)..."
  sudo mkfs.vfat -F32 -n "RAVIOS-EFI" "$p1"
  sudo mkfs.ext4 -F -L "RAVIOS-ROOTA" "$p2"
  sudo mkfs.ext4 -F -L "RAVIOS-ROOTB" "$p3"
  sudo mkfs.ext4 -F -L "RAVIOS-STATE" "$p4"
  sudo mkfs.ext4 -F -L "RAVIOS-DOCKER" "$p5"

  read_partuuid() { lsblk -n -o PARTUUID "$1" 2>/dev/null | head -n1; }
  read_fsuuid() { blkid -s UUID -o value "$1" 2>/dev/null || true; }

  local pu1 pu2 pu3 pu4 pu5 fu1 fu2 fu3 fu4 fu5
  pu1="$(read_partuuid "$p1")"; fu1="$(read_fsuuid "$p1")"
  pu2="$(read_partuuid "$p2")"; fu2="$(read_fsuuid "$p2")"
  pu3="$(read_partuuid "$p3")"; fu3="$(read_fsuuid "$p3")"
  pu4="$(read_partuuid "$p4")"; fu4="$(read_fsuuid "$p4")"
  pu5="$(read_partuuid "$p5")"; fu5="$(read_fsuuid "$p5")"

  local idfile="$ARTIFACTS/install-identity-${install_id}.json"
  local created
  created="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  cat > "$idfile" << JSON
{
  "identity_version": 1,
  "install_id": "${install_id}",
  "created_at": "${created}",
  "architecture": "x86_64",
  "mode": "device",
  "disk_by_id": "${byid}",
  "disk_kernel": "/dev/${name}",
  "extent_index": ${use},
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
    "ubuntu": "Ubuntu partitions were not modified by this installation."
  }
}
JSON

  local mnt
  mnt="$(mktemp -d)"
  sudo mount "$p1" "$mnt"
  sudo mkdir -p "$mnt/ravios"
  sudo cp "$idfile" "$mnt/ravios/identity.json"
  sudo umount "$mnt"
  rmdir "$mnt"

  info ""
  info "=== Verification ==="
  lsblk -o NAME,SIZE,FSTYPE,LABEL,PARTLABEL,PARTUUID "/dev/$name"
  info ""
  info "Identity written:"
  info "  host: $idfile"
  info "  efi:  ${p1} → /ravios/identity.json"
  info ""
  info "Phase 4b partition creation completed successfully."
  info "Next: install Phase 2 payload with:"
  info "  ./scripts/install-ravios-payload.sh --identity $idfile --payload artifacts/install-payload-*"
}

case "$MODE" in
  loop) run_loop_test ;;
  device) run_device ;;
  *) die "internal mode error" ;;
esac
