#!/bin/sh
#
# RaviOS Config Files Manager  (Phase 3 – Bundle SSOT)
#
# Shared library for resources.config_files.
# Source this file; do not execute it directly.
#
# Architecture (Application-Manager-Config.md §3.3 / §3.4 / §6):
#
#   <app-bundle>/
#   ├── config/          ← pristine source files shipped with the Bundle
#   └── configs/         ← runtime-managed persistent copies
#       └── <name>/
#           ├── config
#           ├── .version
#           └── backups/
#
# The managed directory lives INSIDE the application Bundle so that the
# Bundle remains the Single Source of Truth.  A global override is still
# possible via RAVIOS_CONFIG_ROOT for migration / testing, but the default
# is Bundle-relative.
#
# Parser output:
#   name|source|target|version|readonly
#
# Manager output:
#   CONFIG_CHANGED:name
#   VOLUME:host_path:container_path[:ro]
#

# When RAVIOS_CONFIG_ROOT is set it is used as an absolute storage root
# (legacy / test mode).  Otherwise storage is <app_dir>/configs/.
CONFIG_FILES_ROOT="${RAVIOS_CONFIG_ROOT:-}"
CONFIG_FILES_PARSER="${RAVIOS_CONFIG_PARSER:-/usr/libexec/ravios/config-files-parser.awk}"

# ------------------------------------------------------------
# Logging
# ------------------------------------------------------------

config_files_error() {
    printf 'config-files: ERROR: %s\n' "$*" >&2
}

config_files_log() {
    printf 'config-files: %s\n' "$*" >&2
}

# ------------------------------------------------------------
# Value validation
# ------------------------------------------------------------

config_files_valid_app_name() {
    case "$1" in
        ''|.*|*[!A-Za-z0-9._-]*) return 1 ;;
    esac
    return 0
}

config_files_valid_config_name() {
    case "$1" in
        ''|.*|*[!A-Za-z0-9._-]*) return 1 ;;
    esac
    return 0
}

config_files_valid_version() {
    case "$1" in
        ''|[!A-Za-z0-9]*|*[!A-Za-z0-9._+-]*) return 1 ;;
    esac
    return 0
}

# Check an absolute path without following symlinks in any component.
# Missing trailing components are allowed so the path can be created later.
config_files_check_absolute_path() {
    _cfs_path="$1"

    case "$_cfs_path" in
        /*) ;;
        *)
            config_files_error "path must be absolute: $_cfs_path"
            return 1
            ;;
    esac

    case "$_cfs_path" in
        /|//*|*/|*//*|*/./*|*/../*|*/.|*/..)
            config_files_error "non-canonical or unsafe path: $_cfs_path"
            return 1
            ;;
    esac

    _cfs_rest="${_cfs_path#/}"
    _cfs_current=""

    while [ -n "$_cfs_rest" ]; do
        case "$_cfs_rest" in
            */*)
                _cfs_part="${_cfs_rest%%/*}"
                _cfs_rest="${_cfs_rest#*/}"
                ;;
            *)
                _cfs_part="$_cfs_rest"
                _cfs_rest=""
                ;;
        esac

        [ -n "$_cfs_part" ] || {
            config_files_error "empty path component: $_cfs_path"
            return 1
        }

        case "$_cfs_part" in
            .|..)
                config_files_error "unsafe path component in: $_cfs_path"
                return 1
                ;;
        esac

        _cfs_current="$_cfs_current/$_cfs_part"

        if [ -L "$_cfs_current" ]; then
            config_files_error "symlink in path: $_cfs_current"
            return 1
        fi
    done

    return 0
}

config_files_validate_storage_root() {
    # Empty means "use <app_dir>/configs" (Bundle SSOT mode).
    if [ -z "$CONFIG_FILES_ROOT" ]; then
        return 0
    fi

    case "$CONFIG_FILES_ROOT" in
        /*) ;;
        *)
            config_files_error "storage root must be absolute when set"
            return 1
            ;;
    esac

    # The mount output is colon-delimited. Keep the host path unambiguous.
    case "$CONFIG_FILES_ROOT" in
        *:*)
            config_files_error "':' is not allowed in storage root"
            return 1
            ;;
    esac

    config_files_check_absolute_path "$CONFIG_FILES_ROOT"
}

# Resolve the managed-config directory for one application.
# Prefers Bundle-local configs/ (SSOT); falls back to global root if set.
config_files_app_storage() {
    _cfs_app_dir="$1"
    _cfs_app_name="$2"

    if [ -n "$CONFIG_FILES_ROOT" ]; then
        printf '%s/%s\n' "$CONFIG_FILES_ROOT" "$_cfs_app_name"
    else
        printf '%s/configs\n' "$_cfs_app_dir"
    fi
}
# ------------------------------------------------------------
# Source file validation
# ------------------------------------------------------------

config_files_check_source_path() {
    _cfs_app_dir="$1"
    _cfs_relative="$2"

    case "$_cfs_relative" in
        ''|/*|../*|*/../*|*/..|./*|*/./*|*/.)
            config_files_error "unsafe source path: $_cfs_relative"
            return 1
            ;;
        *//*)
            config_files_error "empty source path component: $_cfs_relative"
            return 1
            ;;
    esac

    # Parser restricts source characters; reject anything unexpected here too.
    case "$_cfs_relative" in
        *[!A-Za-z0-9._/-]*)
            config_files_error "invalid source path characters: $_cfs_relative"
            return 1
            ;;
    esac

    config_files_check_absolute_path "$_cfs_app_dir" || return 1

    _cfs_current="$_cfs_app_dir"
    _cfs_old_ifs="$IFS"
    IFS='/'
    set -- $_cfs_relative
    IFS="$_cfs_old_ifs"

    for _cfs_part in "$@"; do
        [ -n "$_cfs_part" ] || {
            config_files_error "empty source path component"
            return 1
        }

        [ "$_cfs_part" != "." ] && [ "$_cfs_part" != ".." ] || {
            config_files_error "unsafe source path component"
            return 1
        }

        _cfs_current="$_cfs_current/$_cfs_part"

        if [ -L "$_cfs_current" ]; then
            config_files_error "symlink in source path: $_cfs_current"
            return 1
        fi
    done

    if [ ! -f "$_cfs_current" ]; then
        config_files_error "source is not a regular file: $_cfs_current"
        return 1
    fi

    if [ ! -r "$_cfs_current" ]; then
        config_files_error "source file is not readable: $_cfs_current"
        return 1
    fi

    printf '%s\n' "$_cfs_current"
    return 0
}

# ------------------------------------------------------------
# Version marker
# ------------------------------------------------------------

config_files_write_version() {
    _cfs_version_file="$1"
    _cfs_version="$2"
    _cfs_tmp="$_cfs_version_file.tmp.$$"

    if [ -L "$_cfs_tmp" ] || [ -e "$_cfs_tmp" ]; then
        config_files_error "temporary version path already exists"
        return 1
    fi

    if ! (umask 077 && printf '%s\n' "$_cfs_version" > "$_cfs_tmp"); then
        rm -f "$_cfs_tmp"
        config_files_error "cannot write version marker: $_cfs_version_file"
        return 1
    fi

    if ! mv -f "$_cfs_tmp" "$_cfs_version_file"; then
        rm -f "$_cfs_tmp"
        config_files_error "cannot install version marker: $_cfs_version_file"
        return 1
    fi

    return 0
}

# ------------------------------------------------------------
# Backup creation
# ------------------------------------------------------------

config_files_backup() {
    _cfs_config="$1"
    _cfs_backup_dir="$2"
    _cfs_old_version="$3"

    if [ -L "$_cfs_backup_dir" ]; then
        config_files_error "backup directory is a symlink"
        return 1
    fi

    mkdir -p "$_cfs_backup_dir" || {
        config_files_error "cannot create backup directory"
        return 1
    }

    _cfs_timestamp="$(date '+%Y%m%d-%H%M%S' 2>/dev/null || echo unknown)"
    _cfs_backup="$_cfs_backup_dir/${_cfs_old_version}-${_cfs_timestamp}.bak"
    _cfs_counter=0

    while [ -e "$_cfs_backup" ] || [ -L "$_cfs_backup" ]; do
        _cfs_counter=$((_cfs_counter + 1))
        _cfs_backup="$_cfs_backup_dir/${_cfs_old_version}-${_cfs_timestamp}-$_cfs_counter.bak"
    done

    if ! (umask 077 && cp "$_cfs_config" "$_cfs_backup"); then
        rm -f "$_cfs_backup"
        config_files_error "backup failed for $_cfs_config"
        return 1
    fi

    if ! chmod 600 "$_cfs_backup"; then
        rm -f "$_cfs_backup"
        config_files_error "cannot secure backup: $_cfs_backup"
        return 1
    fi

    config_files_log "backup created: $_cfs_backup"
    return 0
}

# ------------------------------------------------------------
# Prepare one config file
# ------------------------------------------------------------

config_files_prepare_one() {
    _cfs_app_dir="$1"
    _cfs_app_name="$2"
    _cfs_name="$3"
    _cfs_source="$4"
    _cfs_target="$5"
    _cfs_version="$6"
    _cfs_readonly="$7"

    config_files_valid_config_name "$_cfs_name" || {
        config_files_error "invalid config name: $_cfs_name"
        return 1
    }

    config_files_valid_version "$_cfs_version" || {
        config_files_error "invalid config version: $_cfs_version"
        return 1
    }

    case "$_cfs_target" in
        /*) ;;
        *)
            config_files_error "target path must be absolute: $_cfs_target"
            return 1
            ;;
    esac

    case "$_cfs_target" in
        /|///*|*/|*//*|*/./*|*/../*|*/.|*/..|*:*|*'|'*)
            config_files_error "unsafe target path: $_cfs_target"
            return 1
            ;;
    esac

    _cfs_source_path="$(
        config_files_check_source_path "$_cfs_app_dir" "$_cfs_source"
    )" || return 1

    # Managed storage lives under the Bundle (…/configs/<name>/) unless a
    # global RAVIOS_CONFIG_ROOT override is active.
    _cfs_storage="$(config_files_app_storage "$_cfs_app_dir" "$_cfs_app_name")"
    _cfs_config_dir="$_cfs_storage/$_cfs_name"
    _cfs_config="$_cfs_config_dir/config"
    _cfs_version_file="$_cfs_config_dir/.version"
    _cfs_backup_dir="$_cfs_config_dir/backups"
    _cfs_lock="$_cfs_config_dir/.lock"

    config_files_check_absolute_path "$_cfs_storage" || return 1

    mkdir -p "$_cfs_config_dir" || {
        config_files_error "cannot create config directory: $_cfs_config_dir"
        return 1
    }
    # Re-check after creation. This also catches unexpected symlink components.
    config_files_check_absolute_path "$_cfs_config_dir" || return 1

    if ! mkdir "$_cfs_lock" 2>/dev/null; then
        config_files_error "config is locked: $_cfs_app_name/$_cfs_name"
        return 1
    fi

    _cfs_result=0
    _cfs_changed=false
    _cfs_tmp="$_cfs_config_dir/.config.tmp.$$"
    _cfs_marker_tmp="$_cfs_version_file.tmp.$$"

    if [ -L "$_cfs_config" ] || [ -L "$_cfs_version_file" ] ||
       [ -L "$_cfs_tmp" ] || [ -L "$_cfs_marker_tmp" ]; then
        config_files_error "unexpected symlink in config directory"
        _cfs_result=1
    fi

    if [ "$_cfs_result" -eq 0 ] &&
       { [ -e "$_cfs_version_file" ] && [ ! -f "$_cfs_version_file" ]; }; then
        config_files_error "version marker is not a regular file"
        _cfs_result=1
    fi

    if [ "$_cfs_result" -eq 0 ] &&
       { [ -e "$_cfs_config" ] && [ ! -f "$_cfs_config" ]; }; then
        config_files_error "managed config is not a regular file"
        _cfs_result=1
    fi

    if [ "$_cfs_result" -eq 0 ] &&
       { [ -e "$_cfs_tmp" ] || [ -e "$_cfs_marker_tmp" ]; }; then
        config_files_error "stale temporary file exists"
        _cfs_result=1
    fi

    _cfs_old_version=""

    if [ "$_cfs_result" -eq 0 ] && [ -f "$_cfs_version_file" ]; then
        _cfs_old_version="$(cat "$_cfs_version_file")"

        if ! config_files_valid_version "$_cfs_old_version"; then
            config_files_error "invalid stored version marker"
            _cfs_result=1
        fi
    fi

    if [ "$_cfs_result" -eq 0 ]; then
        if [ ! -e "$_cfs_config" ]; then
            if ! (umask 077 && cp "$_cfs_source_path" "$_cfs_tmp"); then
                config_files_error "cannot stage initial config"
                _cfs_result=1
            elif ! chmod 644 "$_cfs_tmp"; then
                config_files_error "cannot set config permissions"
                rm -f "$_cfs_tmp"
                _cfs_result=1
            elif ! mv -f "$_cfs_tmp" "$_cfs_config"; then
                config_files_error "cannot install initial config"
                _cfs_result=1
            else
                _cfs_changed=true
                config_files_log "created $_cfs_app_name/$_cfs_name"
            fi

        elif [ -z "$_cfs_old_version" ]; then
            config_files_log "existing config has no version marker; preserving it"

        elif [ "$_cfs_old_version" != "$_cfs_version" ]; then
            if ! (umask 077 && cp "$_cfs_source_path" "$_cfs_tmp"); then
                config_files_error "cannot stage updated config"
                _cfs_result=1
            elif ! chmod 644 "$_cfs_tmp"; then
                config_files_error "cannot set updated config permissions"
                rm -f "$_cfs_tmp"
                _cfs_result=1
            elif ! config_files_backup \
                "$_cfs_config" "$_cfs_backup_dir" "$_cfs_old_version"; then
                rm -f "$_cfs_tmp"
                _cfs_result=1
            elif ! mv -f "$_cfs_tmp" "$_cfs_config"; then
                config_files_error "cannot install updated config"
                rm -f "$_cfs_tmp"
                _cfs_result=1
            else
                _cfs_changed=true
                config_files_log "updated $_cfs_app_name/$_cfs_name: $_cfs_old_version -> $_cfs_version"
            fi
        else
            config_files_log "preserving $_cfs_app_name/$_cfs_name (version $_cfs_version)"
        fi
    fi

    # Install/update the marker only after config processing.
    if [ "$_cfs_result" -eq 0 ] &&
       { [ ! -f "$_cfs_version_file" ] || [ "$_cfs_old_version" != "$_cfs_version" ]; }; then
        if ! config_files_write_version "$_cfs_version_file" "$_cfs_version"; then
            _cfs_result=1
        fi
    fi

    rm -f "$_cfs_tmp"
    rmdir "$_cfs_lock" 2>/dev/null || true

    [ "$_cfs_result" -eq 0 ] || return 1

    if [ "$_cfs_changed" = true ]; then
        printf 'CONFIG_CHANGED:%s\n' "$_cfs_name"
    fi

    if [ "$_cfs_readonly" = true ]; then
        printf 'VOLUME:%s:%s:ro\n' "$_cfs_config" "$_cfs_target"
    else
        printf 'VOLUME:%s:%s\n' "$_cfs_config" "$_cfs_target"
    fi

    return 0
}

# ------------------------------------------------------------
# Prepare all config files declared by one application
# ------------------------------------------------------------

config_files_prepare() {
    _cfs_app_dir="$1"
    _cfs_app_name="$2"
    _cfs_app_json="$3"

    config_files_valid_app_name "$_cfs_app_name" || {
        config_files_error "invalid application name: $_cfs_app_name"
        return 1
    }

    if [ ! -d "$_cfs_app_dir" ]; then
        config_files_error "application directory is missing: $_cfs_app_dir"
        return 1
    fi

    config_files_check_absolute_path "$_cfs_app_dir" || return 1

    if [ -L "$_cfs_app_json" ] || [ ! -f "$_cfs_app_json" ] ||
       [ ! -r "$_cfs_app_json" ]; then
        config_files_error "manifest is missing, unsafe, or unreadable: $_cfs_app_json"
        return 1
    fi

    if [ ! -f "$CONFIG_FILES_PARSER" ] || [ ! -r "$CONFIG_FILES_PARSER" ]; then
        config_files_error "parser is missing: $CONFIG_FILES_PARSER"
        return 1
    fi

    if ! command -v awk >/dev/null 2>&1; then
        config_files_error "awk is not available"
        return 1
    fi

    config_files_validate_storage_root || return 1

    # In Bundle-SSOT mode the storage root is <app_dir>/configs and is created
    # per-config inside prepare_one.  Only create a global root when overridden.
    if [ -n "$CONFIG_FILES_ROOT" ]; then
        mkdir -p "$CONFIG_FILES_ROOT" || {
            config_files_error "cannot create config storage root: $CONFIG_FILES_ROOT"
            return 1
        }
        config_files_check_absolute_path "$CONFIG_FILES_ROOT" || return 1
    fi

    _cfs_parsed="$(mktemp /tmp/ravios-config-files-parsed.XXXXXX 2>/dev/null)" || {
        config_files_error "cannot create parser temporary file"
        return 1
    }
    _cfs_output="$(mktemp /tmp/ravios-config-files-output.XXXXXX 2>/dev/null)" || {
        config_files_error "cannot create output temporary file"
        rm -f "$_cfs_parsed"
        return 1
    }

    chmod 600 "$_cfs_parsed" "$_cfs_output" 2>/dev/null || {
        config_files_error "cannot secure temporary files"
        rm -f "$_cfs_parsed" "$_cfs_output"
        return 1
    }

    if ! awk -f "$CONFIG_FILES_PARSER" "$_cfs_app_json" > "$_cfs_parsed"; then
        config_files_error "manifest config_files validation failed"
        rm -f "$_cfs_parsed" "$_cfs_output"
        return 1
    fi

    _cfs_result=0

    while IFS='|' read -r _cfs_name _cfs_source _cfs_target _cfs_version _cfs_readonly; do
        [ -n "$_cfs_name" ] || continue

        if ! _cfs_one_output="$(
            config_files_prepare_one \
                "$_cfs_app_dir" \
                "$_cfs_app_name" \
                "$_cfs_name" \
                "$_cfs_source" \
                "$_cfs_target" \
                "$_cfs_version" \
                "$_cfs_readonly"
        )"; then
            _cfs_result=1
            break
        fi

        if ! printf '%s\n' "$_cfs_one_output" >> "$_cfs_output"; then
            config_files_error "cannot write mount output"
            _cfs_result=1
            break
        fi
    done < "$_cfs_parsed"

    rm -f "$_cfs_parsed"

    if [ "$_cfs_result" -ne 0 ]; then
        rm -f "$_cfs_output"
        return 1
    fi

    cat "$_cfs_output"
    _cfs_result=$?
    rm -f "$_cfs_output"

    return "$_cfs_result"
}
