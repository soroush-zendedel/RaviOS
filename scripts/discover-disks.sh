#!/usr/bin/env bash
# RaviOS Phase 3 — read-only disk discovery and provisional install planning.
# NEVER writes to partition tables, filesystems, or block devices.
#
# Usage:
#   ./scripts/discover-disks.sh list
#   ./scripts/discover-disks.sh show /dev/nvme0n1
#   ./scripts/discover-disks.sh plan /dev/nvme0n1 --size 24G
#   ./scripts/discover-disks.sh plan /dev/nvme0n1 --max
#   ./scripts/discover-disks.sh plan /dev/nvme0n1 --size 32G --extent 0
#
set -Eeuo pipefail

ALIGN_MiB=1
PROV_EFI_MiB=256
PROV_ROOTFS_EACH_MiB=2048
PROV_STATE_MiB=512
PROV_MIN_DOCKER_MiB=1024
PROV_MIN_TOTAL_MiB=$((PROV_EFI_MiB + 2 * PROV_ROOTFS_EACH_MiB + PROV_STATE_MiB + PROV_MIN_DOCKER_MiB))

die() { echo "ERROR: $*" >&2; exit "${2:-1}"; }
usage() {
  sed -n '1,14p' "$0" | tail -n +2
  exit 2
}

need_cmd() { command -v "$1" >/dev/null 2>&1 || die "missing command: $1" 5; }

bytes_from_size() {
  # Accept: 32G, 32GB, 32GiB, 32M, 32MiB, plain bytes, etc.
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
  if command -v bc >/dev/null 2>&1; then
    if (( b >= 1024*1024*1024 )); then printf "%.2f GiB" "$(echo "$b/1024/1024/1024" | bc -l)"
    elif (( b >= 1024*1024 )); then printf "%.2f MiB" "$(echo "$b/1024/1024" | bc -l)"
    else printf "%d B" "$b"
    fi
  else
    if (( b >= 1024*1024*1024 )); then echo "$((b/1024/1024/1024)) GiB"
    elif (( b >= 1024*1024 )); then echo "$((b/1024/1024)) MiB"
    else echo "$b B"
    fi
  fi
}

# Suggest a CLI size string near max free bytes (prefer GiB floor)
suggest_size_flag() {
  local bytes="$1"
  local gib=$((bytes / 1024 / 1024 / 1024))
  local mib=$((bytes / 1024 / 1024))
  if (( gib >= 1 )); then
    echo "${gib}GiB"
  elif (( mib >= 1 )); then
    echo "${mib}MiB"
  else
    echo "${bytes}"
  fi
}

list_disk_names() {
  lsblk -dn -o NAME,TYPE | awk '$2=="disk"{print $1}'
}

disk_size_bytes() {
  local name="$1"
  cat "/sys/block/$name/size" 2>/dev/null | awk '{print $1 * 512}'
}

disk_by_id() {
  local name="$1" p
  for p in /dev/disk/by-id/*; do
    [[ -e "$p" ]] || continue
    if [[ "$(readlink -f "$p")" == "/dev/$name" ]]; then
      case "$p" in
        *-part*) continue ;;
      esac
      echo "$p"
      return 0
    fi
  done
  echo "/dev/$name"
}

# True if any partition of this disk is mounted on / or /boot/efi
disk_hosts_running_system() {
  local name="$1"
  lsblk -n -o MOUNTPOINT "/dev/$name" 2>/dev/null | grep -qx '/' && return 0
  lsblk -n -o MOUNTPOINT "/dev/$name" 2>/dev/null | grep -qx '/boot/efi' && return 0
  return 1
}

warn_if_system_disk() {
  local name="$1"
  if disk_hosts_running_system "$name"; then
    echo "WARNING: /dev/$name hosts the running system (mounts include / and/or /boot/efi)."
    echo "         Planning is still allowed for free space only; Ubuntu partitions will not be resized."
    echo "         Be certain this is the intended target before any future Phase 4 confirm."
  fi
}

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

print_extent() {
  local idx="$1" start="$2" end="$3" sector="$4"
  local sectors=$((end - start))
  local bytes=$((sectors * sector))
  if (( bytes <= 0 )); then
    return 0
  fi
  echo "  extent-$idx: sectors [$start, $end)  size=$(human_bytes "$bytes") ($bytes bytes)"
}

# Writes "start end" lines of free extents to stdout.
# Echoes UNKNOWN to stdout and returns 1 if layout unreadable.
# Echoes nothing and returns 0 if no free space (fully allocated).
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

# Populate starts[] ends[] arrays; set globals largest_bytes largest_idx extent_count
# Returns 0 ok, 1 unknown, 2 no extents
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

free_space_summary() {
  local name="$1"
  local disk_bytes
  disk_bytes="$(disk_size_bytes "$name")"
  local rc
  set +e
  load_extent_arrays "$name" "$disk_bytes"
  rc=$?
  set -e
  case "$rc" in
    1) echo "free: unknown (could not read layout)" ;;
    2) echo "free extents: 0 (disk fully allocated)" ;;
    0) echo "free extents: $extent_count, largest: $(human_bytes "$largest_bytes")" ;;
  esac
}

show_disk() {
  local dev="$1"
  local name
  name="$(basename "$dev")"
  [[ -b "/dev/$name" ]] || die "not a block device: $dev" 3
  lsblk -dn -o TYPE "/dev/$name" 2>/dev/null | grep -qx disk || die "not a whole disk (use e.g. /dev/nvme0n1 not a partition): $dev" 3

  local size byid model serial pt
  size="$(disk_size_bytes "$name")"
  byid="$(disk_by_id "$name")"
  model="$(cat /sys/block/$name/device/model 2>/dev/null | tr -s ' ' | sed 's/^ //;s/ $//' || true)"
  serial="$(cat /sys/block/$name/device/serial 2>/dev/null | tr -d ' ' || true)"
  pt="$(lsblk -dn -o PTTYPE "/dev/$name" 2>/dev/null || echo unknown)"

  echo "=== Disk ==="
  echo "  kernel:     /dev/$name"
  echo "  by-id:      $byid"
  echo "  size:       $(human_bytes "$size") ($size bytes)"
  echo "  table:      ${pt:-unknown}"
  echo "  model:      ${model:-n/a}"
  echo "  serial:     ${serial:-n/a}"
  warn_if_system_disk "$name"
  echo ""
  echo "=== Partitions (read-only) ==="
  lsblk -o NAME,SIZE,FSTYPE,PARTTYPE,PARTLABEL,LABEL,MOUNTPOINT,PTTYPE,TYPE "/dev/$name"
  echo ""

  echo "=== Contiguous unallocated extents ==="
  local rc
  set +e
  load_extent_arrays "$name" "$size"
  rc=$?
  set -e
  if (( rc == 1 )); then
    echo "  ERROR: could not read partition layout for free-space math."
    echo "  Try: sudo $0 show /dev/$name"
    echo "  Refusing to treat the disk as empty (safety)."
  elif (( rc == 2 )); then
    echo "  (no contiguous unallocated extent — disk appears fully allocated)"
    echo "  RaviOS installer must NOT resize existing partitions to create space."
  else
    local i sector=512
    for i in "${!starts[@]}"; do
      print_extent "$i" "${starts[i]}" "${ends[i]}" "$sector"
    done
    local min_bytes=$((PROV_MIN_TOTAL_MiB * 1024 * 1024))
    if (( largest_bytes < min_bytes )); then
      echo "  NOTE: largest free extent ($(human_bytes "$largest_bytes")) is below provisional minimum install ($(human_bytes "$min_bytes"))."
    else
      echo "  HINT: largest extent fits up to ~$(human_bytes "$largest_bytes") — e.g. --size $(suggest_size_flag "$largest_bytes") or --max"
    fi
  fi
  echo ""
  echo "NO partition tables or filesystems were modified."
}

list_all() {
  echo "=== Physical disks (read-only discovery) ==="
  echo "Min provisional RaviOS total (NOT final spec): ${PROV_MIN_TOTAL_MiB} MiB"
  echo ""
  local n
  for n in $(list_disk_names); do
    local size byid pt
    size="$(disk_size_bytes "$n")"
    byid="$(disk_by_id "$n")"
    pt="$(lsblk -dn -o PTTYPE "/dev/$n" 2>/dev/null || echo "?")"
    echo "--- /dev/$n ---"
    echo "  by-id: $byid"
    echo "  size:  $(human_bytes "$size")  table: ${pt:-?}"
    echo "  $(free_space_summary "$n")"
    if disk_hosts_running_system "$n"; then
      echo "  note:  hosts running system (/ and/or /boot/efi)"
    fi
    lsblk -o NAME,SIZE,FSTYPE,MOUNTPOINT,PARTLABEL,TYPE "/dev/$n" | sed 's/^/  /'
    echo ""
  done
  echo "Use: $0 show /dev/nvme0n1"
  echo "Use: $0 plan /dev/nvme0n1 --size 24G"
  echo "Use: $0 plan /dev/nvme0n1 --max"
  echo ""
  echo "NO partition tables or filesystems were modified."
}

emit_plan() {
  local name="$1"
  local use="$2"
  local want_sectors="$3"
  local sector=512
  local align_sectors=$((ALIGN_MiB * 1024 * 1024 / sector))
  local byid pos
  byid="$(disk_by_id "$name")"
  pos=${starts[use]}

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

  # Ensure plan end stays inside extent
  local plan_end=$((pos + want_sectors))
  if (( plan_end > ends[use] )); then
    die "internal error: plan end exceeds extent (alignment)" 4
  fi

  echo ""
  echo "=== PROVISIONAL plan (NOT written; sizes not final product specs) ==="
  echo "  target disk:  /dev/$name"
  echo "  by-id:        $byid"
  echo "  extent:       extent-$use  sectors [${starts[use]}, ${ends[use]})"
  echo "  install size: $(human_bytes $((want_sectors * sector)))"
  echo "  existing partitions: LEFT UNTOUCHED (no resize/move/delete)"
  warn_if_system_disk "$name"
  echo ""
  echo "  New partitions would be created only AFTER a future explicit confirm (Phase 4):"
  local p=$pos
  printf "    %-18s start=%-10s sectors=%-10s ~%s\n" "efi" "$p" "$efi_s" "$(human_bytes $((efi_s*sector)))"
  p=$((p + efi_s))
  printf "    %-18s start=%-10s sectors=%-10s ~%s\n" "rootfs-a" "$p" "$root_s" "$(human_bytes $((root_s*sector)))"
  p=$((p + root_s))
  printf "    %-18s start=%-10s sectors=%-10s ~%s\n" "rootfs-b" "$p" "$root_s" "$(human_bytes $((root_s*sector)))"
  p=$((p + root_s))
  printf "    %-18s start=%-10s sectors=%-10s ~%s\n" "persistent-state" "$p" "$state_s" "$(human_bytes $((state_s*sector)))"
  p=$((p + state_s))
  printf "    %-18s start=%-10s sectors=%-10s ~%s\n" "docker-data" "$p" "$docker_s" "$(human_bytes $((docker_s*sector)))"
  echo ""
  echo "  Operations NOT performed by this tool:"
  echo "    - no sfdisk write, no parted resize, no mkfs, no EFI file copy"
  echo "  Ubuntu EFI and data partitions are not part of this plan's modification set."
  echo ""
  echo "Plan display complete. Nothing was written to the disk."
}

plan_disk() {
  local dev="$1"
  local size_arg="$2"   # empty if --max
  local use_max="$3"    # 1 if --max
  local extent_idx="${4:-}"
  local name
  name="$(basename "$dev")"
  [[ -b "/dev/$name" ]] || die "not a block device: $dev" 3
  need_cmd bc

  local disk_bytes sector align_sectors min_bytes
  disk_bytes="$(disk_size_bytes "$name")"
  sector=512
  align_sectors=$((ALIGN_MiB * 1024 * 1024 / sector))
  min_bytes=$((PROV_MIN_TOTAL_MiB * 1024 * 1024))

  local rc
  set +e
  load_extent_arrays "$name" "$disk_bytes"
  rc=$?
  set -e
  if (( rc == 1 )); then
    die "cannot compute free extents for /dev/$name (try sudo). Refusing plan." 4
  fi
  if (( rc == 2 || extent_count == 0 )); then
    die "no contiguous unallocated extent on /dev/$name — cannot plan without resizing (forbidden)" 4
  fi

  echo "=== Eligible extents on /dev/$name ==="
  local i
  for i in "${!starts[@]}"; do
    local b=$(( (ends[i] - starts[i]) * sector ))
    echo "  extent-$i: $(human_bytes "$b")  sectors [${starts[i]}, ${ends[i]})"
  done

  local want use want_sectors
  if [[ "$use_max" -eq 1 ]]; then
    use=$largest_idx
    if [[ -n "$extent_idx" ]]; then
      use="$extent_idx"
    fi
    if [[ -z "$use" || "$use" -lt 0 || "$use" -ge extent_count ]]; then
      die "--extent out of range" 4
    fi
    local ext_bytes=$(( (ends[use] - starts[use]) * sector ))
    # Align down to 1 MiB
    want_sectors=$(( (ext_bytes / sector / align_sectors) * align_sectors ))
    want=$((want_sectors * sector))
    if (( want < min_bytes )); then
      die "largest selected extent is only $(human_bytes "$ext_bytes"); provisional minimum is $(human_bytes "$min_bytes")" 4
    fi
    echo ""
    echo "Using --max: extent-$use → aligned install size $(human_bytes "$want")"
  else
    want="$(bytes_from_size "$size_arg")"
    if (( want < min_bytes )); then
      die "requested size $(human_bytes "$want") < provisional minimum $(human_bytes "$min_bytes")" 4
    fi
    use=$largest_idx
    if [[ -n "$extent_idx" ]]; then
      use="$extent_idx"
    fi
    # Prefer largest extent that fits want; if extent_idx set, stick to it
    if [[ -z "$extent_idx" ]]; then
      use=-1
      local best=0
      for i in "${!starts[@]}"; do
        local b=$(( (ends[i] - starts[i]) * sector ))
        if (( b >= want && b > best )); then
          best=$b
          use=$i
        fi
      done
    fi
    if [[ -z "$use" || "$use" -lt 0 || "$use" -ge extent_count ]]; then
      local sug
      sug="$(suggest_size_flag "$largest_bytes")"
      die "no extent can hold $(human_bytes "$want"); largest eligible ≈ $(human_bytes "$largest_bytes") — try --size $sug or --max" 4
    fi
    local ext_bytes=$(( (ends[use] - starts[use]) * sector ))
    if (( ext_bytes < want )); then
      local sug
      sug="$(suggest_size_flag "$ext_bytes")"
      die "extent-$use is only $(human_bytes "$ext_bytes"); need $(human_bytes "$want") — try --size $sug or --max" 4
    fi
    want_sectors=$((want / sector))
    want_sectors=$(( (want_sectors / align_sectors) * align_sectors ))
    if (( want_sectors < (min_bytes / sector) )); then
      die "aligned size too small" 4
    fi
  fi

  emit_plan "$name" "$use" "$want_sectors"
}

need_cmd lsblk
cmd="${1:-}"
shift || true
case "$cmd" in
  list|"") list_all ;;
  show)
    [[ -n "${1:-}" ]] || usage
    show_disk "$1"
    ;;
  plan)
    dev="${1:-}"; shift || true
    [[ -n "$dev" ]] || usage
    size=""
    extent=""
    use_max=0
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --size) size="${2:-}"; shift 2 ;;
        --extent) extent="${2:-}"; shift 2 ;;
        --max) use_max=1; shift ;;
        *) die "unknown plan option: $1" 2 ;;
      esac
    done
    if [[ "$use_max" -eq 1 && -n "$size" ]]; then
      die "use either --max or --size, not both" 2
    fi
    if [[ "$use_max" -eq 0 && -z "$size" ]]; then
      die "plan requires --size (e.g. --size 24G) or --max" 2
    fi
    plan_disk "$dev" "$size" "$use_max" "$extent"
    ;;
  -h|--help) usage ;;
  *) usage ;;
esac
