#!/usr/bin/env bash
# Generate docs/system-inventory.md from the active Buildroot output.
# Host requirements: Bash, Docker CLI, and standard GNU userland. No Python.
set -Eeuo pipefail

PROJECT_ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
CONTAINER="${1:-ravios-dev}"
BUILD_ID="${2:-manual}"
DOCKER_DATA_MODE="${3:-Unknown}"
DISK_SIZE="${4:-Automatic}"
OUTPUT_PATH="${5:-$PROJECT_ROOT/docs/system-inventory.md}"

TMP_PATH="${OUTPUT_PATH}.$$.tmp"

cleanup() { rm -f -- "$TMP_PATH"; }
trap cleanup EXIT

fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# Run a command inside the Buildroot container and preserve useful diagnostics.
docker_output() {
  local output rc
  if output="$(docker exec "$CONTAINER" "$@" 2>&1)"; then
    printf '%s' "$output"
  else
    rc=$?
    printf 'docker exec %s %s failed (exit %s):\n%s\n' \
      "$CONTAINER" "$*" "$rc" "$output" >&2
    return "$rc"
  fi
}

config_value() {
  local config="$1" key="$2" value
  value="$(printf '%s\n' "$config" | awk -v key="$key" '
    index($0, key "=") == 1 { sub("^[^=]*=", ""); gsub(/^"|"$/, ""); print; found=1; exit }
    END { if (!found) print "Not set" }
  ')"
  printf '%s' "$value"
}

package_category() {
  case "$1" in
    docker-engine|docker-cli|containerd|runc|cgroupfs-v2-mount) echo 'Container Platform' ;;
    linux|linux-firmware|wireless-regdb|wpa_supplicant|connman|ifupdown-scripts|iptables) echo 'Kernel and Networking' ;;
    e2fsprogs|util-linux|kmod|grub2) echo 'Storage and System Tools' ;;
    dropbear|ca-certificates|acpid|eudev|dbus|initscripts|urandom-scripts|skeleton*) echo 'System Services' ;;
    glibc|gcc-final|toolchain|lib*|ncurses|readline|expat|pcre2|zlib) echo 'Libraries and Toolchain' ;;
    busybox) echo 'Core Utilities' ;;
    *) echo 'Other' ;;
  esac
}

kernel_category() {
  case "$1" in
    CONFIG_CGROUP*|CONFIG_NAMESPACES*|CONFIG_UTS_NS*|CONFIG_IPC_NS*|CONFIG_PID_NS*|CONFIG_NET_NS*|CONFIG_USER_NS*|CONFIG_SECCOMP*|CONFIG_BPF*|CONFIG_SECURITY*) echo 'Containers, Isolation and Security' ;;
    CONFIG_NET*|CONFIG_NF_*|CONFIG_IP_*|CONFIG_IPV6*|CONFIG_BRIDGE*|CONFIG_VETH*|CONFIG_WIREGUARD*|CONFIG_TUN*) echo 'Networking' ;;
    CONFIG_EXT*|CONFIG_OVERLAY*|CONFIG_FUSE*|CONFIG_SQUASHFS*|CONFIG_TMPFS*|CONFIG_NFS*|CONFIG_CIFS*|CONFIG_FAT*|CONFIG_VFAT*|CONFIG_ISO9660*|CONFIG_BTRFS*|CONFIG_XFS*) echo 'Filesystems' ;;
    CONFIG_ATA*|CONFIG_SATA*|CONFIG_SCSI*|CONFIG_BLK*|CONFIG_NVME*|CONFIG_MD*|CONFIG_DM_*|CONFIG_MMC*|CONFIG_VIRTIO_BLK*) echo 'Storage and Block Devices' ;;
    CONFIG_USB*|CONFIG_HID*|CONFIG_INPUT*|CONFIG_I2C*|CONFIG_SPI*|CONFIG_GPIO*) echo 'USB and Input Devices' ;;
    CONFIG_PCI*|CONFIG_ACPI*|CONFIG_EFI*|CONFIG_X86*|CONFIG_CPU*|CONFIG_SMP*|CONFIG_HYPERVISOR*|CONFIG_PARAVIRT*) echo 'Hardware and Architecture' ;;
    CONFIG_VIRTIO*|CONFIG_KVM*|CONFIG_VHOST*) echo 'Virtualization' ;;
    CONFIG_DRM*|CONFIG_FB*|CONFIG_SOUND*|CONFIG_SND*|CONFIG_VIDEO*) echo 'Graphics and Audio' ;;
    CONFIG_CFG80211*|CONFIG_MAC80211*|CONFIG_ATH*|CONFIG_IWL*|CONFIG_RT2*|CONFIG_RTL*|CONFIG_WLAN*) echo 'Wireless' ;;
    CONFIG_MODULE*|CONFIG_MODVERSIONS*|CONFIG_KMOD*) echo 'Kernel Modules' ;;
    CONFIG_CRYPTO*|CONFIG_ASYMMETRIC*|CONFIG_KEYS*) echo 'Cryptography' ;;
    CONFIG_SERIAL*|CONFIG_TTY*|CONFIG_VT*|CONFIG_CONSOLE*) echo 'Console and Serial' ;;
    CONFIG_POWER*|CONFIG_THERMAL*|CONFIG_HWMON*|CONFIG_WATCHDOG*) echo 'Power and Monitoring' ;;
    *) echo 'Other Kernel Features' ;;
  esac
}

# Verify required build outputs before replacing the existing report.
BUILD_CONFIG="$(docker_output cat /workspace/output/.config)" || fail 'Buildroot .config is unavailable.'
PACKAGE_FILE_LIST="$(docker_output cat /workspace/output/build/packages-file-list.txt)" || fail 'Buildroot package manifest is unavailable.'
BUILDROOT_VERSION_OUTPUT="$(docker_output grep '^export BR2_VERSION :=' /workspace/buildroot/Makefile)" || fail 'Buildroot version could not be read.'
BUILD_DIRS_OUTPUT="$(docker_output find /workspace/output/build -mindepth 1 -maxdepth 1 -type d)" || fail 'Build directories could not be listed.'
KERNEL_DIR="$(printf '%s\n' "$BUILD_DIRS_OUTPUT" | sed 's#^.*/##' | grep -E '^linux-[0-9]' | sort -V | tail -n1 || true)"
BUSYBOX_DIR="$(printf '%s\n' "$BUILD_DIRS_OUTPUT" | sed 's#^.*/##' | grep -E '^busybox-[0-9]' | sort -V | tail -n1 || true)"
[[ -n "$KERNEL_DIR" ]] || fail 'Linux kernel build directory was not found.'
[[ -n "$BUSYBOX_DIR" ]] || fail 'BusyBox build directory was not found.'
KERNEL_VERSION="${KERNEL_DIR#linux-}"
BUSYBOX_VERSION="${BUSYBOX_DIR#busybox-}"
KERNEL_CONFIG="$(docker_output cat "/workspace/output/build/$KERNEL_DIR/.config")" || fail 'Kernel .config is unavailable.'

BUILDROOT_VERSION="$(printf '%s\n' "$BUILDROOT_VERSION_OUTPUT" | sed -n 's/.*BR2_VERSION[[:space:]]*:=[[:space:]]*//p' | head -n1)"
[[ -n "$BUILDROOT_VERSION" ]] || BUILDROOT_VERSION='Unknown'

# Build package name/version/category rows.
PACKAGE_ROWS=()
while IFS= read -r pkg; do
  [[ -n "$pkg" ]] || continue
  pkg_dir=''
  while IFS= read -r dir; do
    base="${dir##*/}"
    if [[ "$base" == "$pkg" ]]; then pkg_dir="$base"; break; fi
  done <<< "$BUILD_DIRS_OUTPUT"
  if [[ -n "$pkg_dir" ]]; then
    version='Unversioned'
  else
    match="$(printf '%s\n' "$BUILD_DIRS_OUTPUT" | sed 's#^.*/##' | grep -E "^${pkg//./\.}-[0-9]" | sort -r | head -n1 || true)"
    if [[ -n "$match" ]]; then version="${match#"$pkg"-}"; else version='Not available'; fi
  fi
  category="$(package_category "$pkg")"
  PACKAGE_ROWS+=("$category|$pkg|$version")
done < <(printf '%s\n' "$PACKAGE_FILE_LIST" | awk -F, 'NF >= 2 { gsub(/^[ \t]+|[ \t]+$/, "", $1); if ($1 != "") print $1 }' | sort -u)

BUSYBOX_LINKS="$(docker_output sh -c 'find /workspace/output/target -type l -lname "*busybox*" 2>/dev/null || true')"
STANDALONE_FILES="$(docker_output sh -c 'for d in /workspace/output/target/bin /workspace/output/target/sbin /workspace/output/target/usr/bin /workspace/output/target/usr/sbin; do [ ! -d "$d" ] || find "$d" -type f -executable; done')"
STANDALONE_LINKS="$(docker_output sh -c 'for d in /workspace/output/target/bin /workspace/output/target/sbin /workspace/output/target/usr/bin /workspace/output/target/usr/sbin; do [ ! -d "$d" ] || find "$d" -type l ! -lname "*busybox*"; done')"
GENIMAGE_FILES="$(docker_output sh -c 'find /workspace/output/images -maxdepth 1 -type f -name "genimage*.cfg" 2>/dev/null || true')"

BUSYBOX_APPLET_ROWS=()
while IFS= read -r path; do
  [[ -n "$path" ]] || continue
  rel="${path#/workspace/output/target}"
  BUSYBOX_APPLET_ROWS+=("${path##*/}|$rel")
done <<< "$BUSYBOX_LINKS"
STANDALONE_ROWS=()
while IFS= read -r path; do [[ -n "$path" ]] && STANDALONE_ROWS+=("${path#/workspace/output/target}"); done <<< "$STANDALONE_FILES"
SYMLINK_ROWS=()
while IFS= read -r path; do [[ -n "$path" ]] && SYMLINK_ROWS+=("${path#/workspace/output/target}"); done <<< "$STANDALONE_LINKS"

KERNEL_OPTION_ROWS=()
while IFS='=' read -r key value; do
  [[ "$key" =~ ^CONFIG_[A-Z0-9_]+$ && ( "$value" == y || "$value" == m ) ]] || continue
  KERNEL_OPTION_ROWS+=("$(kernel_category "$key")|$key|$value")
done < <(printf '%s\n' "$KERNEL_CONFIG" | grep -E '^CONFIG_[A-Z0-9_]+=(y|m)$' | sort)

DOCKER_VERSION='Not found'
for row in "${PACKAGE_ROWS[@]}"; do
  IFS='|' read -r _ name version <<< "$row"
  if [[ "$name" == docker-engine ]]; then DOCKER_VERSION="$version"; break; fi
done
USER_NAMESPACES="$(config_value "$KERNEL_CONFIG" CONFIG_USER_NS)"
DOCKER_ENGINE_ENABLED="$(config_value "$BUILD_CONFIG" BR2_PACKAGE_DOCKER_ENGINE)"
DOCKER_CLI_ENABLED="$(config_value "$BUILD_CONFIG" BR2_PACKAGE_DOCKER_CLI)"
HOSTNAME="$(config_value "$BUILD_CONFIG" BR2_TARGET_GENERIC_HOSTNAME)"
ROOTFS_SIZE="$(config_value "$BUILD_CONFIG" BR2_TARGET_ROOTFS_EXT2_SIZE)"

mkdir -p "$(dirname -- "$OUTPUT_PATH")"
{
  printf '# RaviOS System Inventory\n\n'
  printf '> Automatically generated from the Buildroot output. Do not edit this file manually.\n\n'
  printf '## Build Overview\n\n| Property | Value |\n|---|---|\n'
  printf '| Build ID | %s |\n' "$BUILD_ID"
  printf '| Generated | %s |\n' "$(date '+%Y-%m-%d %H:%M:%S %z')"
  printf '| Hostname | %s |\n' "$HOSTNAME"
  printf '| Buildroot | %s |\n' "$BUILDROOT_VERSION"
  printf '| Linux Kernel | %s |\n' "$KERNEL_VERSION"
  printf '| BusyBox | %s |\n' "$BUSYBOX_VERSION"
  printf '| Docker Engine | %s |\n' "$DOCKER_VERSION"
  printf '| Docker Data mode | %s |\n' "$DOCKER_DATA_MODE"
  printf '| Requested disk size | %s |\n' "$DISK_SIZE"
  printf '| RootFS configured size | %s |\n\n' "$ROOTFS_SIZE"

  printf '## Platform Summary\n\n| Component | Build configuration |\n|---|---|\n'
  printf '| Docker Engine | %s |\n' "$DOCKER_ENGINE_ENABLED"
  printf '| Docker CLI | %s |\n' "$DOCKER_CLI_ENABLED"
  printf '| Kernel User Namespaces | %s |\n' "$USER_NAMESPACES"
  printf '| Installed Target packages | %s |\n' "${#PACKAGE_ROWS[@]}"
  printf '| BusyBox applet links | %s |\n' "${#BUSYBOX_APPLET_ROWS[@]}"
  printf '| Standalone executable files | %s |\n' "${#STANDALONE_ROWS[@]}"
  printf '| Non-BusyBox symbolic links | %s |\n' "${#SYMLINK_ROWS[@]}"
  printf '| Active Kernel options (`=y` or `=m`) | %s |\n\n' "${#KERNEL_OPTION_ROWS[@]}"

  printf '## Important Notes\n\n'
  printf '%s\n' '- Build configuration and installed files are reported separately.' '- Kernel options are taken from the final generated Kernel configuration.' '- BusyBox applets are identified through installed symbolic links to BusyBox.' '- Standalone executables exclude symbolic links that point to BusyBox.' '- Runtime behavior is not inferred from build-time configuration.' '- Runtime verification has not been collected by this generator.' ''

  printf '## Installed Target Packages\n\n'
  categories="$(printf '%s\n' "${PACKAGE_ROWS[@]}" | cut -d'|' -f1 | sort -u)"
  while IFS= read -r category; do
    [[ -n "$category" ]] || continue
    printf '### %s\n\n| Package | Version |\n|---|---|\n' "$category"
    printf '%s\n' "${PACKAGE_ROWS[@]}" | awk -F'|' -v c="$category" '$1==c {print $2 "|" $3}' | sort -t'|' -k1,1 | while IFS='|' read -r name version; do printf '| %s | %s |\n' "$name" "$version"; done
    printf '\n'
  done <<< "$categories"

  printf '## BusyBox Applets\n\nThese entries are installed symbolic links pointing to the BusyBox executable.\n\n| Applet | Installed path |\n|---|---|\n'
  printf '%s\n' "${BUSYBOX_APPLET_ROWS[@]}" | sort -u | while IFS='|' read -r name path; do [[ -n "$name" ]] && printf '| %s | `%s` |\n' "$name" "$path"; done
  printf '\n## Standalone Executable Files\n\nRegular executable files found in the standard command directories.\n\n'
  printf '%s\n' "${STANDALONE_ROWS[@]}" | sort -u | while IFS= read -r path; do [[ -n "$path" ]] && printf -- '- `%s`\n' "$path"; done
  printf '\n## Non-BusyBox Symbolic Links\n\nInstalled symbolic links in the standard command directories that do not point to BusyBox.\n\n| Link | Installed path |\n|---|---|\n'
  printf '%s\n' "${SYMLINK_ROWS[@]}" | sort -u | while IFS= read -r path; do [[ -n "$path" ]] && printf '| %s | `%s` |\n' "${path##*/}" "$path"; done

  printf '\n## Enabled Kernel Configuration Options\n\nThe following list contains all enabled built-in (`=y`) and modular (`=m`) options in the final Kernel configuration.\n\n'
  categories="$(printf '%s\n' "${KERNEL_OPTION_ROWS[@]}" | cut -d'|' -f1 | sort -u)"
  while IFS= read -r category; do
    [[ -n "$category" ]] || continue
    printf '### %s\n\n```text\n' "$category"
    printf '%s\n' "${KERNEL_OPTION_ROWS[@]}" | awk -F'|' -v c="$category" '$1==c {print $2 "=" $3}' | sort
    printf '```\n\n'
  done <<< "$categories"

  printf '## Docker Kernel Requirements\n\nThis is a focused list of important Docker-related kernel options, not an exhaustive compatibility checklist.\n\n| Kernel option | Value |\n|---|---|\n'
  for key in CONFIG_CGROUPS CONFIG_MEMCG CONFIG_CGROUP_SCHED CONFIG_CGROUP_FREEZER CONFIG_CPUSETS CONFIG_CGROUP_DEVICE CONFIG_NAMESPACES CONFIG_UTS_NS CONFIG_IPC_NS CONFIG_USER_NS CONFIG_PID_NS CONFIG_NET_NS CONFIG_SECCOMP CONFIG_SECCOMP_FILTER CONFIG_NETFILTER CONFIG_NF_NAT CONFIG_BRIDGE CONFIG_VETH CONFIG_OVERLAY_FS CONFIG_EXT4_FS; do
    printf '| %s | %s |\n' "$key" "$(config_value "$KERNEL_CONFIG" "$key")"
  done

  printf '\n## Disk Image Configuration\n\n'
  if [[ -n "$GENIMAGE_FILES" ]]; then
    while IFS= read -r genfile; do
      [[ -n "$genfile" ]] || continue
      printf '### %s\n\n```text\n' "${genfile##*/}"
      docker_output cat "$genfile"
      printf '\n```\n\n'
    done <<< "$GENIMAGE_FILES"
  else
    printf 'No Genimage configuration files were found.\n\n'
  fi

  printf '## Inventory Sources\n\n| Information | Build output source |\n|---|---|\n'
  printf '| Buildroot configuration | `/workspace/output/.config` |\n'
  printf '| Final Kernel configuration | `/workspace/output/build/%s/.config` |\n' "$KERNEL_DIR"
  printf '| BusyBox configuration | `/workspace/output/build/%s/.config` |\n' "$BUSYBOX_DIR"
  printf '| Target package manifest | `/workspace/output/build/packages-file-list.txt` |\n'
  printf '| Installed BusyBox applets | Target symbolic links to BusyBox |\n'
  printf '| Standalone executables | Target command directories |\n'
  printf '| Non-BusyBox symbolic links | Target command directories |\n'
  printf '| Disk layout | Generated Genimage configuration |\n'
} > "$TMP_PATH"

# Atomic replacement: a failed generator never truncates the previous report.
mv -f -- "$TMP_PATH" "$OUTPUT_PATH"
printf 'System inventory generated successfully: %s\n' "$OUTPUT_PATH"
printf 'Packages: %s | BusyBox applets: %s | Executables: %s | Kernel options: %s\n' \
  "${#PACKAGE_ROWS[@]}" "${#BUSYBOX_APPLET_ROWS[@]}" "${#STANDALONE_ROWS[@]}" "${#KERNEL_OPTION_ROWS[@]}"
