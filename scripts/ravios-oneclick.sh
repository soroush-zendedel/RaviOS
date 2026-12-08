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
#   - No disk writes without interactive "yes" (or explicit --yes)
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
#   sudo ./scripts/ravios-oneclick.sh --clean           # build.sh --clean + --clean-rootfs
#   sudo ./scripts/ravios-oneclick.sh --clean --yes     # same, no prompts
#   sudo ./scripts/ravios-oneclick.sh --fresh           # clean+make clean+defconfig+build+package
#   sudo ./scripts/ravios-oneclick.sh --fresh --yes     # same, no prompts (keeps dl/ccache)
#   sudo ./scripts/ravios-oneclick.sh --update --yes    # A/B update, no prompts
#   sudo ./scripts/ravios-oneclick.sh --update --build --yes  # rebuild then update
#   sudo ./scripts/ravios-oneclick.sh --update --payload artifacts/install-payload-...
#   sudo ./scripts/ravios-oneclick.sh --update --yes --tag "nightly-gpu"
#   sudo ./scripts/ravios-oneclick.sh --build-only --yes --rebuild-pkg grub2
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

# Non-interactive: --yes answers every confirmation with yes (still prints progress).
ASSUME_YES=0
# Force a Buildroot rebuild before update/install (useful with --yes).
FORCE_BUILD=0
# Optional: run build.sh cleans before the selected action.
DO_CLEAN=0
# Optional explicit payload directory (skips interactive picker).
PAYLOAD_OVERRIDE=""
# Optional human label for the rootfs slot written by update/install (shown in GRUB).
SLOT_TAG=""
IDENTITY_OVERRIDE=""
REBUILD_PKGS=""

ask_yes() {
  local prompt="$1" ans
  if [[ "${ASSUME_YES}" -eq 1 ]]; then
    info "(--yes) ${prompt} → yes"
    return 0
  fi
  while true; do
    read -r -p "$prompt [yes/no]: " ans
    case "${ans,,}" in
      yes|y) return 0 ;;
      no|n)  return 1 ;;
      *) echo "Please type yes or no." ;;
    esac
  done
}

# Optional actions: Enter / empty = no (less friction on the common path)
ask_yes_default_no() {
  local prompt="$1" ans
  if [[ "${ASSUME_YES}" -eq 1 ]]; then
    info "(--yes) ${prompt} → yes"
    return 0
  fi
  read -r -p "$prompt [yes/N]: " ans
  case "${ans,,}" in
    yes|y) return 0 ;;
    *) return 1 ;;
  esac
}

MODE="menu"   # menu | full | build-only | install-only | update | status | uninstall | clean | fresh
while [[ $# -gt 0 ]]; do
  case "$1" in
    --build-only)   MODE="build-only"; shift ;;
    --install-only) MODE="install-only"; shift ;;
    --update)       MODE="update"; shift ;;
    --status)       MODE="status"; shift ;;
    --uninstall)    MODE="uninstall"; shift ;;
    --full)         MODE="full"; shift ;;
    --fresh)        MODE="fresh"; shift ;;
    --clean)        DO_CLEAN=1; shift ;;
    --yes|-y)       ASSUME_YES=1; shift ;;
    --build)        FORCE_BUILD=1; shift ;;
    --payload)
      PAYLOAD_OVERRIDE="${2:-}"
      [[ -n "$PAYLOAD_OVERRIDE" ]] || die "--payload needs a directory path" 2
      shift 2
      ;;
    --tag)
      SLOT_TAG="${2:-}"
      [[ -n "$SLOT_TAG" ]] || die "--tag needs a non-empty label" 2
      shift 2
      ;;
    --identity)
      IDENTITY_OVERRIDE="${2:-}"
      [[ -n "$IDENTITY_OVERRIDE" && -f "$IDENTITY_OVERRIDE" ]] || die "--identity needs an existing json file"
      shift 2
      ;;
    --rebuild-pkg)
      REBUILD_PKGS="${2:-}"
      [[ -n "$REBUILD_PKGS" ]] || die "--rebuild-pkg needs a name (e.g. grub2)"
      shift 2
      ;;
    -h|--help)
      sed -n '1,45p' "$0" | tail -n +2
      exit 0
      ;;
    *) die "unknown option: $1 (try --help)" 2 ;;
  esac
done

# Bare --clean (no other action) → clean-only mode
if [[ "$DO_CLEAN" -eq 1 && "$MODE" == "menu" ]]; then
  MODE="clean"
fi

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
  # Prefer mtime order (newest last) so fallbacks are sensible.
  find "$ARTIFACTS" -maxdepth 1 -type f -name 'install-identity-*.json' -printf '%T@\t%p\n' 2>/dev/null \
    | sort -n | cut -f2-
}

find_live_ravios_partlabels() {
  lsblk -nrpo NAME,PARTLABEL 2>/dev/null | awk '
    $2 ~ /^RAVIOS-[0-9A-Fa-f]+-(EFI|ROOTA|ROOTB|STATE|DOCKER)$/ { print $1, $2 }
  '
}

# True when RaviOS GPT labels exist on a real block device (identity file optional).
ravios_seems_installed() {
  local live
  live="$(find_live_ravios_partlabels)"
  [[ -n "$live" ]]
}

# Select identity that matches *live* RaviOS partitions on this machine.
# Priority:
#   1) JSON whose partitions.*.partuuid match lsblk PARTUUIDs
#   2) JSON whose install_id / partlabel matches live RAVIOS-<id8>-* labels
#   3) Newest identity file by mtime (last resort)
latest_identity() {
  if [[ -n "${IDENTITY_OVERRIDE:-}" && -f "$IDENTITY_OVERRIDE" ]]; then
    echo "$IDENTITY_OVERRIDE"
    return 0
  fi
  # Prefer identity matching live PARTUUIDs; recover from RaviOS EFI if host file missing.
  local found
  found="$(python3 - "$ARTIFACTS" <<'PY'
import json, os, subprocess, sys, tempfile
from pathlib import Path

artifacts = Path(sys.argv[1])
artifacts.mkdir(parents=True, exist_ok=True)
files = sorted(
    artifacts.glob("install-identity-*.json"),
    key=lambda p: p.stat().st_mtime if p.is_file() else 0,
)

live_pu = {}
live_labels = set()
live_id8 = None
efi_dev = None
try:
    out = subprocess.check_output(
        ["lsblk", "-nrpo", "NAME,PARTLABEL,PARTUUID"],
        text=True, stderr=subprocess.DEVNULL,
    )
except Exception:
    out = ""
for line in out.splitlines():
    parts = line.split()
    if len(parts) < 3:
        continue
    name, label, pu = parts[0], parts[1], parts[2].lower()
    if not label.startswith("RAVIOS-"):
        continue
    live_labels.add(label)
    role = label.rsplit("-", 1)[-1]
    live_pu[role] = pu
    if role == "EFI":
        efi_dev = name
    segs = label.split("-")
    if len(segs) >= 3 and live_id8 is None:
        live_id8 = segs[1].lower()

role_to_key = {
    "EFI": "efi",
    "ROOTA": "rootfs-a",
    "ROOTB": "rootfs-b",
    "STATE": "persistent-state",
    "DOCKER": "docker-data",
}

def load(path):
    try:
        return json.load(open(path, encoding="utf-8"))
    except Exception:
        return None

def score(path):
    d = load(path)
    if not d:
        return -1
    parts = d.get("partitions") or {}
    hits = 0
    for role, key in role_to_key.items():
        exp = (parts.get(key) or {}).get("partuuid") or ""
        if exp and live_pu.get(role) and exp.lower() == live_pu[role]:
            hits += 1
    return hits

if not files and efi_dev:
    mnt = tempfile.mkdtemp(prefix="ravios-efi-id-")
    try:
        r = subprocess.run(
            ["mount", "-t", "vfat", "-o", "ro,nosuid,nodev,noexec", efi_dev, mnt],
            capture_output=True, text=True,
        )
        if r.returncode != 0:
            r = subprocess.run(
                ["mount", "-o", "ro", efi_dev, mnt],
                capture_output=True, text=True,
            )
        id_src = Path(mnt) / "ravios" / "identity.json"
        if r.returncode == 0 and id_src.is_file():
            d = load(id_src)
            iid = (d or {}).get("install_id") or "recovered"
            dest = artifacts / ("install-identity-%s.json" % iid)
            dest.write_text(id_src.read_text(encoding="utf-8", errors="replace"), encoding="utf-8")
            files = [dest]
            print("Recovered identity from EFI -> %s" % dest, file=sys.stderr)
    finally:
        subprocess.run(["umount", mnt], capture_output=True)
        try:
            os.rmdir(mnt)
        except OSError:
            pass

if not files:
    sys.exit(0)

best, best_hits = None, 0
for path in files:
    h = score(path)
    if h > best_hits:
        best_hits, best = h, path
if best is not None and best_hits > 0:
    print(best)
    sys.exit(0)

if live_id8:
    for path in reversed(files):
        d = load(path)
        if not d:
            continue
        iid = str(d.get("install_id") or "").lower().replace("-", "")
        if iid.startswith(live_id8):
            print(path)
            sys.exit(0)
        lab = ((d.get("partitions") or {}).get("efi") or {}).get("partlabel") or ""
        if lab and lab in live_labels:
            print(path)
            sys.exit(0)

print(files[-1])
PY
)"
  if [[ -n "$found" && -f "$found" ]]; then
    echo "$found"
    return 0
  fi
  # No identity: empty stdout, success exit (callers check -f). Avoids set -e abort.
  return 0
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

# ---------------------------------------------------------------------------
# A/B helpers — update target policy
#   confirmed healthy slot exists → write the OTHER slot (classic A/B)
#   nothing confirmed → restage same attempt slot (do not flip every update)
# ---------------------------------------------------------------------------
read_ab_state_json() {
  local idf="$1"
  "$SCRIPTS/manage-ravios-ab-slot.sh" --identity "$idf" --status 2>/dev/null \
    | python3 -c '
import sys, json
text = sys.stdin.read()
start = text.rfind("{")
if start < 0:
    raise SystemExit(1)
depth = 0
end = None
for i, ch in enumerate(text[start:]):
    if ch == "{":
        depth += 1
    elif ch == "}":
        depth -= 1
        if depth == 0:
            end = start + i + 1
            break
blob = text[start:end] if end else text[start:]
json.dump(json.loads(blob), sys.stdout)
' 2>/dev/null || echo "{}"
}

get_active_slot() {
  local idf="$1" active
  active="$(read_ab_state_json "$idf" | python3 -c 'import sys,json
try:
  d=json.load(sys.stdin)
  print(d.get("active_slot") or "a")
except Exception:
  print("a")' 2>/dev/null || echo a)"
  case "$active" in a|b) echo "$active" ;; *) echo a ;; esac
}

inactive_of() {
  case "$1" in a) echo b ;; b) echo a ;; *) echo b ;; esac
}

# Sets: UPDATE_TARGET, PROTECTED_SLOT, UPDATE_MODE
# UPDATE_MODE = protect-other | restage-same
resolve_update_target() {
  local idf="$1"
  local result
  result="$(read_ab_state_json "$idf" | python3 -c '
import sys, json
try:
    d = json.load(sys.stdin)
except Exception:
    d = {}
health = d.get("slot_health") or {}
active = d.get("active_slot") or "a"
if active not in ("a", "b"):
    active = "a"
prev = d.get("previous_good_slot")
confirmed = bool(d.get("boot_confirmed"))
pending = d.get("pending_slot")

def is_healthy(s):
    return health.get(s) == "healthy"

good = None
if prev in ("a", "b") and is_healthy(prev):
    good = prev
elif confirmed and active in ("a", "b") and is_healthy(active):
    good = active
elif is_healthy("a") and not is_healthy("b"):
    good = "a"
elif is_healthy("b") and not is_healthy("a"):
    good = "b"
elif is_healthy("a"):
    good = "a"
elif is_healthy("b"):
    good = "b"

if good in ("a", "b"):
    target = "b" if good == "a" else "a"
    print("%s %s protect-other" % (target, good))
else:
    if pending in ("a", "b"):
        target = pending
    elif active in ("a", "b"):
        target = active
    else:
        target = "b"
    print("%s - restage-same" % target)
')"
  UPDATE_TARGET="$(echo "$result" | awk '{print $1}')"
  PROTECTED_SLOT="$(echo "$result" | awk '{print $2}')"
  UPDATE_MODE="$(echo "$result" | awk '{print $3}')"
  case "$UPDATE_TARGET" in a|b) ;; *) UPDATE_TARGET=b ;; esac
}

ensure_payload() {
  # Prints payload path on stdout.
  # Priority: --payload override → single/latest payload (no prompt with --yes) → interactive pick.
  local payload
  if [[ -n "${PAYLOAD_OVERRIDE}" ]]; then
    [[ -d "$PAYLOAD_OVERRIDE" && -f "$PAYLOAD_OVERRIDE/rootfs.ext4" ]]       || die "--payload is not a valid install-payload dir with rootfs.ext4: $PAYLOAD_OVERRIDE"
    echo "$PAYLOAD_OVERRIDE"
    return 0
  fi
  local -a dirs=()
  local d
  while IFS= read -r d; do
    [[ -n "$d" && -f "$d/rootfs.ext4" ]] || continue
    dirs+=("$d")
  done < <(list_payloads)

  if [[ "${#dirs[@]}" -eq 0 ]]; then
    return 1
  fi
  if [[ "${#dirs[@]}" -eq 1 || "${ASSUME_YES}" -eq 1 ]]; then
    echo "${dirs[-1]}"
    return 0
  fi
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
  idf="$(latest_identity || true)"
  if [[ -n "$idf" && -f "$idf" && -x "$SCRIPTS/manage-ravios-ab-slot.sh" ]]; then
    info "A/B slot state:"
    "$SCRIPTS/manage-ravios-ab-slot.sh" --identity "$idf" --status 2>/dev/null | sed 's/^/  /' || warn "Could not read A/B state"
  fi
  echo
  local meta idf2 iid
  idf2="$(latest_identity || true)"
  if [[ -n "$idf2" && -f "$idf2" ]]; then
    iid="$(python3 -c "import json,sys; print(json.load(open(sys.argv[1])).get('install_id',''))" "$idf2" 2>/dev/null || true)"
    meta="$ARTIFACTS/slot-meta-${iid}.json"
    if [[ -n "$iid" && -f "$meta" ]]; then
      info "Slot tags (display labels; ids stay a/b):"
      python3 - "$meta" <<'PY' 2>/dev/null || true
import json,sys
m=json.load(open(sys.argv[1]))
for s in ("a","b"):
    d=(m.get("slots") or {}).get(s) or {}
    print(f"  {s}: tag={d.get('tag') or '-'}  updated={d.get('updated_at') or '-'}  payload={d.get('payload') or '-'}")
PY
      echo
    fi
  fi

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
  if [[ "${ASSUME_YES}" -ne 1 ]]; then
    if ! ask_yes "Start / continue Buildroot build now?"; then
      die "Build cancelled by user"
    fi
  else
    info "(--yes) starting build without prompt"
  fi
  if [[ -n "${REBUILD_PKGS}" ]]; then
    info "Light rebuild of packages: ${REBUILD_PKGS}"
    run_as_user "$PROJECT_ROOT/build.sh" --rebuild "$REBUILD_PKGS" || die "build.sh --rebuild failed"
  else
    run_as_user "$PROJECT_ROOT/build.sh" || die "build.sh failed"
  fi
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
  # With --yes: only rebuild when --build was also passed (avoid multi-hour surprise rebuilds).
  if [[ "${ASSUME_YES}" -eq 1 ]]; then
    if [[ "${FORCE_BUILD}" -eq 1 ]]; then
      do_build_and_package
    else
      info "(--yes) using existing payload (pass --build to force rebuild)"
    fi
    return 0
  fi
  if ask_yes "Build + package a fresh payload before continuing?"; then
    do_build_and_package
  else
    info "Using existing payload (if any)."
  fi
}

do_clean() {
  hdr "Clean Buildroot image products"
  info "Running: ./build.sh --clean"
  run_as_user "$PROJECT_ROOT/build.sh" --clean || die "build.sh --clean failed"
  ok "build.sh --clean done"
  info "Running: ./build.sh --clean-rootfs"
  run_as_user "$PROJECT_ROOT/build.sh" --clean-rootfs || die "build.sh --clean-rootfs failed"
  ok "build.sh --clean-rootfs done"
  ok "Clean finished (caches kept; rootfs images removed)"
}

# Full rebuild path after defconfig / kernel / package / overlay edits.
# Keeps Docker volumes: dl + ccache + Buildroot source. Drops images + package build trees.
do_fresh() {
  hdr "FRESH — clean + make clean + refresh defconfig + build + package"
  info "This picks up kernel/defconfig/package/overlay changes without wiping download or ccache."
  if [[ "${ASSUME_YES}" -ne 1 ]]; then
    if ! ask_yes "Run a full fresh build now? (can take a long time)"; then
      die "Fresh build cancelled by user"
    fi
  else
    info "(--yes) starting fresh build without prompt"
  fi

  # Single entry point in build.sh: --fresh does clean-rootfs + make clean + defconfig + make
  run_as_user "$PROJECT_ROOT/build.sh" --fresh || die "build.sh --fresh failed"
  ok "build.sh --fresh finished"

  hdr "Package install payload"
  run_as_user "$SCRIPTS/package-install-payload.sh" || die "package-install-payload.sh failed"
  local payload
  payload="$(latest_payload_dir)"
  [[ -n "$payload" && -d "$payload" ]] || die "No install-payload-* after packaging"
  if [[ -x "$SCRIPTS/validate-install-payload.sh" ]]; then
    run_as_user "$SCRIPTS/validate-install-payload.sh" "$payload" || die "payload validation failed"
  fi
  ok "Fresh payload ready: $payload"
  echo
  info "Next: apply to device with:"
  info "  sudo $0 --update --yes"
  info "  # or full install: sudo $0 --install-only --yes"
}

# ---------------------------------------------------------------------------
# Uninstall
# ---------------------------------------------------------------------------
do_uninstall() {
  hdr "Remove existing RaviOS installation"
  local idf
  idf="$(latest_identity || true)"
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
  idf="$(latest_identity)" || true
  if [[ -z "$idf" || ! -f "$idf" ]]; then
    echo "Looked in: $ARTIFACTS/install-identity-*.json" >&2
    echo "Live RAVIOS partitions:" >&2
    find_live_ravios_partlabels | sed 's/^/  /' >&2 || true
    echo "Hint: identity is also on RAVIOS-*-EFI at /ravios/identity.json (auto-recover on next run if mount works)." >&2
    die "Missing identity JSON"
  fi

  if [[ "${FORCE_BUILD}" -eq 1 ]]; then
    info "FORCE_BUILD: rebuilding payload first"
    do_build_and_package
  fi

  if ! payload="$(ensure_payload)"; then
    warn "No payload found."
    if [[ "${ASSUME_YES}" -eq 1 ]] || ask_yes "Build + package now?"; then
      do_build_and_package
      payload="$(ensure_payload)" || die "Still no payload after build"
    else
      die "Need a payload directory under artifacts/install-payload-*"
    fi
  else
    ok "Using payload: $payload"
    # Interactive only: optional rebuild. --yes never rebuilds here unless --build was set (already handled).
    if [[ "${ASSUME_YES}" -ne 1 && "${FORCE_BUILD}" -ne 1 ]]; then
      if ask_yes_default_no "Build a newer payload before updating?"; then
        do_build_and_package
        payload="$(ensure_payload)" || die "No payload after build"
      fi
    fi
  fi

  # Ensure A/B state exists on persistent-state
  if [[ -x "$SCRIPTS/manage-ravios-ab-slot.sh" ]]; then
    "$SCRIPTS/manage-ravios-ab-slot.sh" --identity "$idf" --initialize-state --confirm-token YES-INITIALIZE-AB-STATE 2>/dev/null || true
    "$SCRIPTS/manage-ravios-ab-slot.sh" --identity "$idf" --status || true
  fi

  resolve_update_target "$idf"
  active="$(get_active_slot "$idf")"
  local inactive="$UPDATE_TARGET"

  echo
  info "Recorded active_slot:     $active"
  info "Update target slot:       $inactive  (mode: $UPDATE_MODE)"
  if [[ "$UPDATE_MODE" == "protect-other" ]]; then
    info "Protected (confirmed):    $PROTECTED_SLOT  — will not be overwritten"
  else
    info "No confirmed-good slot — restaging target in place (replaces previous unconfirmed image)"
  fi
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
  local tag_args=()
  if [[ -n "${SLOT_TAG}" ]]; then
    tag_args=(--tag "$SLOT_TAG")
    info "Slot tag for ${inactive}: ${SLOT_TAG}"
  else
    info "Slot tag: auto (from payload name / timestamp)"
  fi
  "$SCRIPTS/install-ravios-payload.sh" \
    --identity "$idf" \
    --payload "$payload" \
    --slot "$inactive" \
    ${tag_args[@]+"${tag_args[@]}"} \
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
  echo "  1. Reboot into RaviOS (firmware menu if needed)."
  echo "  2. Smoke-test, then on the device as root:"
  echo "       ravios confirm          # mark this slot healthy"
  echo "     If bad:"
  echo "       ravios rollback         # or: ravios switch $active"
  echo "  3. Host-side equivalents still work via manage-ravios-ab-slot.sh if needed."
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
  identity="$(latest_identity || true)"
  [[ -n "$identity" && -f "$identity" ]] || die "No install-identity-*.json produced"
  # Sanity: identity must resolve to a live PARTUUID (guards against stale JSON)
  if ! python3 - "$identity" <<'PY'
import json, subprocess, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
exp = ((d.get("partitions") or {}).get("efi") or {}).get("partuuid") or ""
if not exp:
    sys.exit(1)
out = subprocess.check_output(["lsblk", "-nrpo", "PARTUUID"], text=True)
live = {x.strip().lower() for x in out.splitlines() if x.strip()}
sys.exit(0 if exp.lower() in live else 2)
PY
  then
    die "Identity $identity does not match any live PARTUUID (stale identity?). Compare artifacts/install-identity-*.json with: lsblk -o PARTLABEL,PARTUUID"
  fi
  ok "Identity: $identity"

  hdr "Write payload (rootfs A+B + EFI)"
  if ! ask_yes "Write RootFS/EFI payload now?"; then
    die "Payload install cancelled (partitions exist — identity: $identity)"
  fi
  local tag_args=()
  if [[ -n "${SLOT_TAG}" ]]; then
    tag_args=(--tag "$SLOT_TAG")
    info "Slot tag for A+B: ${SLOT_TAG}"
  fi
  "$SCRIPTS/install-ravios-payload.sh" \
    --identity "$identity" \
    --payload "$payload" \
    --slot both \
    ${tag_args[@]+"${tag_args[@]}"} \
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
    if ask_yes "Initialize Docker Data layout and seed ravios-apps Bundles when available?"; then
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
  do_status || true
  echo
  if ! ravios_seems_installed; then
    hdr "First-time / clean system"
    info "Nothing is installed yet. Choose an action below (1 = full install)."
  else
    hdr "What do you want to do?"
  fi
  local installed=0
  ravios_seems_installed && installed=1

  if [[ "$installed" -eq 1 ]]; then
    echo "  1) Update system (A/B — only inactive RootFS slot)"
    echo "  2) Full reinstall on free space"
    echo "  3) Build + package payload only"
    echo "  4) Fresh rebuild (clean + defconfig + build + package; keep dl/ccache)"
    echo "  5) Manage payloads (pick / delete old)"
    echo "  6) Clean build products only"
    echo "  7) Uninstall RaviOS"
    echo "  8) Status only / quit"
    echo
    local c
    read -r -p "Choice [1-8] (default 1): " c
    c="${c:-1}"
    case "$c" in
      1) do_update_ab ;;
      2) maybe_build; do_install ;;
      3) do_build_and_package ;;
      4) do_fresh ;;
      5)
        echo "  p) Pick payload (lists only)"
        echo "  d) Delete old payloads"
        read -r -p "Payload action [p/d]: " pa
        case "$pa" in
          p|P) pick_payload || true ;;
          d|D) cleanup_old_payloads ;;
          *) warn "unknown" ;;
        esac
        ;;
      6) do_clean ;;
      7) do_uninstall ;;
      8) ok "No changes." ;;
      *) die "Invalid choice" ;;
    esac
  else
    echo
    info "No RaviOS install detected (clean system or partitions not visible)."
    info "Default path: build payload if needed, then full install on free disk space."
    echo
    echo "  1) Full install on free space (build if needed)   [recommended]"
    echo "  2) Build + package payload only"
    echo "  3) Fresh rebuild (clean + defconfig + build + package)"
    echo "  4) Clean build products only"
    echo "  5) Status only / quit"
    echo
    local c
    if [[ "${ASSUME_YES}" -eq 1 ]]; then
      c=1
      info "(--yes) starting full install path"
    else
      read -r -p "Choice [1-5] (default 1): " c
      c="${c:-1}"
    fi
    case "$c" in
      1) maybe_build; do_install ;;
      2) do_build_and_package ;;
      3) do_fresh ;;
      4) do_clean ;;
      5) ok "No changes." ;;
      *) die "Invalid choice" ;;
    esac
  fi
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
# Optional clean before any non-clean-only action
if [[ "$DO_CLEAN" -eq 1 && "$MODE" != "clean" ]]; then
  do_clean
fi

case "$MODE" in
  status)       do_status ;;
  build-only)   do_build_and_package ;;
  uninstall)    do_uninstall ;;
  install-only) do_install ;;
  update)       do_update_ab ;;
  full)         maybe_build; do_install ;;
  clean)        do_clean ;;
  fresh)        do_fresh ;;
  menu)         do_menu ;;
  *)            die "internal: bad mode $MODE" ;;
esac

ok "Finished ($MODE)."
