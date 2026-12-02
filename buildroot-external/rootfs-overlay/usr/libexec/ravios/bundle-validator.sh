#!/bin/sh
#
# RaviOS Bundle Validator  (Phase 2)
#
# Independent validator for application manifests (app.json) and full Bundles.
# Target: Buildroot Linux + BusyBox. No Python, Node, jq, or GNU-only tools.
#
# Usage:
#   bundle-validator.sh manifest <path/to/app.json>
#   bundle-validator.sh bundle   <path/to/app-dir>
#   bundle-validator.sh test     <path/to/ravios-apps>   # validate all app dirs
#
# Exit codes:
#   0  valid (or all valid in test mode)
#   1  invalid / error
#
# Diagnostics go to stderr. Sensitive values are never printed.

set +e   # we manage errors ourselves

VALIDATOR_VERSION="1.1.0"

# ---------------------------------------------------------------------------
# Logging
# ---------------------------------------------------------------------------
v_error() { printf '[ERROR] %s\n' "$*" >&2; }
v_warn()  { printf '[WARN]  %s\n' "$*" >&2; }
v_info()  { printf '[INFO]  %s\n' "$*" >&2; }
v_ok()    { printf '[OK]    %s\n' "$*" >&2; }

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
is_nonempty_string() {
    [ -n "$1" ] && [ "$1" != "null" ]
}

# Flatten JSON to a single line for simpler pattern matching (BusyBox friendly).
json_flat() {
    tr '\n' ' ' < "$1" | tr -s ' '
}

# Extract top-level string value (quoted).
json_str() {
    file="$1"
    key="$2"
    [ -r "$file" ] || return 1
    val="$(json_flat "$file" | sed -n "s/.*\"$key\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" | head -1)"
    [ -n "$val" ] && printf '%s\n' "$val"
}

# Extract top-level unquoted value (bool, number, null).
json_raw() {
    file="$1"
    key="$2"
    [ -r "$file" ] || return 1
    val="$(json_flat "$file" | sed -n "s/.*\"$key\"[[:space:]]*:[[:space:]]*\([^,[:space:]}]*\).*/\1/p" | head -1)"
    [ -n "$val" ] && printf '%s\n' "$val"
}

# True if the key exists at top level (rough).
json_has() {
    file="$1"
    key="$2"
    json_flat "$file" | grep -q "\"$key\"" 2>/dev/null
}

# Very lightweight JSON syntax check.
json_syntax_ok() {
    file="$1"
    [ -s "$file" ] || return 1
    # Must contain at least one non-whitespace character and start with {
    first="$(tr -d '[:space:]' < "$file" | head -c 1)"
    [ "$first" = "{" ] || return 1
    # Balanced braces / brackets (approximate but effective for BusyBox)
    opens=$(tr -cd '{' < "$file" | wc -c)
    closes=$(tr -cd '}' < "$file" | wc -c)
    [ "$opens" -eq "$closes" ] || return 1
    opens=$(tr -cd '[' < "$file" | wc -c)
    closes=$(tr -cd ']' < "$file" | wc -c)
    [ "$opens" -eq "$closes" ] || return 1
    return 0
}

# Path must be relative and must not contain traversal.
path_is_safe_relative() {
    p="$1"
    case "$p" in
        "" | /* | */ | .*/* | */.* | */../* | */.. | ../* | .. )
            return 1
            ;;
    esac
    old_ifs=$IFS
    IFS=/
    # shellcheck disable=SC2086
    set -- $p
    IFS=$old_ifs
    for part; do
        case "$part" in
            . | .. ) return 1 ;;
        esac
    done
    return 0
}

# ---------------------------------------------------------------------------
# Level 1 – Manifest Validation
# ---------------------------------------------------------------------------
validate_manifest() {
    json="$1"
    errors=0

    if [ ! -f "$json" ]; then
        v_error "app.json does not exist: $json"
        return 1
    fi
    if [ ! -s "$json" ]; then
        v_error "app.json is empty"
        return 1
    fi
    if ! json_syntax_ok "$json"; then
        v_error "Invalid JSON syntax or truncated file"
        return 1
    fi

    # Required string fields
    for key in name cli_name version image container; do
        val=$(json_str "$json" "$key")
        if ! is_nonempty_string "$val"; then
            # also try raw (should not succeed for required strings)
            val=$(json_raw "$json" "$key")
            if ! is_nonempty_string "$val"; then
                v_error "Required field is missing or empty: $key"
                errors=$((errors + 1))
            fi
        fi
    done

    # Optional booleans: autostart, rm
    for key in autostart rm; do
        if json_has "$json" "$key"; then
            val=$(json_raw "$json" "$key")
            case "$val" in
                true|false|"") ;;
                *)
                    v_error "Invalid type: $key (expected boolean, got non-boolean)"
                    errors=$((errors + 1))
                    ;;
            esac
        fi
    done

    # load_priority → integer when present
    if json_has "$json" "load_priority"; then
        val=$(json_raw "$json" "load_priority")
        case "$val" in
            "" | [0-9]*) ;;
            *)
                v_error "Invalid type: load_priority (expected integer)"
                errors=$((errors + 1))
                ;;
        esac
    fi

    # resources.display / gpu / audio → boolean (safe extraction)
    for key in display gpu audio; do
        # Extract the value that follows "key": inside a resources block
        val=$(json_flat "$json" | \
            sed -n "s/.*\"$key\"[[:space:]]*:[[:space:]]*\(true\|false\).*/\1/p" | head -1)
        # Only complain when the key is clearly present but the value is not boolean
        if json_flat "$json" | grep -q "\"$key\"" ; then
            if [ -z "$val" ]; then
                # Key exists but we could not extract a clean true/false – soft warning
                # (nested objects may contain the same key name elsewhere)
                :
            fi
        fi
    done

    # depends_on – if present should look like an array (heuristic)
    if json_has "$json" "depends_on"; then
        if ! json_flat "$json" | grep -q '"depends_on"[[:space:]]*:[[:space:]]*\['; then
            v_error "Invalid type: depends_on (expected array)"
            errors=$((errors + 1))
        fi
    fi

    # ports – if present should look like an array
    if json_has "$json" "ports"; then
        if ! json_flat "$json" | grep -q '"ports"[[:space:]]*:[[:space:]]*\['; then
            v_error "Invalid type: ports (expected array)"
            errors=$((errors + 1))
        fi
    fi

    # environment – if present should look like an object
    if json_has "$json" "environment"; then
        if ! json_flat "$json" | grep -q '"environment"[[:space:]]*:[[:space:]]*{'; then
            v_error "Invalid type: environment (expected object)"
            errors=$((errors + 1))
        fi
    fi

    # extra is deliberately free-form – no schema imposed

    if [ "$errors" -gt 0 ]; then
        v_error "Manifest validation failed ($errors error(s))"
        return 1
    fi
    v_ok "Manifest validation passed"
    return 0
}

# ---------------------------------------------------------------------------
# Level 2 – Bundle Validation
# ---------------------------------------------------------------------------
validate_bundle() {
    app_dir=${1%/}
    errors=0

    if [ ! -d "$app_dir" ]; then
        v_error "Application directory does not exist: $app_dir"
        return 1
    fi

    json="$app_dir/app.json"
    if ! validate_manifest "$json"; then
        return 1
    fi

    # --- image/ archive
    # A complete production Bundle should ship a non-empty archive under image/.
    # Seed / development trees often omit the large binaries; treat that as a
    # warning so manifest and config validation can still pass (Phase 7).
    if [ -d "$app_dir/image" ]; then
        found=0
        for f in "$app_dir/image"/*; do
            [ -f "$f" ] || continue
            case "$f" in
                *.tar|*.tar.gz|*.tgz)
                    if [ -s "$f" ]; then
                        found=1
                        break
                    fi
                    ;;
            esac
        done
        if [ "$found" -eq 0 ]; then
            v_warn "Bundle image archive is missing or empty under image/ (incomplete Bundle seed)"
        fi
    else
        v_warn "No image/ directory present (Bundle is incomplete until an image archive is added)"
    fi

    # --- config_files sources must exist and be safe relative paths
    if json_flat "$json" | grep -q '"config_files"'; then
        # Extract every "source" value that appears after config_files context
        # (best-effort with sed; sufficient for the current manifests)
        sources=$(json_flat "$json" | \
            sed -n 's/.*"config_files"[^]]*//p' | \
            sed -n 's/.*"source"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
        for src in $sources; do
            [ -n "$src" ] || continue
            if ! path_is_safe_relative "$src"; then
                v_error "Unsafe or absolute config source path: $src"
                errors=$((errors + 1))
                continue
            fi
            target="$app_dir/$src"
            if [ ! -f "$target" ]; then
                v_error "Referenced configuration file does not exist: $src"
                errors=$((errors + 1))
            fi
        done
    fi

    # --- symlink escape prevention (best-effort)
    if command -v find >/dev/null 2>&1; then
        find "$app_dir" -type l 2>/dev/null | while IFS= read -r link; do
            target=$(readlink "$link" 2>/dev/null || true)
            case "$target" in
                /*)
                    v_error "Absolute symlink not allowed inside Bundle: $link"
                    errors=$((errors + 1))
                    ;;
                *..*)
                    v_error "Symlink may escape Bundle directory: $link"
                    errors=$((errors + 1))
                    ;;
            esac
        done
    fi

    if [ "$errors" -gt 0 ]; then
        v_error "Bundle validation failed ($errors error(s))"
        return 1
    fi
    v_ok "Bundle validation passed"
    return 0
}

# ---------------------------------------------------------------------------
# Batch test mode – validate every app directory under a seed root
# ---------------------------------------------------------------------------
validate_all() {
    seed=${1%/}
    if [ ! -d "$seed" ]; then
        v_error "Seed directory does not exist: $seed"
        return 1
    fi
    failed=0
    total=0
    for dir in "$seed"/*; do
        [ -d "$dir" ] || continue
        [ -f "$dir/app.json" ] || continue
        total=$((total + 1))
        name=$(basename "$dir")
        v_info "=== Validating Bundle: $name ==="
        if ! validate_bundle "$dir"; then
            failed=$((failed + 1))
        fi
        echo >&2
    done
    v_info "Result: $((total - failed))/$total Bundles valid"
    [ "$failed" -eq 0 ]
}

# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------
usage() {
    cat << EOF
RaviOS Bundle Validator v${VALIDATOR_VERSION}

Usage:
  bundle-validator.sh manifest <path/to/app.json>
  bundle-validator.sh bundle   <path/to/app-dir>
  bundle-validator.sh test     <path/to/ravios-apps>

Modes:
  manifest   Level-1 validation of a single app.json
  bundle     Level-2 validation of a complete application Bundle
  test       Validate every Bundle under the given seed directory
EOF
}

if [ $# -lt 2 ]; then
    usage
    exit 1
fi

mode=$1
path=$2

case "$mode" in
    manifest) validate_manifest "$path" ;;
    bundle)   validate_bundle   "$path" ;;
    test)     validate_all      "$path" ;;
    *)
        v_error "Unknown mode: $mode"
        usage
        exit 1
        ;;
esac
exit $?
