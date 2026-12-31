#!/usr/bin/env bash
# =============================================================================
#  KOX distribution detection + update-branch mapping (shared library)
#
#  Source this file; it defines functions only. Sourcing has NO side effects:
#  it does not detect the distro, touch the cache, or execute any external
#  command. In particular this file must NOT set `set -e/-o pipefail`, because
#  it is sourced by callers with their own shell options.
#
#  Supported distros: pika | arch | artix | unsupported
#
#  Test/override inputs (read from the environment on every call, so a test
#  may export them before or after sourcing):
#    KOX_DISTRO_OVERRIDE  Bypasses ALL detection (and the cache); its value is
#                         lower-cased and echoed verbatim (use "unsupported"
#                         to force the unsupported path in tests).
#    KOX_OS_RELEASE       Path to an os-release file (default /etc/os-release).
#    KOX_ARTIX_RELEASE    Path to the Artix marker file
#                         (default /etc/artix-release).
#    XDG_CACHE_HOME       Cache root; cache file is
#                         ${XDG_CACHE_HOME:-$HOME/.cache}/kox/distro.
#
#  Cache line format (exactly three fields):
#    "<distro> <os-release-mtime> <pikman-present:0|1>"
#  The pikman component matters because the debian+pikman fallback heuristic
#  can flip when pikman is installed/removed without os-release changing.
#  Re-detection happens when the cache is missing/unreadable/unparseable
#  (including the old two-field format), holds an unknown distro, or ANY
#  component differs from the current value. Written atomically (temp + mv).
# =============================================================================

# Lower-case stdin-free helper: _kox_lower <string>
_kox_lower() {
    printf '%s' "$1" | tr '[:upper:]' '[:lower:]'
}

# Echo the cache file path, recomputed from the CURRENT environment so tests
# can change XDG_CACHE_HOME between calls.
kox_distro_cache_file() {
    local base
    if [[ -n "${XDG_CACHE_HOME:-}" ]]; then
        base="$XDG_CACHE_HOME"
    elif [[ -n "${HOME:-}" ]]; then
        base="$HOME/.cache"
    else
        base="${TMPDIR:-/tmp}/kox-cache"
    fi
    printf '%s/kox/distro\n' "$base"
}

# Read ID and ID_LIKE from an os-release file WITHOUT sourcing it into the
# caller's shell. Echoes two lines: "<id>\n<id_like>\n" (empty if unreadable).
_kox_read_os_release() {
    local file="$1"
    if [[ ! -r "$file" ]]; then
        printf '\n\n'
        return 0
    fi
    (
        # os-release is KEY=value data; sourcing inside this subshell cannot
        # clobber the caller's variables or options.
        # shellcheck disable=SC1090
        . "$file" 2>/dev/null || true
        printf '%s\n%s\n' "${ID:-}" "${ID_LIKE:-}"
    )
}

# The actual detection, uncached. Echoes one of the four distro tokens.
_kox_detect_uncached() {
    local os_release artix_release
    os_release="${KOX_OS_RELEASE:-/etc/os-release}"
    artix_release="${KOX_ARTIX_RELEASE:-/etc/artix-release}"

    # 0. Explicit override bypasses every marker and heuristic.
    if [[ -n "${KOX_DISTRO_OVERRIDE:-}" ]]; then
        _kox_lower "$KOX_DISTRO_OVERRIDE"
        return 0
    fi

    # 1. The Artix release marker wins over os-release (matches the legacy
    #    detector and install.sh's detect_platform).
    if [[ -e "$artix_release" ]]; then
        printf 'artix\n'
        return 0
    fi

    local id="" id_like="" fields
    fields="$(_kox_read_os_release "$os_release")"
    id="$(_kox_lower "$(printf '%s' "$fields" | sed -n '1p')")"
    id_like="$(_kox_lower "$(printf '%s' "$fields" | sed -n '2p')")"

    # 2. Pika by name: ID or ID_LIKE contains "pika" (case-insensitive).
    #    Pika's exact ID is UNVERIFIED on hardware; this catches ID=pika,
    #    ID=pikaos, and any ID_LIKE variant.
    case "$id $id_like" in
        *pika*)
            printf 'pika\n'
            return 0
            ;;
    esac

    # 3. Debian-family base + pikman on PATH -> Pika. The spec phrases this as
    #    "ID_LIKE contains debian"; a real Debian os-release leaves ID_LIKE
    #    empty and sets ID=debian, so the token test covers ID *or* ID_LIKE.
    #    A stock Debian/Ubuntu box without pikman therefore does NOT match.
    local debian_like=0
    case " $id $id_like " in
        *" debian "*) debian_like=1 ;;
    esac
    if (( debian_like )); then
        if command -v pikman >/dev/null 2>&1; then
            printf 'pika\n'
            return 0
        fi
    fi

    # 4. Artix advertised through os-release too (preserves the legacy
    #    `*artix*` match, which ran before the arch match).
    case "$id $id_like" in
        *artix*)
            printf 'artix\n'
            return 0
            ;;
    esac

    # 5. Arch: ID=arch, ID_LIKE contains arch, or the CachyOS ID (whose
    #    ID_LIKE normally already carries arch; kept as a defensive match to
    #    preserve the old `*cachyos*` branch).
    if [[ "$id" == "arch" ]]; then
        printf 'arch\n'
        return 0
    fi
    case " $id_like " in
        *arch*)
            printf 'arch\n'
            return 0
            ;;
    esac
    if [[ "$id" == "cachyos" ]]; then
        printf 'arch\n'
        return 0
    fi

    # 6. Nothing matched. Never guess apt on an unknown distro.
    printf 'unsupported\n'
}

# Public cached detector. Echoes the distro token. Sets KOX_DISTRO_CACHE_HIT
# as a side channel for tests: 1 = served from cache, 0 = freshly detected and
# written, "override" = KOX_DISTRO_OVERRIDE bypassed cache.
kox_detect_distro() {
    # Override bypasses the cache entirely (no read, no write).
    if [[ -n "${KOX_DISTRO_OVERRIDE:-}" ]]; then
        KOX_DISTRO_CACHE_HIT="override"
        _kox_detect_uncached
        return 0
    fi

    local os_release mtime cache_file cache_dir
    os_release="${KOX_OS_RELEASE:-/etc/os-release}"
    if [[ -e "$os_release" ]]; then
        mtime="$(stat -c %Y -- "$os_release" 2>/dev/null || printf '0')"
    else
        mtime=0
    fi
    [[ "$mtime" =~ ^[0-9]+$ ]] || mtime=0

    local pikman_present=0
    if command -v pikman >/dev/null 2>&1; then
        pikman_present=1
    fi

    cache_file="$(kox_distro_cache_file)"

    # Cache hit only when ALL THREE components parse and match the current
    # values. Anything else (missing file, old two-field format, garbage
    # token, extra fields, pikman flipped) falls through to re-detection.
    local cached_d="" cached_m="" cached_p="" cached_rest=""
    if [[ -f "$cache_file" ]]; then
        IFS=' ' read -r cached_d cached_m cached_p cached_rest < "$cache_file" 2>/dev/null || true
        case "$cached_d" in
            pika|arch|artix|unsupported) ;;
            *) cached_d="" ;;
        esac
        case "$cached_p" in
            0|1) ;;
            *) cached_p="" ;;
        esac
        if [[ -n "$cached_rest" ]]; then
            cached_d=""
        fi
        if [[ -n "$cached_d" && "$cached_m" == "$mtime" && "$cached_p" == "$pikman_present" ]]; then
            KOX_DISTRO_CACHE_HIT=1
            printf '%s\n' "$cached_d"
            return 0
        fi
    fi

    local distro
    distro="$(_kox_detect_uncached)"
    KOX_DISTRO_CACHE_HIT=0

    # Best-effort atomic cache write. Detection must still succeed if the
    # cache directory cannot be created or written.
    cache_dir="$(dirname -- "$cache_file")"
    if mkdir -p -- "$cache_dir" 2>/dev/null; then
        local tmp=""
        if tmp="$(mktemp "$cache_dir/.distro.XXXXXX" 2>/dev/null)"; then
            if printf '%s %s %s\n' "$distro" "$mtime" "$pikman_present" > "$tmp" 2>/dev/null; then
                if ! mv -f -- "$tmp" "$cache_file" 2>/dev/null; then
                    rm -f -- "$tmp" 2>/dev/null || true
                fi
            else
                rm -f -- "$tmp" 2>/dev/null || true
            fi
        fi
    fi

    printf '%s\n' "$distro"
}

# Map a distro token to the git branch `kox update` must fast-forward.
#   pika  -> pika-port
#   arch  -> arch-port   (unchanged from the audit's KOX_BRANCH_ARCH)
#   artix -> main        (unchanged from the audit's KOX_BRANCH_ARTIX)
# Returns 1 (and prints nothing) for an unsupported/unknown token.
# An optional first argument supplies an already-detected distro; otherwise
# detection runs (and uses the cache).
kox_update_branch() {
    local distro="${1:-}"
    if [[ -z "$distro" ]]; then
        distro="$(kox_detect_distro)"
    fi
    case "$distro" in
        pika)  printf 'pika-port\n' ;;
        arch)  printf 'arch-port\n' ;;
        artix) printf 'main\n' ;;
        *)     return 1 ;;
    esac
}
