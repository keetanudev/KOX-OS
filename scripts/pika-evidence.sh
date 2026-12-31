#!/usr/bin/env bash
# =============================================================================
#  scripts/pika-evidence.sh — Phase 8 F8: read-only Pika port evidence collector
#
#  Safe on ANY distro and NEVER uses sudo/apt/pacman to change the system. It
#  only reads os-release, package metadata (apt-cache policy), unit-file
#  listings, font listings, and pikman help/version, then writes one report:
#
#      ~/kox-pika-evidence.txt
#
#  Override the destination with KOX_PIKA_EVIDENCE_OUT=/path/file (used by the
#  fixture test). Missing tools are recorded as "(not found)" rather than
#  failing. A short summary is echoed to stdout.
#
#  This script does NOT install, upgrade, enable, start, or remove anything.
# =============================================================================
set -u

OUT="${KOX_PIKA_EVIDENCE_OUT:-${HOME:-/tmp}/kox-pika-evidence.txt}"

PACKAGES=(
    quickshell hyprland hyprlock hypridle hyprpaper
    xdg-desktop-portal-hyprland cliphist
    adw-gtk3-theme adw-gtk-theme
    firefox fastfetch wf-recorder wireplumber
    sddm papirus-icon-theme gir1.2-gtklayershell-0.1
)
# System-level units (NetworkManager/bluetooth) plus the PipeWire user units.
SYSTEM_UNITS=(NetworkManager bluetooth)
USER_UNITS=(pipewire pipewire-pulse wireplumber)

mkdir -p -- "$(dirname -- "$OUT")" 2>/dev/null || {
    printf 'pika-evidence: cannot create output directory for %s\n' "$OUT" >&2
    exit 1
}

APT_AVAILABLE=0
APT_MISSING=0
NERD_LINES=0
SYS_UNIT_LINES=0
USER_UNIT_LINES=0
PIKMAN_PRESENT=0

{
    printf 'KOX Pika port evidence\n'
    printf 'Generated (UTC): %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || printf 'unknown')"
    printf 'Host: %s\n' "$(uname -a 2>/dev/null || printf 'uname unavailable')"
    printf 'Output: %s\n' "$OUT"

    printf '\n==================== /etc/os-release ====================\n'
    if [[ -r /etc/os-release ]]; then
        cat /etc/os-release
    else
        printf '(unreadable or missing /etc/os-release)\n'
    fi
    if [[ -r /etc/artix-release ]]; then
        printf '\n/etc/artix-release:\n'; cat /etc/artix-release
    fi

    printf '\n==================== pikman ====================\n'
    if command -v pikman >/dev/null 2>&1; then
        PIKMAN_PRESENT=1
        printf 'path: %s\n' "$(command -v pikman)"
        printf '\n$ pikman --version\n'
        pikman --version 2>&1 || printf '(pikman --version exited non-zero)\n'
        printf '\n$ pikman upgrade --help\n'
        pikman upgrade --help 2>&1 || printf '(pikman upgrade --help exited non-zero)\n'
        printf '\n$ pikman --flatpak update --help\n'
        pikman --flatpak update --help 2>&1 || printf '(pikman --flatpak update --help unavailable/non-zero)\n'
    else
        printf 'pikman not found on PATH\n'
    fi

    printf '\n==================== apt-cache policy ====================\n'
    if command -v apt-cache >/dev/null 2>&1; then
        local_policy=""
        candidate=""
        for pkg in "${PACKAGES[@]}"; do
            printf '\n### %s\n' "$pkg"
            local_policy="$(apt-cache policy "$pkg" 2>&1 || true)"
            printf '%s\n' "$local_policy"
            candidate="$(printf '%s\n' "$local_policy" | awk '/Candidate:/ { print $2; exit }')"
            if [[ -n "$candidate" && "$candidate" != "(none)" ]]; then
                APT_AVAILABLE=$((APT_AVAILABLE + 1))
            else
                APT_MISSING=$((APT_MISSING + 1))
            fi
        done
    else
        printf 'apt-cache not found on PATH (expected on Pika/Debian; absent on Arch)\n'
    fi

    printf '\n==================== systemd system units ====================\n'
    if command -v systemctl >/dev/null 2>&1; then
        for unit in "${SYSTEM_UNITS[@]}" "${USER_UNITS[@]}"; do
            printf '\n### system: %s.service\n' "$unit"
            out="$(systemctl list-unit-files --no-legend --no-pager "$unit.service" 2>&1 || true)"
            printf '%s\n' "${out:-(no matching unit file)}"
            [[ -n "$out" ]] && SYS_UNIT_LINES=$((SYS_UNIT_LINES + 1))
        done

        printf '\n==================== systemd USER units (PipeWire) ====================\n'
        for unit in "${USER_UNITS[@]}"; do
            printf '\n### user: %s.service\n' "$unit"
            out="$(systemctl --user list-unit-files --no-legend --no-pager "$unit.service" 2>&1 || true)"
            printf '%s\n' "${out:-(no matching user unit file / no user bus)}"
            [[ -n "$out" ]] && USER_UNIT_LINES=$((USER_UNIT_LINES + 1))
        done
    else
        printf 'systemctl not found on PATH\n'
    fi

    printf '\n==================== fonts (fc-list | grep -i nerd) ====================\n'
    if command -v fc-list >/dev/null 2>&1; then
        nerd="$(fc-list 2>/dev/null | grep -i nerd || true)"
        if [[ -n "$nerd" ]]; then
            printf '%s\n' "$nerd"
            NERD_LINES="$(printf '%s\n' "$nerd" | wc -l | tr -d ' ')"
        else
            printf '(no Nerd-font family reported by fc-list)\n'
        fi
    else
        printf 'fc-list not found on PATH\n'
    fi

    printf '\n==================== end of report ====================\n'
} > "$OUT"

# ---- stdout summary (the report itself is the artifact) -------------------
printf 'KOX Pika evidence written to: %s\n' "$OUT"
printf '  os-release: '
grep -E '^(PRETTY_NAME|ID|VERSION_CODENAME)=' "$OUT" 2>/dev/null | tr '\n' ' ' || true
printf '\n'
if (( PIKMAN_PRESENT )); then
    printf '  pikman: present (version + upgrade/flatpak help captured)\n'
else
    printf '  pikman: absent\n'
fi
if command -v apt-cache >/dev/null 2>&1; then
    printf '  apt candidates: %s available, %s missing/none (of %s queried)\n' \
        "$APT_AVAILABLE" "$APT_MISSING" "${#PACKAGES[@]}"
else
    printf '  apt-cache: not present (package policy section skipped)\n'
fi
if command -v systemctl >/dev/null 2>&1; then
    printf '  unit files: %s system match(es), %s user match(es)\n' \
        "$SYS_UNIT_LINES" "$USER_UNIT_LINES"
fi
printf '  nerd font entries: %s\n' "${NERD_LINES:-0}"
printf '  (read-only: no sudo, no install/upgrade/service changes)\n'
