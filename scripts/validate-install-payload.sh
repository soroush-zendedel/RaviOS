#!/usr/bin/env bash
# Validate a RaviOS install payload against the Phase 2 contract (pre-flight checks).
# No disk writes.
set -Eeuo pipefail

PAYLOAD="${1:-}"
[[ -n "$PAYLOAD" && -d "$PAYLOAD" ]] || {
  echo "Usage: $0 <install-payload-dir>" >&2
  exit 2
}

die() { echo "FAIL: $*" >&2; exit 1; }
ok() { echo "OK: $*"; }

MANIFEST="$PAYLOAD/manifest.json"
[[ -f "$MANIFEST" ]] || die "manifest.json missing"
command -v python3 >/dev/null || die "python3 required for JSON checks"

python3 - "$MANIFEST" <<'PY' || die "manifest.json is not valid JSON or missing required fields"
import json, sys
path = sys.argv[1]
with open(path, encoding="utf-8") as f:
    m = json.load(f)
for key in ("contract_version", "product", "os_version", "build_id", "architecture", "artifacts"):
    if key not in m:
        raise SystemExit(f"missing field: {key}")
if m.get("contract_version") != 1:
    raise SystemExit(f"unsupported contract_version: {m.get('contract_version')}")
if m.get("architecture") != "x86_64":
    raise SystemExit(f"unsupported architecture: {m.get('architecture')}")
arts = m["artifacts"]
if "rootfs" not in arts or "efi" not in arts:
    raise SystemExit("artifacts.rootfs and artifacts.efi are required")
print("manifest core fields OK")
PY

ok "manifest.json"

ROOTFS_PATH="$(python3 -c "import json;print(json.load(open('$MANIFEST'))['artifacts']['rootfs']['path'])")"
EFI_PATH="$(python3 -c "import json;print(json.load(open('$MANIFEST'))['artifacts']['efi']['path'])")"

[[ -f "$PAYLOAD/$ROOTFS_PATH" ]] || die "rootfs file missing: $ROOTFS_PATH"
ok "rootfs present ($ROOTFS_PATH)"

[[ -d "$PAYLOAD/$EFI_PATH" ]] || die "efi path missing or is not a directory: $EFI_PATH"
ok "efi directory present ($EFI_PATH)"

# A usable UEFI payload must contain the kernel and the GRUB boot files.
for required_file in \
  "bzImage" \
  "EFI/BOOT/bootx64.efi" \
  "EFI/BOOT/grub.cfg"; do
  file="$PAYLOAD/$EFI_PATH/$required_file"
  [[ -s "$file" ]] || die "required EFI file missing or empty: $EFI_PATH/$required_file"
  ok "EFI file present: $EFI_PATH/$required_file ($(stat -c %s "$file") bytes)"
done

EXPECTED_SHA="$(python3 -c "import json;print(json.load(open('$MANIFEST'))['artifacts']['rootfs'].get('sha256') or '')")"
if [[ -n "$EXPECTED_SHA" && "$EXPECTED_SHA" != "null" ]]; then
  ACTUAL="$(sha256sum "$PAYLOAD/$ROOTFS_PATH" | awk '{print $1}')"
  [[ "$ACTUAL" == "$EXPECTED_SHA" ]] || die "rootfs sha256 mismatch"
  ok "rootfs sha256 matches"
fi

if [[ -f "$PAYLOAD/SHA256SUMS" ]]; then
  while read -r hash file; do
    [[ -z "${hash:-}" || "$hash" =~ ^# ]] && continue
    f="$PAYLOAD/${file#./}"
    if [[ -f "$f" ]]; then
      actual="$(sha256sum "$f" | awk '{print $1}')"
      [[ "$actual" == "$hash" ]] || die "SHA256SUMS mismatch for $file"
    fi
  done < "$PAYLOAD/SHA256SUMS"
  ok "SHA256SUMS entries verified for existing files"
else
  echo "WARN: SHA256SUMS missing (recommended)"
fi

ok "Payload passed Phase 2 pre-flight checks (no disk operations performed)"
