#!/usr/bin/env bash
# =============================================================================
#  K.OX installer
#
#  Deploys the K.OX desktop on a fresh Artix Linux (OpenRC), Arch Linux
#  (systemd), CachyOS (systemd) or PikaOS (Debian Sid, systemd) installation.
#  Pika uses apt-get (never pikman) with packages/pika.map; see Phase 4.
#  Run it as your normal user from the root of the KOX-OS repository:
#
#      ./install.sh
#
#  The installer is idempotent: existing configuration is backed up, pacman
#  uses --needed (apt-get install -y is naturally idempotent on Pika), and
#  every appended shell block is guarded by a marker. The init system is
#  detected automatically; KOX_INIT=openrc|systemd and KOX_DISTRO_OVERRIDE=
#  pika|arch|artix are test overrides and must still agree with each other.
# =============================================================================
set -Eeuo pipefail

# -----------------------------------------------------------------------------
# Presentation
# -----------------------------------------------------------------------------
if [[ -t 1 ]]; then
    RESET=$'\033[0m'
    BOLD=$'\033[1m'
    DIM=$'\033[2m'
    RED=$'\033[91m'
    GREEN=$'\033[92m'
    YELLOW=$'\033[93m'
    BLUE=$'\033[94m'
    MAGENTA=$'\033[95m'
    CYAN=$'\033[96m'
    WHITE=$'\033[97m'
    PINK=$'\033[38;5;212m'
else
    RESET='' BOLD='' DIM='' RED='' GREEN='' YELLOW='' BLUE='' MAGENTA='' CYAN='' WHITE='' PINK=''
fi

WARNINGS=0

info() { printf '%s[ INFO ]%s %s\n' "$BLUE" "$RESET" "$*"; }
ok()   { printf '%s[  OK  ]%s %s\n' "$GREEN" "$RESET" "$*"; }
warn() { WARNINGS=$((WARNINGS + 1)); printf '%s[ WARN ]%s %s\n' "$YELLOW" "$RESET" "$*" >&2; }
fail() { printf '%s[ FAIL ]%s %s\n' "$RED" "$RESET" "$*" >&2; }
die() {
    fail "$*"
    if [[ -n "${INSTALL_MANIFEST_FILE:-}" ]]; then
        INSTALL_FAILED+=("die: $*")
        write_install_manifest || true
    fi
    exit 1
}
step() { printf '\n%s%s[ STEP ]%s %s%s%s\n' "$BOLD" "$MAGENTA" "$RESET" "$BOLD" "$*" "$RESET"; }

trap install_err_report ERR

# ERR handler: same headline as before, plus (Phase 9 I2) the failing line is
# recorded in the install manifest and both log/manifest paths are printed.
install_err_report() {
    local rc=$?
    printf '\n%s[ FAIL ]%s Unexpected error on line %s: %s\n' "$RED" "$RESET" "$LINENO" "$BASH_COMMAND" >&2
    if [[ -n "${INSTALL_MANIFEST_FILE:-}" ]]; then
        INSTALL_FAILED+=("line $LINENO: $BASH_COMMAND")
        write_install_manifest || true
        printf '  Install log: %s\n' "${INSTALL_LOG_FILE:-unknown}" >&2
        printf '  Install manifest: %s\n' "$INSTALL_MANIFEST_FILE" >&2
    fi
    return "$rc"
}

print_banner() {
    printf '\n%s%s' "$PINK" "$BOLD"
    cat <<'BANNER'
  ██╗  ██╗       ██████╗ ██╗  ██╗
  ██║ ██╔╝      ██╔═══██╗ ╚██╗██╔╝
  █████╔╝       ██║   ██║  ╚███╔╝
  ██╔═██╗   ██  ██║   ██║  ██╔██╗
  ██║  ██╗  ██  ╚██████╔╝ ██╔╝ ██╗
  ╚═╝  ╚═╝       ╚═════╝  ╚═╝  ╚═╝
BANNER
    printf '%s\n' "$RESET"
    printf "  %sK.OX (Keetanu's Operating Extension)%s\n" "$DIM" "$RESET"
    printf '  %s%s%s\n' "$DIM" "${PLATFORM_LABEL:-Artix Linux + Hyprland + OpenRC}" "$RESET"
}

# -----------------------------------------------------------------------------
# Locate the repository and the target account
# -----------------------------------------------------------------------------
SCRIPT_SOURCE="${BASH_SOURCE[0]:-$0}"
if command -v readlink >/dev/null 2>&1; then
    SCRIPT_SOURCE="$(readlink -f -- "$SCRIPT_SOURCE" 2>/dev/null || printf '%s' "$SCRIPT_SOURCE")"
fi
SCRIPT_DIR="$(cd -- "$(dirname -- "$SCRIPT_SOURCE")" && pwd)"
REPO_DIR="$SCRIPT_DIR"

TARGET_USER="$(id -un)"
TARGET_HOME="${HOME:-}"
if [[ -z "$TARGET_HOME" ]]; then
    TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
fi
PROFILE_FILE="$TARGET_HOME/.bash_profile"
WALLPAPER_DIR="$TARGET_HOME/Pictures/Wallpapers"

BACKUP_DIR=""
PIKA_BACKUP_DIR=""
DRY_RUN=0
OFFLINE=0
RESTORE_DIR=""
RESTORE_LATEST=0
DISTRO_BRANCH=""
# Phase 9 I2 install journal (populated by setup_install_logging in real runs;
# empty in dry-run/restore/sourced contexts).
INSTALL_LOG_FILE=""
INSTALL_MANIFEST_FILE=""
INSTALL_RUN_ID=""
INSTALL_INSTALLED=()
INSTALL_SKIPPED=()
INSTALL_FAILED=()
QUICKSHELL_PATH="unset"
ADW_FALLBACK_PATH="unset"
FONT_PATH="unset"
KOX_USER_NAME=""
SUDO_KEEPALIVE_PID=""
PLATFORM_LABEL=""
DISTRO_ID=""
DISTRO_LIKE=""
DISTRO_FAMILY=""
INIT_SYSTEM=""
SYSTEMD_RUNNING=0

PATH_BEGIN="# >>> KOX OS PATH >>>"
PATH_END="# <<< KOX OS PATH <<<"
AUTOLOGIN_BEGIN="# >>> KOX OS autologin >>>"
AUTOLOGIN_END="# <<< KOX OS autologin <<<"

# -----------------------------------------------------------------------------
# Packages
#
# Notes:
#   - Artix splits OpenRC init scripts into *-openrc packages; Arch gets the
#     units from the main packages and uses systemd-logind instead of elogind.
#   - pipewire-pulse has no OpenRC user service here; K.OX starts it at session
#     login through kox-pulse-autostart. On systemd the socket units cover it.
#   - swww and inter-font are intentionally not listed: they are absent from
#     the configured Artix repositories, and K.OX uses hyprpaper and the bundled
#     font set instead, so the shared list stays portable.
#   - Every name below is also present in the Arch official repositories
#     (verified against archlinux.org on 2026-11-24).
# -----------------------------------------------------------------------------
PACKAGES_COMMON=(
    # Compositor and session
    hyprland
    hyprpaper
    hyprlock
    hypridle
    xorg-xwayland

    # Desktop shell
    waybar
    foot
    firefox
    fuzzel
    mako
    quickshell

    # K.OX panels and scaling engine
    python
    python-gobject
    python-cairo
    gtk3
    gtk-layer-shell
    dconf

    # Audio
    pipewire
    pipewire-pulse
    pipewire-alsa
    wireplumber
    libpulse

    # Networking
    networkmanager
    wpa_supplicant

    # Bluetooth
    bluez
    bluez-utils
    blueman

    # Power and hardware
    power-profiles-daemon
    upower
    udiskie
    brightnessctl

    # Session services and portals
    dbus
    polkit
    polkit-gnome
    xdg-desktop-portal
    xdg-desktop-portal-gtk
    xdg-desktop-portal-hyprland

    # Utilities used by K.OX and its pickers
    jq
    ffmpeg
    fastfetch
    grim
    slurp
    hyprpicker
    wl-clipboard
    cliphist
    libnotify
    xdg-utils
    git

    # Keybind/panel surface (Super+Space/D, Super+Escape, Super+Shift+F,
    # audio/media keys, Print capture/record, Super+Shift+N/CTRL+T, ...)
    playerctl
    wf-recorder
    nautilus
    micro
    btop

    # GTK themes named by kox-theme's THEMES table. adw-gtk-theme installs
    # the adw-gtk3 / adw-gtk3-dark themes and is available on both Arch and
    # Artix. The remaining table themes are optional and are attempted
    # best-effort through an AUR helper below (never a hard failure).
    adw-gtk-theme

    # Fonts
    ttf-jetbrains-mono-nerd
    ttf-nerd-fonts-symbols
    noto-fonts
)

PACKAGES_OPENRC=(
    pipewire-openrc
    wireplumber-openrc
    networkmanager-openrc
    bluez-openrc
    power-profiles-daemon-openrc
    dbus-openrc
    elogind
    elogind-openrc
)

PACKAGES_SYSTEMD=()

# GTK themes referenced by kox-theme that are not in the shared official
# package set. They are optional: a missing AUR helper only warns, and an
# individual failure never aborts the install. materia-gtk-theme is official
# on Arch; the helper resolves it from the repositories there and on Artix it
# degrades to a warning when unavailable.
PACKAGES_AUR_GTK=(
    nordic-theme
    orchis-theme-git
    materia-gtk-theme
    ant-dracula-gtk-theme
    catppuccin-gtk-theme-mocha
    everforest-gtk-theme-git
    tokyonight-gtk-theme-git
)

PACKAGES=()

# -----------------------------------------------------------------------------
# Helpers
# -----------------------------------------------------------------------------
start_sudo_keepalive() {
    # Keep the sudo timestamp fresh during the long package installation.
    ( while kill -0 "$$" 2>/dev/null; do sudo -n true 2>/dev/null || exit 0; sleep 50; done ) &
    SUDO_KEEPALIVE_PID=$!
    trap 'write_install_manifest; stop_sudo_keepalive' EXIT
}

stop_sudo_keepalive() {
    if [[ -n "${SUDO_KEEPALIVE_PID:-}" ]]; then
        kill "$SUDO_KEEPALIVE_PID" 2>/dev/null || true
        wait "$SUDO_KEEPALIVE_PID" 2>/dev/null || true
        SUDO_KEEPALIVE_PID=""
    fi
}

check_internet() {
    local url
    local -a urls=(https://artixlinux.org https://archlinux.org)
    if [[ "${DISTRO_FAMILY:-}" == pika ]]; then
        urls=(https://deb.debian.org https://www.debian.org)
    fi

    if command -v curl >/dev/null 2>&1; then
        for url in "${urls[@]}"; do
            if curl -fsSL --max-time 10 -o /dev/null "$url" 2>/dev/null; then
                return 0
            fi
        done
    fi

    if command -v wget >/dev/null 2>&1; then
        for url in "${urls[@]}"; do
            if wget -q --spider --timeout=10 "$url" 2>/dev/null; then
                return 0
            fi
        done
    fi

    # Last resorts that do not depend on curl/wget being installed yet.
    if command -v timeout >/dev/null 2>&1; then
        if timeout 6 bash -c 'exec 3<>/dev/tcp/1.1.1.1/443' 2>/dev/null; then
            return 0
        fi
    fi
    if command -v ping >/dev/null 2>&1; then
        if ping -c 1 -W 3 1.1.1.1 2>/dev/null; then
            return 0
        fi
    fi

    return 1
}

service_enabled() {
    if [[ "$INIT_SYSTEM" == systemd ]]; then
        local state root_arg=()
        (( SYSTEMD_RUNNING )) || root_arg=(--root=/)
        state="$(systemctl "${root_arg[@]}" is-enabled "$1" 2>/dev/null || true)"
        [[ "$state" == enabled || "$state" == static ||
            "$state" == alias || "$state" == indirect ]]
        return
    fi

    rc-update show 2>/dev/null |
        awk -v svc="$1" '$1 == svc { found = 1 } END { exit(found ? 0 : 1) }'
}

user_service_enabled() {
    if [[ "$INIT_SYSTEM" == systemd ]]; then
        systemctl --user is-enabled --quiet "$1" 2>/dev/null
        return
    fi

    rc-update --user show 2>/dev/null |
        awk -v svc="$1" '$1 == svc { found = 1 } END { exit(found ? 0 : 1) }'
}

find_system_service() {
    local candidate unit root_arg=()
    if [[ "$INIT_SYSTEM" == systemd ]]; then
        (( SYSTEMD_RUNNING )) || root_arg=(--root=/)
        for candidate in "$@"; do
            unit="${candidate%.service}.service"
            if systemctl "${root_arg[@]}" list-unit-files --no-legend --no-pager "$unit" 2>/dev/null |
                awk -v u="$unit" '$1 == u { found = 1 } END { exit(found ? 0 : 1) }'; then
                printf '%s\n' "${unit%.service}"
                return 0
            fi
        done
        return 1
    fi

    for candidate in "$@"; do
        if [[ -x "/etc/init.d/$candidate" ]]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    return 1
}

enable_system_unit_offline() {
    # systemd is not PID 1 here (image/chroot provisioning). `--root=/`
    # writes the wants symlinks without contacting a manager.
    sudo systemctl --root=/ --no-reload enable "$1"
}

ensure_system_service() {
    local label="$1"
    shift
    local svc

    if ! svc="$(find_system_service "$@")"; then
        if [[ "$INIT_SYSTEM" == systemd ]]; then
            warn "No systemd unit found for $label (tried: $*)."
        else
            warn "No OpenRC init script found for $label (tried: $*)."
        fi
        return 0
    fi

    if service_enabled "$svc"; then
        info "$svc is already enabled."
    else
        info "Enabling $svc ..."
        if [[ "$INIT_SYSTEM" == systemd ]]; then
            if (( SYSTEMD_RUNNING )); then
                if sudo systemctl enable "$svc" >/dev/null 2>&1; then
                    ok "$svc enabled."
                else
                    warn "Could not enable $svc."
                fi
            elif enable_system_unit_offline "$svc" >/dev/null 2>&1; then
                ok "$svc enabled for the next boot."
            else
                warn "Could not enable $svc offline."
            fi
        elif sudo rc-update add "$svc" default >/dev/null 2>&1; then
            ok "$svc enabled in the default runlevel."
        else
            warn "Could not enable $svc."
        fi
    fi

    if [[ "$INIT_SYSTEM" == systemd ]] && (( ! SYSTEMD_RUNNING )); then
        info "Offline install: $svc starts on the next boot."
        return 0
    fi

    if [[ "$INIT_SYSTEM" == systemd ]]; then
        if systemctl is-active --quiet "$svc"; then
            ok "$svc is already running."
        else
            info "Starting $svc ..."
            if sudo systemctl start "$svc" >/dev/null 2>&1; then
                ok "$svc started."
            else
                warn "Could not start $svc. Check: sudo systemctl status $svc"
            fi
        fi
        return 0
    fi

    if sudo rc-service "$svc" status >/dev/null 2>&1; then
        ok "$svc is already running."
    else
        info "Starting $svc ..."
        if sudo rc-service "$svc" start >/dev/null 2>&1; then
            ok "$svc started."
        else
            warn "Could not start $svc. Check: sudo rc-service $svc start"
        fi
    fi
}

ensure_user_service() {
    local svc="$1"
    local label="${2:-$1}"

    if [[ "$INIT_SYSTEM" == systemd ]]; then
        if (( ! SYSTEMD_RUNNING )); then
            info "Offline install: $label starts with the first Hyprland login via kox-pulse-autostart."
            return 0
        fi

        if user_service_enabled "$svc"; then
            info "$label user unit is already enabled."
        else
            info "Enabling $label user unit ..."
            if systemctl --user enable "$svc" >/dev/null 2>&1; then
                ok "$label user unit enabled."
            else
                warn "Could not enable the $label user unit."
            fi
        fi

        if systemctl --user is-active --quiet "$svc"; then
            ok "$label user unit is already running."
        else
            info "Starting $label user unit ..."
            if systemctl --user start "$svc" >/dev/null 2>&1; then
                ok "$label user unit started."
            else
                warn "Could not start the $label user unit. Check: systemctl --user status $svc"
            fi
        fi
        return 0
    fi

    if [[ ! -x "/etc/user/init.d/$svc" ]]; then
        warn "No OpenRC user service found for $label ($svc)."
        return 0
    fi

    if user_service_enabled "$svc"; then
        info "$svc user service is already enabled."
    else
        info "Enabling $svc user service ..."
        if rc-update --user add "$svc" default >/dev/null 2>&1; then
            ok "$svc user service enabled."
        else
            warn "Could not enable the $svc user service."
        fi
    fi

    if rc-service --user "$svc" status >/dev/null 2>&1; then
        ok "$svc user service is already running."
    else
        info "Starting $svc user service ..."
        if rc-service --user "$svc" start >/dev/null 2>&1; then
            ok "$svc user service started."
        else
            warn "Could not start the $svc user service. Check: rc-service --user $svc start"
        fi
    fi
}

# -----------------------------------------------------------------------------
# Platform detection
#
# K.OX ships one tree that runs on the Artix/OpenRC development box and on the
# Arch/systemd SATA machine. Detect the init system instead of assuming either:
# running from an Arch ISO or a chroot has systemd installed but not PID 1, so
# service setup has an explicit offline path.
# -----------------------------------------------------------------------------
detect_platform() {
    # Same markers as `kox detect_distro`: Artix ships /etc/artix-release,
    # while Arch and CachyOS are identified through /etc/os-release.
    DISTRO_ID=""
    DISTRO_LIKE=""
    if [[ -e /etc/artix-release ]]; then
        DISTRO_ID=artix
    fi
    if [[ -r /etc/os-release ]]; then
        # shellcheck disable=SC1091
        . /etc/os-release
        DISTRO_ID="${DISTRO_ID:-${ID:-}}"
        DISTRO_LIKE="${ID_LIKE:-}"
    fi
    [[ -n "$DISTRO_ID" ]] || die "Cannot identify the distribution (/etc/artix-release, /etc/os-release)."

    # Pika first (its ID is not yet fully verified on hardware, so match any
    # pika token), then Artix, then Arch. CachyOS sets ID=cachyos with
    # ID_LIKE=arch; match both defensively. Pika additionally falls back to a
    # Debian-family base with pikman on PATH -- the same heuristic as
    # lib/distro.sh, covering a Debian os-release whose ID_LIKE is empty.
    # KOX_DISTRO_OVERRIDE (pika|arch|artix) bypasses this case for fixtures.
    case "${KOX_DISTRO_OVERRIDE:-}" in
        pika|arch|artix)
            DISTRO_FAMILY="$KOX_DISTRO_OVERRIDE"
            ;;
        "")
            case "${DISTRO_ID} ${DISTRO_LIKE}" in
                *pika*|*Pika*|*PIKA*) DISTRO_FAMILY=pika ;;
                *artix*) DISTRO_FAMILY=artix ;;
                *arch*|*cachyos*) DISTRO_FAMILY=arch ;;
                *)
                    case " ${DISTRO_ID} ${DISTRO_LIKE} " in
                        *" debian "*)
                            if command -v pikman >/dev/null 2>&1; then
                                DISTRO_FAMILY=pika
                            else
                                die "K.OX supports Artix (OpenRC), Arch/CachyOS (systemd) and PikaOS (systemd); detected: ${PRETTY_NAME:-unknown}. Plain Debian without pikman is not classified as Pika."
                            fi
                            ;;
                        *)
                            die "K.OX supports Artix (OpenRC), Arch/CachyOS (systemd) and PikaOS (systemd); detected: ${PRETTY_NAME:-unknown}."
                            ;;
                    esac
                    ;;
            esac
            ;;
        *)
            die "KOX_DISTRO_OVERRIDE must be pika, arch or artix (got: $KOX_DISTRO_OVERRIDE)."
            ;;
    esac

    # Update branch for this distro (mirrors lib/distro.sh kox_update_branch).
    case "$DISTRO_FAMILY" in
        pika) DISTRO_BRANCH="pika-port" ;;
        arch) DISTRO_BRANCH="arch-port" ;;
        artix) DISTRO_BRANCH="main" ;;
        *) die "Unsupported distribution family '${DISTRO_FAMILY:-unknown}' (supported: pika, arch, artix)." ;;
    esac

    case "${KOX_INIT:-auto}" in
        auto)
            if [[ -d /run/systemd/system ]]; then
                INIT_SYSTEM=systemd
            elif command -v rc-update >/dev/null 2>&1 &&
                command -v rc-service >/dev/null 2>&1; then
                INIT_SYSTEM=openrc
            elif command -v systemctl >/dev/null 2>&1; then
                INIT_SYSTEM=systemd
            else
                die "Could not determine the init system (neither OpenRC nor systemd found)."
            fi
            ;;
        openrc|systemd)
            INIT_SYSTEM="$KOX_INIT"
            ;;
        *)
            die "KOX_INIT must be 'auto', 'openrc' or 'systemd'."
            ;;
    esac

    if [[ "$INIT_SYSTEM" == systemd ]]; then
        command -v systemctl >/dev/null 2>&1 ||
            die "systemd (systemctl) is required but was not found."
        SYSTEMD_RUNNING=0
        [[ -d /run/systemd/system ]] && SYSTEMD_RUNNING=1
        PLATFORM_LABEL="${PRETTY_NAME:-Arch Linux} + Hyprland + systemd"
    else
        command -v rc-update >/dev/null 2>&1 ||
            die "OpenRC (rc-update) is required but was not found."
        command -v rc-service >/dev/null 2>&1 ||
            die "OpenRC (rc-service) is required but was not found."
        PLATFORM_LABEL="${PRETTY_NAME:-Artix Linux} + Hyprland + OpenRC"
    fi

    # Each distro keeps the init it ships. A mixed pairing installs a desktop
    # that looks complete but cannot start its services.
    if [[ "$DISTRO_FAMILY" == arch && "$INIT_SYSTEM" != systemd ]]; then
        die "Arch Linux and CachyOS are supported with systemd only (KOX_INIT=$INIT_SYSTEM)."
    fi
    if [[ "$DISTRO_FAMILY" == artix && "$INIT_SYSTEM" != openrc ]]; then
        die "Artix Linux is supported with OpenRC only (KOX_INIT=$INIT_SYSTEM)."
    fi
    if [[ "$DISTRO_FAMILY" == pika && "$INIT_SYSTEM" != systemd ]]; then
        die "PikaOS is supported with systemd only (KOX_INIT=$INIT_SYSTEM)."
    fi

    PACKAGES=("${PACKAGES_COMMON[@]}")
    if [[ "$INIT_SYSTEM" == openrc ]]; then
        PACKAGES+=("${PACKAGES_OPENRC[@]}")
    else
        PACKAGES+=("${PACKAGES_SYSTEMD[@]}")
    fi
}

# -----------------------------------------------------------------------------
# Installer stages
# -----------------------------------------------------------------------------
validate_repo_completeness() {
    [[ -d "$REPO_DIR/.config" ]] || die "Repository is incomplete: missing $REPO_DIR/.config"
    [[ -d "$REPO_DIR/.local" ]] || die "Repository is incomplete: missing $REPO_DIR/.local"
    [[ -d "$REPO_DIR/.local/bin" ]] || die "Repository is incomplete: missing $REPO_DIR/.local/bin"
    [[ -r "$REPO_DIR/.config/kox-pickers/kox-coverflow.qml" ]] ||
        die "Repository is incomplete: missing $REPO_DIR/.config/kox-pickers/kox-coverflow.qml (theme picker would fall back to fuzzel)"
    [[ -r "$REPO_DIR/.local/bin/kox-pickers/kox-coverflow" ]] ||
        die "Repository is incomplete: missing $REPO_DIR/.local/bin/kox-pickers/kox-coverflow"
    [[ -r "$REPO_DIR/.local/bin/kox-pickers/kox-theme" ]] ||
        die "Repository is incomplete: missing $REPO_DIR/.local/bin/kox-pickers/kox-theme"
    [[ -r "$REPO_DIR/.local/bin/kox-pickers/kox-wallpaper" ]] ||
        die "Repository is incomplete: missing $REPO_DIR/.local/bin/kox-pickers/kox-wallpaper"
    [[ -r "$REPO_DIR/.local/bin/kox-pickers/kox-bar" ]] ||
        die "Repository is incomplete: missing $REPO_DIR/.local/bin/kox-pickers/kox-bar"
    [[ -d "$REPO_DIR/wallpapers" ]] ||
        die "Repository is incomplete: missing $REPO_DIR/wallpapers (theme previews and wallpapers would be blank)"

    # Bar styles: shared UI ships in-repo, staged to ~/.local/share/kox/bar-styles.
    [[ -d "$REPO_DIR/bar-styles" ]] ||
        die "Repository is incomplete: missing $REPO_DIR/bar-styles (kox bar would have no styles)"
    # v2.1 menu toolchain (kox-menu/sudo/caffeine + data): the GUI-first
    # surface is load-bearing now; fail before touching the live system
    # if any piece is missing from the shipped trees.
    local kox_tool
    for kox_tool in kox-menu kox-confirm kox-learn-keybinds kox-doctor-gui \
                    kox-install-set kox-update-gui kox-view-log \
                    kox-notify-actions kox-run-visible kox-pkg-search \
                    kox-aur-search kox-about kox-scale-picker \
                    kox-caffeine kox-sudo; do
        [[ -x "$REPO_DIR/.local/bin/$kox_tool" ]] ||
            die "Repository is incomplete: missing executable .local/bin/$kox_tool"
    done
    local menu_data
    for menu_data in "$REPO_DIR/.local/share/kox/menu.d/"*.txt; do
        [[ -s "$menu_data" ]] ||
            die "Repository is incomplete: empty menu data file $menu_data"
    done
    [[ -s "$REPO_DIR/.local/share/kox/caffeine/kox-inhibit.c" ]] ||
        die "Repository is incomplete: missing caffeine inhibitor source"
    [[ -d "$REPO_DIR/.local/share/kox/package-sets" ]] ||
        die "Repository is incomplete: missing package-sets"
    # The Pika package map is required only on the Pika path, so Arch/Artix
    # fixture templates (which stage a slim tree) keep validating unchanged.
    if [[ "${DISTRO_FAMILY:-}" == pika ]]; then
        [[ -r "$REPO_DIR/packages/pika.map" ]] ||
            die "Repository is incomplete: missing $REPO_DIR/packages/pika.map (Pika package map)"
    fi
    [[ -r "$REPO_DIR/.config/fuzzel/fuzzel.ini" ]] ||
        die "Repository is incomplete: missing fuzzel.ini"
    [[ -r "$REPO_DIR/.config/fuzzel/powermenu.ini" ]] ||
        die "Repository is incomplete: missing powermenu.ini"

    local bar_style
    for bar_style in minimal dense floating accent-line full; do
        [[ -r "$REPO_DIR/bar-styles/$bar_style/config.template" ]] ||
            die "Repository is incomplete: missing bar-styles/$bar_style/config.template"
        [[ -r "$REPO_DIR/bar-styles/$bar_style/style.template.css" ]] ||
            die "Repository is incomplete: missing bar-styles/$bar_style/style.template.css"
    done

    # Fail before touching the live system if the theme table references an
    # image the repository does not ship. This is the check that would have
    # caught the original fresh-install regression.
    if [[ -r "$REPO_DIR/.local/bin/kox-pickers/kox-theme" ]]; then
        local wall missing_walls=()
        while IFS= read -r wall; do
            [[ -r "$REPO_DIR/wallpapers/$wall" ]] || missing_walls+=("$wall")
        done < <(grep -oE 'Pictures/Wallpapers/[^|"]+' \
            "$REPO_DIR/.local/bin/kox-pickers/kox-theme" 2>/dev/null |
            sed 's|.*/||' | sort -u)
        if ((${#missing_walls[@]} > 0)); then
            die "Repository is incomplete: missing wallpaper(s): ${missing_walls[*]}"
        fi
    fi

    ok "K.OX repository found at $REPO_DIR"
}

refuse_root() {
    [[ "${EUID:-$(id -u)}" -ne 0 ]] || die "Do not run this installer as root. Run it as your normal user; it will ask for sudo when needed."
}

# Phase 9 I1: the installer must run from a KOX repository root. Accepts the
# script's own checkout or any cwd carrying the repo-root markers (the test
# fixtures stage a template tree and invoke it from the parent checkout).
require_repo_cwd() {
    local cwd
    cwd="$(pwd)"
    if [[ -f "$cwd/install.sh" && -d "$cwd/.config" && -d "$cwd/.local/bin" ]]; then
        return 0
    fi
    die "Run the installer from the KOX repository root (cd $REPO_DIR && ./install.sh); refusing to run from $cwd."
}

# Phase 9 I1 (Pika): read-only dpkg-lock probe. KOX_DPKG_LOCK overrides the
# lock path for fixtures. Returns 0 only when a live holder is detected.
pika_dpkg_lock_held() {
    local lock="${KOX_DPKG_LOCK:-/var/lib/dpkg/lock-frontend}"
    [[ -e "$lock" ]] || return 1
    if command -v fuser >/dev/null 2>&1; then
        fuser "$lock" >/dev/null 2>&1
        return $?
    fi
    return 1
}

# Phase 9 I1 (Pika): warn-only free-space gate (2 GiB on the $TARGET_HOME
# filesystem). KOX_DF_AVAIL_KB / KOX_INSTALL_MIN_FREE_KB are fixture seams.
pika_free_space_ok() {
    local avail_kb="${KOX_DF_AVAIL_KB:-}"
    if [[ -z "$avail_kb" ]]; then
        avail_kb="$(df -Pk "${TARGET_HOME:-$HOME}" 2>/dev/null | awk 'NR==2 { print $4 }')"
    fi
    [[ "$avail_kb" =~ ^[0-9]+$ ]] || return 0
    local threshold="${KOX_INSTALL_MIN_FREE_KB:-2097152}"
    [[ "$threshold" =~ ^[0-9]+$ ]] || threshold=2097152
    (( avail_kb >= threshold ))
}

preflight() {
    step "Pre-flight checks"

    # Only the fresh-install path prompts (for the display name). `kox update`
    # sets KOX_ASSUME_DEFAULTS=1 and must work from a non-interactive context.
    if [[ "${KOX_ASSUME_DEFAULTS:-0}" != "1" ]]; then
        [[ -t 0 ]] || die "This installer is interactive. Run it directly from a terminal."
    fi
    refuse_root
    [[ -n "$TARGET_HOME" && -d "$TARGET_HOME" ]] || die "Could not determine the home directory for $TARGET_USER."
    ok "Running as non-root user: $TARGET_USER"
    require_repo_cwd
    info "Distro: ${DISTRO_FAMILY:-unknown} (branch: ${DISTRO_BRANCH:-unknown})"

    command -v sudo >/dev/null 2>&1 || die "sudo is required but was not found."
    # Distro-aware package-manager preflight: Pika installs with apt-get (not
    # pikman, which has no deterministic non-interactive install contract);
    # Artix/Arch require pacman exactly as before.
    if [[ "$DISTRO_FAMILY" == pika ]]; then
        command -v apt-get >/dev/null 2>&1 ||
            die "apt-get is required on PikaOS but was not found."
        command -v apt-cache >/dev/null 2>&1 ||
            warn "apt-cache not found; Pika package availability will be assumed and apt-get errors will surface at install time."
        command -v pikman >/dev/null 2>&1 ||
            info "pikman is not on PATH; apt-get will be used for both updates and installs."
        # Fail early (before any mutation) if apt/dpkg is busy elsewhere.
        if pika_dpkg_lock_held; then
            die "The dpkg lock is held by another process. Wait for apt/pikman/dpkg to finish, then re-run the installer."
        fi
        if ! pika_free_space_ok; then
            warn "Less than 2GB free on the $TARGET_HOME filesystem; the install may run out of space."
        fi
    else
        command -v pacman >/dev/null 2>&1 || die "pacman is required but was not found."
    fi

    [[ -n "$INIT_SYSTEM" ]] || die "Platform detection did not run."
    ok "$PLATFORM_LABEL detected"

    validate_repo_completeness

    info "Requesting sudo privileges ..."
    if ! sudo -v; then
        die "sudo authentication failed."
    fi
    ok "sudo access confirmed"

    if (( OFFLINE )); then
        warn "--offline: skipping the internet check; network extras (font/theme downloads, source clones) will be skipped with warnings."
    elif check_internet; then
        ok "Internet connection is active"
    else
        die "No internet connection detected. Connect to the network and run the installer again."
    fi
}

ask_user_name() {
    step "User configuration"

    # `kox update` re-runs this installer to deploy the pulled dotfiles;
    # there is nothing to ask in that mode, so accept the account default.
    if [[ "${KOX_ASSUME_DEFAULTS:-0}" == "1" ]]; then
        KOX_USER_NAME="$TARGET_USER"
        ok "Welcome, $KOX_USER_NAME."
        return 0
    fi

    local entered=""
    info "Installing for account: $TARGET_USER"
    printf '  %sFull name%s [%s]: ' "$BOLD" "$RESET" "$TARGET_USER"
    if ! read -r entered; then
        entered=""
    fi

    # Trim leading and trailing whitespace.
    entered="${entered#"${entered%%[![:space:]]*}"}"
    entered="${entered%"${entered##*[![:space:]]}"}"
    KOX_USER_NAME="${entered:-$TARGET_USER}"
    [[ -n "${KOX_USER_NAME//[[:space:]]/}" ]] || KOX_USER_NAME="$TARGET_USER"

    ok "Welcome, $KOX_USER_NAME."
}

# -----------------------------------------------------------------------------
# PikaOS (Debian Sid) package installation
#
# Pika installs with apt-get -- not pikman -- because apt-get install -y is
# deterministic and scriptable, while pikman's non-interactive flag support
# is still UNVERIFIED (see `kox update`). Mappings live in packages/pika.map
# (arch|deb|tier|note): core rows fail loudly when apt-cache shows no
# candidate, optional rows warn + are recorded for `kox doctor`, skip rows are
# Arch-only machinery (AUR helpers, OpenRC splits, plymouth) that must never
# run on Pika. Quickshell and the Nerd Font get their own decision functions.
# -----------------------------------------------------------------------------

pika_apt_candidate() { # $1 = package -> candidate version, or empty
    if ! command -v apt-cache >/dev/null 2>&1; then
        printf '\n'
        return 0
    fi
    apt-cache policy "$1" 2>/dev/null | awk '/Candidate:/ { print $2; exit }' || true
}

pika_pkg_available() { # $1 = package -> 0 available (or uncheckable), 1 unavailable
    if ! command -v apt-cache >/dev/null 2>&1; then
        return 0
    fi
    local candidate
    candidate="$(pika_apt_candidate "$1")"
    [[ -n "$candidate" && "$candidate" != "(none)" ]]
}

install_pika_nerd_font() {
    step "Installing JetBrains Mono Nerd Font (Pika fallback)"
    FONT_PATH="skip"

    if pika_pkg_available fonts-jetbrains-mono; then
        info "Ensuring fonts-jetbrains-mono via apt-get ..."
        if ! sudo apt-get install -y fonts-jetbrains-mono; then
            warn "Could not install fonts-jetbrains-mono via apt-get; continuing with the Nerd Font download attempt."
        else
            FONT_PATH="apt"
        fi
    else
        warn "fonts-jetbrains-mono has no apt-cache candidate; skipping the apt font and trying the Nerd Font download only."
    fi

    local font_dir="$TARGET_HOME/.local/share/fonts/JetBrainsMonoNerd"
    if (( ${OFFLINE:-0} )); then
        warn "--offline: skipping the JetBrainsMono Nerd Font download (fonts-jetbrains-mono above is the fallback face)."
        FONT_PATH="apt"
        return 0
    fi
    if [[ -d "$font_dir" ]] && find "$font_dir" -maxdepth 1 -type f -name '*.ttf' -print -quit 2>/dev/null | grep -q .; then
        info "JetBrainsMono Nerd Font already present in $font_dir; skipping download."
        FONT_PATH="present"
    else
        if ! mkdir -p -- "$font_dir"; then
            warn "Could not create $font_dir; the Nerd Font fallback was skipped."
            return 0
        fi
        local url="https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.tar.xz"
        local tmp=""
        if ! tmp="$(mktemp -- "$font_dir/.kox-jbmono.XXXXXX")"; then
            warn "Could not stage the JetBrainsMono download in $font_dir; continuing."
            return 0
        fi
        local downloaded=0 attempted=0
        if command -v curl >/dev/null 2>&1; then
            attempted=1
            if curl -fsSL --retry 3 --connect-timeout 15 -o "$tmp" "$url"; then
                downloaded=1
            fi
        fi
        if (( downloaded == 0 )) && command -v wget >/dev/null 2>&1; then
            attempted=1
            if wget -q -O "$tmp" "$url"; then
                downloaded=1
            fi
        fi
        if (( attempted == 0 )); then
            warn "Neither curl nor wget found; cannot fetch the JetBrainsMono Nerd Font. fonts-jetbrains-mono (if installed) remains the fallback face."
            rm -f -- "$tmp"
            return 0
        fi
        if (( downloaded == 0 )) || [[ ! -s "$tmp" ]]; then
            warn "Could not download JetBrainsMono from $url; continuing with fonts-jetbrains-mono (if installed)."
            rm -f -- "$tmp"
            return 0
        fi
        if ! tar -xJf "$tmp" -C "$font_dir"; then
            warn "Extracting the JetBrainsMono download failed; continuing without the Nerd Font glyphs."
            rm -f -- "$tmp"
            return 0
        fi
        rm -f -- "$tmp"
        FONT_PATH="download"
        ok "JetBrainsMono Nerd Font installed in $font_dir."
    fi

    if command -v fc-cache >/dev/null 2>&1; then
        if ! fc-cache -fv "$font_dir" >/dev/null 2>&1; then
            warn "fc-cache failed for $font_dir; run 'fc-cache -fv' manually so the Nerd Font is picked up."
        fi
    else
        warn "fc-cache not found; run 'fc-cache -fv' manually so the Nerd Font is picked up."
    fi
}

install_quickshell_pika() {
    step "Quickshell on PikaOS"

    if command -v quickshell >/dev/null 2>&1; then
        QUICKSHELL_PATH="present"
        ok "Quickshell already installed ($(command -v quickshell)); skipping."
        return 0
    fi

    # Path 1: a real apt candidate.
    local candidate
    candidate="$(pika_apt_candidate quickshell)"
    if [[ -n "$candidate" && "$candidate" != "(none)" ]]; then
        info "Quickshell path: apt (apt-cache candidate $candidate)."
        if sudo apt-get install -y quickshell; then
            QUICKSHELL_PATH="apt"
            ok "Quickshell installed via apt-get."
        else
            QUICKSHELL_PATH="skip"
            warn "apt-get install of quickshell failed; continuing without Quickshell."
        fi
        return 0
    fi

    # Path 2: build from source, but only when every build dep resolves.
    info "Quickshell path: apt-cache shows no quickshell candidate; checking source-build dependencies."
    local -a build_deps=(
        build-essential cmake ninja-build pkg-config
        qt6-base-dev qt6-declarative-dev qt6-wayland-dev
        libwayland-dev libdrm-dev libglvnd-dev libpam0g-dev
        libpipewire-0.3-dev libwireplumber-0.4-dev
    )
    local unresolvable=()
    local dep
    for dep in "${build_deps[@]}"; do
        if ! pika_pkg_available "$dep"; then
            unresolvable+=("$dep")
        fi
    done
    if (( ${#unresolvable[@]} > 0 )); then
        QUICKSHELL_PATH="skip"
        warn "Quickshell source build skipped: build dependencies not resolvable via apt: ${unresolvable[*]}. Continuing without Quickshell (KOX panels/lock will degrade)."
        return 0
    fi

    if (( ${OFFLINE:-0} )); then
        warn "--offline: skipping the Quickshell source build (clone needs network); continuing without Quickshell."
        QUICKSHELL_PATH="skip"
        return 0
    fi

    # Path 3 (chosen): source build per upstream docs. UNVERIFIED on hardware:
    # upstream build commands and dependency names may have moved.
    info "Quickshell path: source build (all build dependencies resolvable; UNVERIFIED on Pika hardware)."
    if ! sudo apt-get install -y "${build_deps[@]}"; then
        QUICKSHELL_PATH="skip"
        warn "Installing Quickshell build dependencies failed; skipping the source build and continuing without Quickshell."
        return 0
    fi
    local build_root=""
    if ! build_root="$(mktemp -d "${TMPDIR:-/tmp}/kox-quickshell-build.XXXXXX")"; then
        QUICKSHELL_PATH="skip"
        warn "Could not create a Quickshell build directory; skipping the source build."
        return 0
    fi
    local clone_dir="$build_root/quickshell"
    if ! git clone --depth 1 https://github.com/quickshells/quickshell "$clone_dir"; then
        QUICKSHELL_PATH="skip"
        warn "Cloning Quickshell failed (network?); skipping the source build and continuing."
        rm -rf -- "$build_root"
        return 0
    fi
    if ! cmake -S "$clone_dir" -B "$build_root/build" -DCMAKE_BUILD_TYPE=Release ||
        ! cmake --build "$build_root/build" ||
        ! sudo cmake --install "$build_root/build"; then
        QUICKSHELL_PATH="skip"
        warn "Building/installing Quickshell from source failed; continuing without Quickshell."
        rm -rf -- "$build_root"
        return 0
    fi
    rm -rf -- "$build_root"
    QUICKSHELL_PATH="source"
    ok "Quickshell built and installed from source (UNVERIFIED path)."
}

# Rewrite the adw-gtk-theme line of the pika missing-optional record after the
# acquisition outcome is known: success removes the line, failure replaces it
# with a single explicit acquisition-failed entry. Best-effort (never fatal).
pika_record_adw_outcome() { # $1 = success|failed
    local outcome="$1"
    local record_file="$TARGET_HOME/.local/state/kox/pika-missing-optional.txt"
    local record_dir
    record_dir="$(dirname -- "$record_file")"
    mkdir -p -- "$record_dir" 2>/dev/null || return 0
    local tmp=""
    if ! tmp="$(mktemp "$record_dir/.pika-missing.XXXXXX" 2>/dev/null)"; then
        return 0
    fi
    if [[ -r "$record_file" ]]; then
        grep -v '^adw-gtk-theme' "$record_file" > "$tmp" || true
    fi
    if [[ "$outcome" == "failed" ]]; then
        printf '%s\n' 'adw-gtk-theme (apt unavailable; adw acquisition failed)' >> "$tmp" || true
    fi
    if ! mv -f -- "$tmp" "$record_file" 2>/dev/null; then
        rm -f -- "$tmp" 2>/dev/null || true
    fi
}

# Validate + copy upstream theme dirs: every dir containing index.theme must
# also ship gtk-3.0/gtk.css. A source-only checkout (index.theme but no built
# gtk-3.0/gtk.css) is REJECTED -- that is the Phase 10 coupling bug this
# guards against. Stdout: number copied. Returns non-zero on any rejection.
adw_copy_validated_themes() { # $1 = staging root, $2 = themes root
    local staging="$1" dest="$2"
    local -a theme_dirs=()
    local index_file theme_dir
    while IFS= read -r -d '' index_file; do
        theme_dirs+=("$(dirname -- "$index_file")")
    done < <(find "$staging" -maxdepth 4 -type f -name 'index.theme' -print0 2>/dev/null)
    if (( ${#theme_dirs[@]} == 0 )); then
        printf '0\n'
        return 1
    fi
    for theme_dir in "${theme_dirs[@]}"; do
        if [[ ! -f "$theme_dir/gtk-3.0/gtk.css" ]]; then
            warn "Rejected theme dir $theme_dir: missing gtk-3.0/gtk.css (source-only layout does not install)"
            printf '0\n'
            return 1
        fi
    done
    if ! mkdir -p -- "$dest"; then
        printf '0\n'
        return 1
    fi
    local copied=0 name
    for theme_dir in "${theme_dirs[@]}"; do
        name="$(basename -- "$theme_dir")"
        if cp -a -- "$theme_dir" "$dest/$name"; then
            copied=$((copied + 1))
        else
            warn "Could not copy theme dir $name into $dest."
        fi
    done
    printf '%s\n' "$copied"
    (( copied > 0 ))
}

# Download helper: curl preferred, wget fallback. $1 = url, $2 = outfile.
adw_http_get() {
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL --retry 2 --connect-timeout 15 -o "$2" "$1"
    elif command -v wget >/dev/null 2>&1; then
        wget -q -O "$2" "$1"
    else
        return 1
    fi
}

# Path 1 (preferred): latest-release tarball. Resolve the GitHub release API,
# download the adw-gtk3v*.tar.xz asset, verify its sha256 digest when the API
# publishes one, extract, validate, and copy into ~/.local/share/themes.
# Returns non-zero on any failure (caller falls back to the source build).
adw_acquire_tarball_themes() { # $1 = themes root
    local themes_root="$1"
    local work=""
    if ! work="$(mktemp -d "${TMPDIR:-/tmp}/kox-adw-tarball.XXXXXX")"; then
        warn "Could not create ADW tarball staging directory."
        return 1
    fi
    local json="$work/release.json"
    if ! adw_http_get "https://api.github.com/repos/lassekongo83/adw-gtk3/releases/latest" "$json" || [[ ! -s "$json" ]]; then
        warn "Could not fetch the adw-gtk3 latest-release metadata (network?)."
        rm -rf -- "$work"
        return 1
    fi
    local asset_url asset_name digest
    asset_url="$(grep -oE '"browser_download_url": "[^"]*/adw-gtk3v[^"/]*\.tar\.xz"' "$json" 2>/dev/null | head -n 1 | sed 's/.*: "//; s/"$//')"
    if [[ -z "$asset_url" ]]; then
        warn "No adw-gtk3v*.tar.xz asset found in the latest upstream release."
        rm -rf -- "$work"
        return 1
    fi
    asset_name="${asset_url##*/}"
    digest="$(awk '
        /"name": "/ { cur = $0; sub(/.*"name": "/, "", cur); sub(/".*/, "", cur) }
        /"digest": "/ && cur ~ /^adw-gtk3v.*\.tar\.xz$/ {
            d = $0; sub(/.*"digest": "/, "", d); sub(/".*/, "", d); print d; exit
        }' "$json" 2>/dev/null)"
    local tarball="$work/$asset_name"
    if ! adw_http_get "$asset_url" "$tarball" || [[ ! -s "$tarball" ]]; then
        warn "Could not download $asset_name."
        rm -rf -- "$work"
        return 1
    fi
    if [[ "$digest" == sha256:* ]]; then
        local expected="${digest#sha256:}" actual=""
        if command -v sha256sum >/dev/null 2>&1; then
            actual="$(sha256sum -- "$tarball" 2>/dev/null | awk '{ print $1 }')"
        fi
        if [[ -z "$actual" ]]; then
            warn "Release digest is published but sha256sum is unavailable; refusing unverified tarball."
            rm -rf -- "$work"
            return 1
        fi
        if [[ "$actual" != "$expected" ]]; then
            warn "SHA-256 mismatch for $asset_name (got $actual); refusing the tarball."
            rm -rf -- "$work"
            return 1
        fi
        info "Verified $asset_name against the published SHA-256."
    elif [[ -n "$digest" ]]; then
        info "Release digest present but not sha256 ($digest); skipping checksum verification."
    else
        info "No SHA-256 digest published for $asset_name; installing the tarball unverified (HTTPS)."
    fi
    local staging="$work/extract"
    if ! mkdir -p -- "$staging" || ! tar -xJf "$tarball" -C "$staging"; then
        warn "Extracting $asset_name failed."
        rm -rf -- "$work"
        return 1
    fi
    local copied=""
    if ! copied="$(adw_copy_validated_themes "$staging" "$themes_root")"; then
        warn "Release tarball layout failed validation; not installing it."
        rm -rf -- "$work"
        return 1
    fi
    info "ADW GTK3 themes installed from release tarball $asset_name ($copied theme dir(s))."
    rm -rf -- "$work"
    return 0
}

# Path 2 (fallback): shallow-clone upstream, build with meson into a temp
# prefix, copy the BUILT theme dirs (same validation). Only attempted when
# meson + ninja + sassc are all present.
adw_build_themes() { # $1 = themes root
    local themes_root="$1"
    local tool
    for tool in meson ninja sassc; do
        if ! command -v "$tool" >/dev/null 2>&1; then
            info "Source-build fallback unavailable: $tool not found."
            return 1
        fi
    done
    local work=""
    if ! work="$(mktemp -d "${TMPDIR:-/tmp}/kox-adw-build.XXXXXX")"; then
        warn "Could not create ADW build staging directory."
        return 1
    fi
    local src="$work/src" prefix="$work/prefix"
    if ! git clone --depth 1 https://github.com/lassekongo83/adw-gtk3 "$src"; then
        warn "Cloning adw-gtk3 for the source build failed (network?)."
        rm -rf -- "$work"
        return 1
    fi
    if ! meson setup "$src/build" "$src" --prefix="$prefix" ||
        ! meson compile -C "$src/build" ||
        ! meson install -C "$src/build"; then
        warn "Building adw-gtk3 from source failed."
        rm -rf -- "$work"
        return 1
    fi
    local copied=""
    if ! copied="$(adw_copy_validated_themes "$prefix/share/themes" "$themes_root")"; then
        warn "Built adw-gtk3 layout failed validation; not installing it."
        rm -rf -- "$work"
        return 1
    fi
    info "ADW GTK3 themes built from source and installed ($copied theme dir(s))."
    rm -rf -- "$work"
    return 0
}

install_pika_adw_gtk3_fallback() {
    # Phase 9 I10 (replaces the Phase 8 F4 clone-copy): neither adw-gtk3-theme
    # nor adw-gtk-theme exists in Debian Sid, and the upstream git repo is
    # source-only (copying it installs nothing usable). Acquisition order:
    #   1. latest-release tarball (adw-gtk3v*.tar.xz, sha256-verified when
    #      published), extracted + validated;
    #   2. source build (meson/ninja/sassc) into a temp prefix, validated;
    #   3. warn + skip + record.
    # No gsettings changes in any path. A missing GTK theme never fails the
    # whole install. Sets ADW_FALLBACK_PATH=present|apt|tarball|build|skip.
    step "ADW GTK3 theme on PikaOS (acquisition)"
    ADW_FALLBACK_PATH="skip"

    local themes_root="$TARGET_HOME/.local/share/themes"
    if [[ -f "$themes_root/adw-gtk3/gtk-3.0/gtk.css" || -f "$themes_root/adw-gtk3-dark/gtk-3.0/gtk.css" ]]; then
        info "ADW GTK3 theme already installed in $themes_root; skipping acquisition."
        ADW_FALLBACK_PATH="present"
        pika_record_adw_outcome success
        return 0
    fi

    if pika_pkg_available adw-gtk3-theme || pika_pkg_available adw-gtk-theme; then
        info "ADW GTK theme is available via apt; using the apt package (no acquisition)."
        ADW_FALLBACK_PATH="apt"
        pika_record_adw_outcome success
        return 0
    fi

    if (( ${OFFLINE:-0} )); then
        warn "--offline: skipping ADW GTK3 acquisition (no network extras)."
        pika_record_adw_outcome failed
        return 0
    fi

    info "Neither adw-gtk3-theme nor adw-gtk-theme is available via apt; acquiring the upstream release (tarball first)."
    if adw_acquire_tarball_themes "$themes_root"; then
        ADW_FALLBACK_PATH="tarball"
        pika_record_adw_outcome success
        return 0
    fi

    warn "Release tarball acquisition failed; trying the source-build fallback."
    if adw_build_themes "$themes_root"; then
        ADW_FALLBACK_PATH="build"
        pika_record_adw_outcome success
        return 0
    fi

    warn "ADW GTK3 acquisition failed (tarball + build); continuing without it."
    pika_record_adw_outcome failed
    return 0
}

install_packages_pika() {
    step "Installing the K.OX stack (PikaOS/Debian)"

    local map_file="$REPO_DIR/packages/pika.map"
    [[ -r "$map_file" ]] ||
        die "Pika package map is missing or unreadable: $map_file (run the installer from a complete pika-port checkout)."

    info "Compositor: Hyprland, portals and XWayland"
    info "Shell: Waybar, Quickshell, foot, fuzzel and mako"
    info "Services: PipeWire, NetworkManager, BlueZ and power-profiles-daemon"

    info "Refreshing apt indexes ..."
    if ! sudo apt-get update; then
        die "apt-get update failed. Fix the apt error above, then run the installer again."
    fi

    local -a deb_install=() missing_optional=() missing_core=()
    local installed_debs=" "
    local arch deb tier note
    while IFS='|' read -r arch deb tier note || [[ -n "${arch:-}" ]]; do
        case "${arch:-}" in
            ''|'#'*) continue ;;
        esac
        case "$tier" in
            skip)
                INSTALL_SKIPPED+=("$arch")
                info "Skipping $arch on Pika ($note)."
                continue
                ;;
            core|optional) ;;
            *)
                warn "Ignoring malformed pika.map row for $arch (tier='${tier:-}'); expected core|optional|skip."
                missing_optional+=("$arch (malformed pika.map row)")
                INSTALL_SKIPPED+=("$arch (malformed pika.map row)")
                continue
                ;;
        esac

        if [[ -z "$deb" || "$deb" == "-" ]]; then
            if [[ "$tier" == core ]]; then
                missing_core+=("$arch (no Debian mapping in pika.map)")
            else
                warn "No Debian mapping for $arch (unmapped; pika.map note: ${note:-}); skipping."
                missing_optional+=("$arch (unmapped)")
                INSTALL_SKIPPED+=("$arch (unmapped)")
            fi
            continue
        fi

        local -a debs=()
        read -ra debs <<< "$deb"
        local row_missing=()
        local debpkg
        for debpkg in "${debs[@]}"; do
            if ! pika_pkg_available "$debpkg"; then
                row_missing+=("$debpkg")
            fi
        done
        if (( ${#row_missing[@]} > 0 )); then
            if [[ "$tier" == core ]]; then
                missing_core+=("$arch (${row_missing[*]} unavailable via apt-cache policy)")
            else
                warn "Optional package $arch unavailable on Pika (${row_missing[*]}; ${note:-}); skipping and recording for kox doctor."
                missing_optional+=("$arch (${row_missing[*]} unavailable)")
                INSTALL_SKIPPED+=("$arch (${row_missing[*]} unavailable)")
            fi
            continue
        fi
        for debpkg in "${debs[@]}"; do
            case "$installed_debs" in
                *" $debpkg "*) ;;
                *)
                    deb_install+=("$debpkg")
                    installed_debs+="$debpkg "
                    ;;
            esac
        done
    done < "$map_file"

    # Record optional gaps for `kox doctor` (overwritten every run, so a
    # re-run that resolves a gap clears its record; idempotent by design).
    local record_file="$TARGET_HOME/.local/state/kox/pika-missing-optional.txt"
    if mkdir -p -- "$(dirname -- "$record_file")" 2>/dev/null; then
        if (( ${#missing_optional[@]} > 0 )); then
            printf '%s\n' "${missing_optional[@]}" > "$record_file" 2>/dev/null || true
        else
            : > "$record_file" 2>/dev/null || true
        fi
    fi

    if (( ${#missing_core[@]} > 0 )); then
        die "Core Pika package(s) are unavailable via apt and cannot be mapped confidently: ${missing_core[*]}. Enable the Pika/Debian repositories that provide them (or fix packages/pika.map), then re-run install.sh. Nothing was deployed yet."
    fi

    if (( ${#deb_install[@]} == 0 )); then
        die "No packages were selected from pika.map; K.OX cannot function without the core stack."
    fi
    info "Installing ${#deb_install[@]} Debian packages with apt-get -y. This can take a while ..."
    if sudo apt-get install -y "${deb_install[@]}"; then
        INSTALL_INSTALLED+=("${deb_install[@]}")
        ok "All mapped Pika packages are installed."
    else
        die "Package installation failed. Fix the apt error above, then run the installer again."
    fi

    # Phase 9 I3: optional Pika extras (Quickshell decision tree, ADW
    # acquisition, Nerd Font download) run in main's extras stage AFTER
    # services, not here in the packages stage.

    # Same verification spirit as the Arch path, with apt advice. Quickshell
    # is reported by its decision tree in the extras stage, not re-warned here.
    local required
    local missing=()
    for required in foot nautilus firefox fuzzel waybar hyprland; do
        if ! command -v "$required" >/dev/null 2>&1; then
            missing+=("$required")
        fi
    done
    if (( ${#missing[@]} > 0 )); then
        warn "The following apps are missing after installation: ${missing[*]}. Install them with 'sudo apt-get install -y ${missing[*]}' or pick a different repo, then re-run install.sh."
    else
        ok "Core applications verified: foot nautilus firefox fuzzel waybar hyprland"
    fi

    local pkgs_missing=()
    for required in dbus xdg-desktop-portal xdg-desktop-portal-gtk; do
        if command -v dpkg-query >/dev/null 2>&1; then
            if [[ "$(dpkg-query -W -f='${db:Status-Status}\n' "$required" 2>/dev/null || true)" != "installed" ]]; then
                pkgs_missing+=("$required")
            fi
        elif ! command -v "$required" >/dev/null 2>&1; then
            pkgs_missing+=("$required")
        fi
    done
    if (( ${#pkgs_missing[@]} > 0 )); then
        warn "Critical session package(s) missing: ${pkgs_missing[*]}. Hyprland portals or app launch may fail."
    else
        ok "Critical session packages verified: dbus xdg-desktop-portal xdg-desktop-portal-gtk"
    fi

    info "Skipping Arch-only AUR GTK themes on Pika (no AUR helper). See the tier=skip rows in packages/pika.map."
}

install_packages() {
    # PikaOS/Debian: apt-get + pika.map (never pacman, never an AUR helper).
    if [[ "$DISTRO_FAMILY" == pika ]]; then
        install_packages_pika
        return 0
    fi

    step "Installing the K.OX stack"

    info "Compositor: Hyprland, portals and XWayland"
    info "Shell: Waybar, Quickshell, foot, fuzzel and mako"
    info "Services: PipeWire, NetworkManager, BlueZ and power-profiles-daemon"
    info "Installing ${#PACKAGES[@]} packages. This can take a while ..."

    if sudo pacman -S --needed --noconfirm "${PACKAGES[@]}"; then
        INSTALL_INSTALLED+=("${PACKAGES[@]}")
        ok "All packages are installed."
    else
        die "Package installation failed. Fix the pacman error above (a full 'sudo pacman -Syu' may be needed), then run the installer again."
    fi

    # The compositor, terminal and pickers are the tools the K.OX session
    # starts on boot. Some distros (and split repos) can leave a package out;
    # warn loudly instead of failing the whole install for one app.
    local required
    local missing=()
    for required in foot nautilus firefox fuzzel waybar hyprland quickshell; do
        if ! command -v "$required" >/dev/null 2>&1; then
            missing+=("$required")
        fi
    done
    if (( ${#missing[@]} > 0 )); then
        warn "The following apps are missing after installation: ${missing[*]}. Install them with 'sudo pacman -S ${missing[*]}' or pick a different repo, then re-run install.sh."
    else
        ok "Core applications verified: foot nautilus firefox fuzzel waybar hyprland quickshell"
    fi

    # These three are session-critical: dbus owns the bus, and the portals are
    # how Hyprland hands apps their Wayland/GTK environment. Without them a
    # fresh install boots to a black screen or apps launch without a display.
    # They are in PACKAGES_COMMON; verify them explicitly so a split repository
    # or a renamed package cannot leave a silently broken session.
    local pkgs_missing=()
    for required in dbus xdg-desktop-portal xdg-desktop-portal-gtk; do
        if ! pacman -Q "$required" >/dev/null 2>&1; then
            pkgs_missing+=("$required")
        fi
    done
    if (( ${#pkgs_missing[@]} > 0 )); then
        warn "Critical session package(s) missing: ${pkgs_missing[*]}. Hyprland portals or app launch may fail."
    else
        ok "Critical session packages verified: dbus xdg-desktop-portal xdg-desktop-portal-gtk"
    fi

    # AUR-only GTK themes are optional. kox-theme already reports a missing
    # theme honestly, so a failed helper must never abort a fresh install.
    install_optional_gtk_themes
}

install_optional_gtk_themes() {
    # pacman -Q is the source of truth: skip installed themes. An AUR helper
    # still resolves metadata even with --needed, which made `kox update`
    # slow. Only missing themes go to the helper, in one batched call.
    local pkg
    local missing=()
    for pkg in "${PACKAGES_AUR_GTK[@]}"; do
        if ! pacman -Q "$pkg" >/dev/null 2>&1; then
            missing+=("$pkg")
        fi
    done

    if (( ${#missing[@]} == 0 )); then
        ok "Optional GTK themes already installed; skipping."
        return 0
    fi

    local helper="" candidate
    for candidate in yay paru; do
        if command -v "$candidate" >/dev/null 2>&1; then
            helper="$candidate"
            break
        fi
    done

    if [[ -z "$helper" ]]; then
        warn "No AUR helper (yay/paru) found; optional GTK themes were skipped: ${missing[*]}."
        warn "Install them manually with: yay -S --needed --noconfirm ${missing[*]}"
        warn "kox-theme will report those themes as not installed until you install them."
        return 0
    fi

    info "Installing optional GTK themes via $helper: ${missing[*]}"
    # </dev/null keeps a helper that wants to prompt from hanging a
    # non-interactive kox update. A failure is not fatal: this is one
    # batched best-effort call, so a failure warns about all missing themes.
    if ! "$helper" -S --needed --noconfirm "${missing[@]}" </dev/null; then
        warn "Optional GTK theme(s) were not installed: ${missing[*]}. kox-theme will report them as not installed."
    else
        ok "Optional GTK themes installed via $helper."
    fi
}

backup_pika_existing_configs() {
    # Pika ships a preconfigured Hyprland, so snapshot exactly the paths the
    # deploy is about to overwrite -- preserving their relative layout -- under
    # ~/.config/kox-backups/<timestamp>/ BEFORE anything is replaced. This is
    # in addition to (never instead of) the whole-tree backup below it.
    local base="$TARGET_HOME/.config/kox-backups/$(date +%Y%m%d%H%M%S)"
    local candidate="$base"
    local n=1
    while [[ -e "$candidate" ]]; do
        candidate="${base}-${n}"
        n=$((n + 1))
    done
    if ! mkdir -p -- "$candidate"; then
        warn "Could not create $candidate; continuing with the whole-config backup only."
        return 0
    fi
    chmod 700 "$candidate" 2>/dev/null || true
    PIKA_BACKUP_DIR="$candidate"

    local backed_up=0
    local -a recorded=()
    local entry name
    if [[ -d "$REPO_DIR/.config" ]]; then
        while IFS= read -r -d '' entry; do
            name="$(basename -- "$entry")"
            if [[ -e "$TARGET_HOME/.config/$name" || -L "$TARGET_HOME/.config/$name" ]]; then
                mkdir -p -- "$candidate/.config"
                if cp -a -- "$TARGET_HOME/.config/$name" "$candidate/.config/$name"; then
                    backed_up=1
                    recorded+=(".config/$name")
                else
                    warn "Could not snapshot ~/.config/$name into $candidate (continuing; whole-config backup still runs)."
                fi
            fi
        done < <(find "$REPO_DIR/.config" -mindepth 1 -maxdepth 1 -print0)
    fi

    if [[ -d "$REPO_DIR/.local/bin" ]]; then
        while IFS= read -r -d '' entry; do
            name="$(basename -- "$entry")"
            if [[ -e "$TARGET_HOME/.local/bin/$name" || -L "$TARGET_HOME/.local/bin/$name" ]]; then
                mkdir -p -- "$candidate/.local/bin"
                if cp -a -- "$TARGET_HOME/.local/bin/$name" "$candidate/.local/bin/$name"; then
                    backed_up=1
                    recorded+=(".local/bin/$name")
                else
                    warn "Could not snapshot ~/.local/bin/$name into $candidate (continuing)."
                fi
            fi
        done < <(find "$REPO_DIR/.local/bin" -mindepth 1 -maxdepth 1 -print0)
    fi

    if [[ -e "$PROFILE_FILE" || -L "$PROFILE_FILE" ]]; then
        if cp -a -- "$PROFILE_FILE" "$candidate/.bash_profile"; then
            backed_up=1
            recorded+=(".bash_profile")
        else
            warn "Could not snapshot ~/.bash_profile into $candidate (continuing)."
        fi
    fi

    if (( backed_up )); then
        # Recorded targets for --restore (I5): one $TARGET_HOME-relative path
        # per line. Restore refuses anything not listed here or not under the
        # allowlisted roots below.
        if ! printf '%s\n' "${recorded[@]}" > "$candidate/RESTORE-MANIFEST.txt"; then
            warn "Could not write $candidate/RESTORE-MANIFEST.txt; this snapshot will not be restorable via --restore."
        fi
        ok "Pika configuration snapshot saved to $candidate (relative paths preserved)."
    else
        rmdir "$candidate" 2>/dev/null || true
        PIKA_BACKUP_DIR=""
        info "No existing Pika configuration matched the deploy set; nothing to snapshot."
    fi
}

backup_existing_configs() {
    step "Backing up existing configuration"

    # On Pika the relative-path snapshot runs first; the whole-tree backup
    # below remains the safety net on every distro.
    if [[ "$DISTRO_FAMILY" == pika ]]; then
        backup_pika_existing_configs
    fi

    local base="$TARGET_HOME/.config-backup-$(date +%s)"
    local candidate="$base"
    local n=1
    while [[ -e "$candidate" ]]; do
        candidate="${base}-${n}"
        n=$((n + 1))
    done
    BACKUP_DIR="$candidate"
    mkdir -p "$BACKUP_DIR"
    chmod 700 "$BACKUP_DIR"

    local backed_up=0

    if [[ -e "$TARGET_HOME/.config" || -L "$TARGET_HOME/.config" ]]; then
        info "Saving ~/.config ..."
        cp -a "$TARGET_HOME/.config" "$BACKUP_DIR/config"
        backed_up=1
    fi

    if [[ -e "$PROFILE_FILE" || -L "$PROFILE_FILE" ]]; then
        cp -a "$PROFILE_FILE" "$BACKUP_DIR/bash_profile"
        backed_up=1
    fi

    if [[ -d "$TARGET_HOME/.local/bin" ]]; then
        local entry name
        while IFS= read -r -d '' entry; do
            name="$(basename "$entry")"
            if [[ -e "$TARGET_HOME/.local/bin/$name" || -L "$TARGET_HOME/.local/bin/$name" ]]; then
                mkdir -p "$BACKUP_DIR/local-bin"
                cp -a "$TARGET_HOME/.local/bin/$name" "$BACKUP_DIR/local-bin/$name"
                backed_up=1
            fi
        done < <(find "$REPO_DIR/.local/bin" -mindepth 1 -maxdepth 1 -print0)
    fi

    if ((backed_up)); then
        ok "Existing configuration backed up to $BACKUP_DIR"
    else
        rmdir "$BACKUP_DIR" 2>/dev/null || true
        BACKUP_DIR=""
        info "No existing configuration needed backing up."
    fi
}

# -----------------------------------------------------------------------------
# Restore mode (Phase 9 I5): copy a pika snapshot back over $TARGET_HOME.
# Only paths recorded in the snapshot's RESTORE-MANIFEST.txt AND under the
# allowlisted roots (.config/, .local/bin/, .bash_profile) are touched;
# absolute/traversal/foreign entries are refused. Documented limitation:
# files newly introduced by KOX that are absent from the snapshot remain in
# place but inert; restore removes no packages and disables no services.
# -----------------------------------------------------------------------------
restore_snapshot_dir() { # $1 = snapshot dir (with RESTORE-MANIFEST.txt)
    local snap="${1:-}"
    [[ -n "$snap" && -d "$snap" ]] || die "Restore snapshot not found: ${snap:-<empty>}"
    local manifest="$snap/RESTORE-MANIFEST.txt"
    [[ -r "$manifest" ]] ||
        die "Not a KOX pika snapshot (missing RESTORE-MANIFEST.txt): $snap"

    step "Restoring snapshot $snap"
    local -a restored=() refused=() failed=()
    local rel src dst
    while IFS= read -r rel || [[ -n "${rel:-}" ]]; do
        [[ -n "${rel:-}" ]] || continue
        case "$rel" in
            \#*) continue ;;
        esac
        case "$rel" in
            /*|../*|*/../*|*/..|..|./*)
                refused+=("$rel (unsafe path)")
                continue
                ;;
        esac
        case "$rel" in
            .config/*|.local/bin/*|.bash_profile) ;;
            *)
                refused+=("$rel (outside recorded target roots)")
                continue
                ;;
        esac
        src="$snap/$rel"
        dst="$TARGET_HOME/$rel"
        if [[ ! -e "$src" && ! -L "$src" ]]; then
            warn "Snapshot entry missing, skipping: $rel"
            failed+=("$rel (missing in snapshot)")
            continue
        fi
        local copy_ok=0
        if [[ -d "$src" && ! -L "$src" ]]; then
            if mkdir -p -- "$dst" && cp -a -- "$src/." "$dst/"; then
                copy_ok=1
            fi
        else
            if mkdir -p -- "$(dirname -- "$dst")" && cp -a -- "$src" "$dst"; then
                copy_ok=1
            fi
        fi
        if (( copy_ok )); then
            restored+=("$rel")
        else
            warn "Could not restore: $rel"
            failed+=("$rel (copy failed)")
        fi
    done < "$manifest"

    printf '\nRestored %d entr(ies) from %s:\n' "${#restored[@]}" "$snap"
    local item
    for item in "${restored[@]}"; do
        printf '  restored: %s\n' "$item"
    done
    if (( ${#refused[@]} > 0 )); then
        printf 'Refused %d unsafe/out-of-scope entr(ies):\n' "${#refused[@]}" >&2
        for item in "${refused[@]}"; do
            printf '  refused: %s\n' "$item" >&2
        done
    fi
    if (( ${#failed[@]} > 0 )); then
        printf 'Failed to restore %d entr(ies):\n' "${#failed[@]}" >&2
        for item in "${failed[@]}"; do
            printf '  failed: %s\n' "$item" >&2
        done
    fi
    printf '\nLimitation: files newly introduced by KOX that were not in this snapshot remain in place but inert (unreferenced after restore).\n'
    printf 'Restore removes no packages and disables no services.\n'
    if (( ${#refused[@]} > 0 || ${#failed[@]} > 0 )); then
        return 1
    fi
    ok "Restore complete."
    return 0
}

restore_latest_snapshot() {
    local base="$TARGET_HOME/.config/kox-backups"
    [[ -d "$base" ]] || die "No pika config snapshots found under $base"
    local latest="" d
    for d in "$base"/*/; do
        [[ -d "$d" && -r "${d}RESTORE-MANIFEST.txt" ]] || continue
        if [[ "$d" > "$latest" ]]; then
            latest="$d"
        fi
    done
    [[ -n "$latest" ]] || die "No restorable snapshot (with RESTORE-MANIFEST.txt) under $base"
    info "Latest snapshot: $latest"
    restore_snapshot_dir "${latest%/}"
}

# Deploy a directory tree atomically: stage a copy inside the destination
# (same filesystem, even when ~/.config is a symlink), then rename each entry
# over its target. rename(2) is atomic, so a watcher never sees a missing path.
# cp -aT --remove-destination unlinks first and tripped Emergency Mode during
# a Hyprland reload.
deploy_tree() {
    local src="$1" dst="$2" label="$3"
    local stage="" rel entry

    _deploy_tree_fail() {
        [[ -n "$stage" ]] && rm -rf -- "$stage"
        die "$*"
    }

    [[ -d "$src" ]] || _deploy_tree_fail "Cannot deploy $label: $src is not a directory."
    mkdir -p -- "$dst" || _deploy_tree_fail "Cannot create $dst."

    stage="$(mktemp -d -- "$dst/.kox-deploy.XXXXXX")" ||
        _deploy_tree_fail "Could not create a staging directory under $dst."
    # Also covers an unexpected `set -e` exit. The explicit cleanup in
    # _deploy_tree_fail avoids a second removal on the normal die path.
    trap 'rm -rf -- "$stage"; trap - RETURN' RETURN

    if ! cp -a -- "$src/." "$stage/"; then
        _deploy_tree_fail "Could not stage $label in $stage."
    fi

    # sort -z visits parents before children, so destination directories
    # exist before their contents are renamed into place.
    while IFS= read -r -d '' entry; do
        rel="${entry#"$stage"/}"

        if [[ -d "$entry" && ! -L "$entry" ]]; then
            if [[ -e "$dst/$rel" && ! -d "$dst/$rel" ]]; then
                rm -f -- "$dst/$rel"
            fi
            mkdir -p -- "$dst/$rel" ||
                _deploy_tree_fail "Could not create directory: $dst/$rel"
            continue
        fi

        mkdir -p -- "$(dirname -- "$dst/$rel")" ||
            _deploy_tree_fail "Could not create parent directory for: $dst/$rel"

        # A file replacing a directory is rare, but make it deterministic
        # instead of letting mv fail halfway through the deployment.
        if [[ -d "$dst/$rel" && ! -L "$dst/$rel" ]]; then
            rm -rf -- "$dst/$rel"
        fi

        if ! mv -fT -- "$entry" "$dst/$rel"; then
            _deploy_tree_fail "Could not deploy $label entry: $rel"
        fi
    done < <(find "$stage" -mindepth 1 -print0 | sort -z)

    # Apply directory modes last: a read-only source directory must not
    # block the file renames above.
    while IFS= read -r -d '' entry; do
        rel="${entry#"$stage"/}"
        chmod --reference="$entry" -- "$dst/$rel" 2>/dev/null || true
        touch -r "$entry" -- "$dst/$rel" 2>/dev/null || true
    done < <(find "$stage" -mindepth 1 -type d -print0 | sort -zr)

    rm -rf -- "$stage"
    trap - RETURN
}

reload_hyprland_if_running() {
    step "Reloading Hyprland"

    if [[ -z "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]] || ! command -v hyprctl >/dev/null 2>&1; then
        info "No running Hyprland session detected; the new config applies at next login."
        return 0
    fi

    if ! hyprctl reload >/dev/null 2>&1; then
        warn "Hyprland is running but could not be reloaded; log out and back in to apply the new configuration."
        return 0
    fi

    local errors
    errors="$(hyprctl configerrors 2>&1 || true)"
    # hyprctl prints an empty string when the config is clean.
    if [[ -n "${errors//[[:space:]]/}" ]]; then
        warn "Hyprland reported configuration errors after deployment:"
        printf '%s\n' "$errors" | sed 's/^/         /' >&2
        warn "If the session is unusable, SUPER + SHIFT + ESCAPE opens a rescue foot terminal."
    else
        ok "Hyprland reloaded with a clean configuration."
    fi
}

deploy_dotfiles() {
    local defaults_state="" hypridle_state=""
    step "Deploying K.OX dotfiles"

    mkdir -p "$TARGET_HOME/.config" "$TARGET_HOME/.local/bin"

    # Stop any running panel before replacing configs/scripts it reads, so
    # there is never a reader racing a half-updated file ("widget jitter").
    pkill -f kox-panel 2>/dev/null || true

    info "Installing ~/.config ..."
    # defaults.lua is user-selected state, so keep an existing choice when
    # deploying the repository's first-run defaults.
    if [[ -f "$TARGET_HOME/.config/hypr/defaults.lua" ]]; then
        defaults_state="$TARGET_HOME/.config/hypr/.defaults.lua.kox-preserve.$$"
        cp -p -- "$TARGET_HOME/.config/hypr/defaults.lua" "$defaults_state" ||
            die "Could not preserve the selected application defaults."
    fi
    # hypridle.conf is user-customized state (kox idle edits it in place),
    # so keep existing timeouts when deploying the shipped defaults.
    if [[ -f "$TARGET_HOME/.config/hypr/hypridle.conf" ]]; then
        hypridle_state="$TARGET_HOME/.config/hypr/.hypridle.conf.kox-preserve.$$"
        cp -p -- "$TARGET_HOME/.config/hypr/hypridle.conf" "$hypridle_state" ||
            die "Could not preserve user-customized idle timeouts."
    fi
    deploy_tree "$REPO_DIR/.config" "$TARGET_HOME/.config" "~/.config"
    if [[ -n $defaults_state ]]; then
        mv -f -- "$defaults_state" "$TARGET_HOME/.config/hypr/defaults.lua" ||
            die "Could not restore the selected application defaults."
    fi
    if [[ -n $hypridle_state ]]; then
        mv -f -- "$hypridle_state" "$TARGET_HOME/.config/hypr/hypridle.conf" ||
            die "Could not restore user-customized idle timeouts."
    fi

    # The shipped dotfiles are authored at UI scale 10 (Waybar height 24,
    # theme-scale.css 10px, foot 9pt, fuzzel 10, mako 10). Seed the scale
    # state on first install so the first boot's `kox-scale apply` is a
    # byte-level no-op; on updates this file is live-only, so a user's
    # chosen scale is preserved.
    if [[ ! -e "$TARGET_HOME/.config/kox/ui-scale" ]]; then
        mkdir -p "$TARGET_HOME/.config/kox"
        printf '10\n' > "$TARGET_HOME/.config/kox/ui-scale"
        chmod 644 "$TARGET_HOME/.config/kox/ui-scale"
    fi

    # Bar style picker state: seed `minimal` (shipped baseline + restrained
    # refinements) on fresh installs only; `kox update` preserves the user's
    # choice (kox-bar restores it against the re-rendered templates).
    if [[ ! -e "$TARGET_HOME/.config/kox/pickers/bar" ]]; then
        mkdir -p "$TARGET_HOME/.config/kox/pickers"
        printf 'minimal\n' > "$TARGET_HOME/.config/kox/pickers/bar"
        chmod 644 "$TARGET_HOME/.config/kox/pickers/bar"
    fi

    info "Installing ~/.local ..."
    deploy_tree "$REPO_DIR/.local" "$TARGET_HOME/.local" "~/.local"

    # User-facing alias: `k-ox` runs the same CLI as `kox`. The command
    # remains `kox` internally; recreate the symlink on every deploy so
    # it always points at the deployed script.
    if [[ -e "$TARGET_HOME/.local/bin/kox" ]]; then
        ln -sfn -- "$TARGET_HOME/.local/bin/kox" "$TARGET_HOME/.local/bin/k-ox"
    fi

    # Bring the panel back up once the new files are in place; the pkill
    # above guarantees exactly one daemon instance (no duplicates/second bar).
    # Backgrounded and output-silenced; never fails the install.
    "$TARGET_HOME/.local/bin/kox-panel" --daemon >/dev/null 2>&1 &

    ok "Dotfiles deployed to $TARGET_HOME"

    # Catch a broken config now, while the installer is still running and
    # the rescue bind from hyprland.lua is available, rather than on the
    # next reload or boot.
    reload_hyprland_if_running
}

# Content-aware deploy for small static trees (post-v2 theme fix):
# files whose destination content already matches the source are
# SKIPPED (inode/mtime untouched); differing/missing files deploy via
# temp-in-destination + rename(2), the same atomicity deploy_tree
# guarantees. Directory modes/timestamps are applied last, exactly
# as in deploy_tree. Used only for the accent-palette tree.
theme_entry_identical() { # $1=src-entry $2=dest-path
    local src="$1" dest="$2"
    if [[ -L "$src" ]]; then
        [[ -L "$dest" && "$(readlink -- "$dest")" == "$(readlink -- "$src")" ]]
        return $?
    fi
    [[ -f "$src" && -f "$dest" && ! -L "$dest" ]] || return 1
    local sh dh
    sh="$(sha256sum -- "$src" 2>/dev/null | awk '{print $1}')"
    dh="$(sha256sum -- "$dest" 2>/dev/null | awk '{print $1}')"
    [[ -n "$sh" && "$sh" == "$dh" ]]
}

deploy_tree_skip_identical() { # $1=src $2=dst $3=label
    local src="$1" dst="$2" label="$3"
    [[ -d "$src" ]] || die "Cannot deploy $label: $src is not a directory."
    mkdir -p -- "$dst" || die "Cannot create $dst."
    local stage entry rel dest tmp
    stage="$(mktemp -d -- "$dst/.kox-deploy-skip.XXXXXX")" || die "Could not stage $label."
    trap 'rm -rf -- "$stage"; trap - RETURN' RETURN
    cp -a -- "$src/." "$stage/" || { rm -rf -- "$stage"; trap - RETURN; die "Could not stage $label in $stage."; }
    while IFS= read -r -d '' entry; do
        rel="${entry#"$stage"/}"
        dest="$dst/$rel"
        if [[ -d "$entry" && ! -L "$entry" ]]; then
            if [[ -e "$dest" && ! -d "$dest" ]]; then rm -f -- "$dest"; fi
            mkdir -p -- "$dest" || { rm -rf -- "$stage"; trap - RETURN; die "Could not create directory: $dest"; }
            continue
        fi
        mkdir -p -- "$(dirname -- "$dest")" || { rm -rf -- "$stage"; trap - RETURN; die "Could not create parent directory for: $dest"; }
        if theme_entry_identical "$entry" "$dest"; then
            info "Skipping unchanged $label entry: $rel"
            continue
        fi
        if [[ -d "$dest" && ! -L "$dest" ]]; then rm -rf -- "$dest"; fi
        tmp="$(mktemp -- "$(dirname -- "$dest")/.kox-theme-file.XXXXXX")" || { rm -rf -- "$stage"; trap - RETURN; die "Could not stage $label entry: $rel"; }
        if [[ -L "$entry" ]]; then
            ln -s -- "$(readlink -- "$entry")" "$tmp" || { rm -f -- "$tmp"; rm -rf -- "$stage"; trap - RETURN; die "Could not deploy $label entry: $rel"; }
            rm -f -- "$tmp.link" 2>/dev/null || true
            mv -fT -- "$tmp" "$dest" || { rm -rf -- "$stage"; trap - RETURN; die "Could not deploy $label entry: $rel"; }
        else
            cp -a -- "$entry" "$tmp" || { rm -f -- "$tmp"; rm -rf -- "$stage"; trap - RETURN; die "Could not deploy $label entry: $rel"; }
            mv -fT -- "$tmp" "$dest" || { rm -rf -- "$stage"; trap - RETURN; die "Could not deploy $label entry: $rel"; }
        fi
    done < <(find "$stage" -mindepth 1 -print0 | LC_ALL=C sort -z)
    while IFS= read -r -d '' entry; do
        rel="${entry#"$stage"/}"
        chmod --reference="$entry" -- "$dst/$rel" 2>/dev/null || true
        touch -r "$entry" -- "$dst/$rel" 2>/dev/null || true
    done < <(find "$stage" -mindepth 1 -type d -print0 | LC_ALL=C sort -zr)
    rm -rf -- "$stage"
    trap - RETURN
}

deploy_wallpapers() {
    step "Installing wallpapers"

    if [[ ! -d "$REPO_DIR/wallpapers" ]]; then
        warn "Repository has no wallpapers/ directory; the theme previews and default wallpaper will be missing."
        return 0
    fi

    mkdir -p "$WALLPAPER_DIR"

    local src name dst count=0 skipped=0
    for src in "$REPO_DIR"/wallpapers/*; do
        [[ -f "$src" ]] || continue
        name="$(basename -- "$src")"
        dst="$WALLPAPER_DIR/$name"

        # The collection is user-visible; never clobber a file the user has
        # put there. A zero-byte leftover is treated as missing so a failed
        # earlier copy can heal.
        if [[ -s "$dst" ]]; then
            skipped=$((skipped + 1))
            continue
        fi

        if cp --preserve=mode,timestamps -- "$src" "$dst"; then
            chmod 644 -- "$dst" 2>/dev/null || true
            count=$((count + 1))
        else
            warn "Could not install wallpaper: $name"
        fi
    done

    if ((count > 0)); then
        ok "$count wallpaper(s) installed in $WALLPAPER_DIR."
    fi
    if ((skipped > 0)); then
        info "$skipped wallpaper(s) already present; left untouched."
    fi
    if ((count == 0 && skipped == 0)); then
        warn "No wallpaper files found in $REPO_DIR/wallpapers."
    fi
}

deploy_themes() {
    step "Installing accent palettes"

    if [[ ! -d "$REPO_DIR/themes" ]]; then
        warn "Repository has no themes/ directory; accent-only palettes (blue, pink) will be unavailable."
        return 0
    fi

    # Stage the palettes outside the repository so `kox theme blue|pink`
    # survives moving or deleting ~/KOX-OS. Content-aware skip (post-v2):
    # unchanged palettes keep their inode instead of being re-renamed on
    # every update; changed ones deploy atomically as in deploy_tree.
    local dst="$TARGET_HOME/.local/share/kox/themes"
    info "Staging accent palettes in $dst ..."
    deploy_tree_skip_identical "$REPO_DIR/themes" "$dst" "accent palettes"
    ok "Accent palettes staged in $dst."
}

deploy_bar_styles() {
    step "Installing bar styles"

    if [[ ! -d "$REPO_DIR/bar-styles" ]]; then
        warn "Repository has no bar-styles/ directory; kox bar would have no styles."
        return 0
    fi

    # Stage curated bar styles outside the repository (mirrors
    # deploy_themes): `kox bar` renders each
    # style's templates over ~/.config/waybar; deploy_tree keeps the
    # update atomic and preserves any live-only files.
    local dst="$TARGET_HOME/.local/share/kox/bar-styles"
    info "Staging bar styles in $dst ..."
    deploy_tree "$REPO_DIR/bar-styles" "$dst" "bar styles"
    ok "Bar styles staged in $dst."
}

install_ndot_font() {
    step "Installing the Ndot 57 lockscreen font"

    # The Quickshell lockscreen clock uses Nothing's "Ndot 57" dot-matrix
    # face (font.family in lock.qml). It is a proprietary community rip, so
    # it is installed user-level and never committed to the repository
    # (ARCHITECTURE.md). Upstream xeji01/nothingfont ships it as
    # fonts/Ndot57-Regular.otf; the URL is pinned to an immutable commit
    # and the SHA-256 verified, so a changed upstream file fails soft
    # instead of silently installing different bytes. Installed as
    # Ndot-57.ttf: fontconfig indexes sfnt content, not the extension.
    # Best-effort like the optional GTK themes: any failure warns (the
    # lockscreen falls back to a default font) and never aborts the install.
    local font_dir="$TARGET_HOME/.local/share/fonts/ndot"
    local font_file="$font_dir/Ndot-57.ttf"
    local url="https://raw.githubusercontent.com/xeji01/nothingfont/9d8b51d2e89fcf4d71f4d31e346a2b0ee4350716/fonts/Ndot57-Regular.otf"
    local sha256="8f99a991d2cab1010eaf79520a7ba9bb17d287b4757ba99ae9ff99c4db44367c"

    # Existing file must VERIFY (checksum, or family via fc-query when
    # sha256sum is absent), not merely exist: a corrupt-but-nonempty
    # leftover previously counted as "installed" forever.
    if [[ -s "$font_file" ]]; then
        local ok_existing=0
        if command -v sha256sum >/dev/null 2>&1; then
            [[ "$(sha256sum -- "$font_file" 2>/dev/null | awk '{ print $1 }')" == "$sha256" ]] && ok_existing=1
        elif command -v fc-query >/dev/null 2>&1; then
            fc-query -f '%{family}\n' "$font_file" 2>/dev/null | grep -qi 'Ndot 57' && ok_existing=1
        else
            ok_existing=1  # cannot verify; treat presence as installed
        fi
        if (( ok_existing )); then
            info "Ndot 57 font already installed: $font_file"
            return 0
        fi
        warn "Existing Ndot 57 file failed verification; reinstalling."
    fi

    if ! mkdir -p -- "$font_dir"; then
        warn "Could not create $font_dir; the lockscreen will fall back to a default font."
        return 0
    fi

    # Download beside the target, then rename: a partial download or a
    # failed checksum can never leave a corrupt font in place.
    local tmp=""
    if ! tmp="$(mktemp -- "$font_dir/.Ndot-57.XXXXXX")"; then
        warn "Could not stage the Ndot 57 download in $font_dir; the lockscreen will fall back to a default font."
        return 0
    fi

    # Pinned-commit URL first, then the same path on main: a transient
    # raw-CDN 404 at the pinned URL previously failed the install soft
    # forever. Integrity is unchanged either way — the SHA-256 check
    # below gates both URLs.
    local downloaded=0 url_try
    for url_try in "$url" "https://raw.githubusercontent.com/xeji01/nothingfont/main/fonts/Ndot57-Regular.otf"; do
        if command -v curl >/dev/null 2>&1; then
            if curl -fsSL --retry 3 --connect-timeout 15 -o "$tmp" "$url_try"; then
                downloaded=1; break
            fi
        elif command -v wget >/dev/null 2>&1; then
            if wget -q -O "$tmp" "$url_try"; then
                downloaded=1; break
            fi
        else
            warn "Neither curl nor wget found; cannot download the Ndot 57 font."
            break
        fi
    done

    if ((downloaded == 0)) || [[ ! -s "$tmp" ]]; then
        warn "Could not download the Ndot 57 font from $url; the lockscreen will fall back to a default font."
        warn "Install it manually: curl -fsSL -o $font_file $url && fc-cache -fv"
        rm -f -- "$tmp"
        return 0
    fi

    if command -v sha256sum >/dev/null 2>&1; then
        local actual=""
        actual="$(sha256sum -- "$tmp" 2>/dev/null | awk '{ print $1 }')"
        if [[ "$actual" != "$sha256" ]]; then
            warn "Downloaded Ndot 57 font failed its SHA-256 check (got ${actual:-empty}); refusing to install it."
            rm -f -- "$tmp"
            return 0
        fi
    fi

    if command -v fc-query >/dev/null 2>&1; then
        if ! fc-query -f '%{family}\n' "$tmp" 2>/dev/null | grep -qi 'Ndot 57'; then
            warn "Downloaded file is not the Ndot 57 font; refusing to install it."
            rm -f -- "$tmp"
            return 0
        fi
    fi

    chmod 644 -- "$tmp" 2>/dev/null || true
    if ! mv -f -- "$tmp" "$font_file"; then
        warn "Could not install the downloaded Ndot 57 font to $font_file."
        rm -f -- "$tmp"
        return 0
    fi
    ok "Ndot 57 font installed: $font_file"

    if command -v fc-cache >/dev/null 2>&1; then
        if fc-cache -fv "$font_dir"; then
            ok "Font cache refreshed."
        else
            warn "fc-cache failed; run 'fc-cache -fv' manually so the lockscreen picks the font up."
        fi
    else
        warn "fc-cache not found; run 'fc-cache -fv' manually so the lockscreen picks the font up."
    fi
}

make_scripts_executable() {
    step "Setting executable permissions"

    local dir="$TARGET_HOME/.local/bin"
    if [[ ! -d "$dir" ]]; then
        warn "~/.local/bin does not exist; no scripts to mark executable."
        return 0
    fi

    if [[ ! -d "$dir/kox-pickers" ]]; then
        info "No ~/.local/bin/kox-pickers directory present; skipping picker scripts."
    fi

    local file count=0
    while IFS= read -r -d '' file; do
        if [[ "$(head -c 2 "$file" 2>/dev/null)" == "#!" ]]; then
            chmod +x -- "$file"
            count=$((count + 1))
        fi
    done < <(find "$dir" -type f -print0)

    ok "$count script(s) marked executable (including kox-pickers/ and kox-widgets/ when present)."
}

migrate_legacy_kitty() {
    # K.OX now ships foot as the default terminal. Existing installs may
    # still carry a saved terminal=kitty choice, the old kitty config, or
    # its window-state cache. Preserve every other user default.
    local defaults="$TARGET_HOME/.config/hypr/defaults.lua"
    if [[ -f "$defaults" ]] && grep -qE '^[[:space:]]*terminal[[:space:]]*=[[:space:]]*"kitty"' "$defaults"; then
        if sed -i -E 's/^([[:space:]]*terminal[[:space:]]*=[[:space:]]*)"kitty"/\1"foot"/' "$defaults"; then
            info "Default terminal switched from kitty to foot."
        fi
    fi
    # Only retire the old KOX kitty config/cache once the kitty package is
    # actually gone, so an existing user terminal is never broken mid-way.
    if ! command -v kitty >/dev/null 2>&1; then
        if [[ -f "$TARGET_HOME/.config/kitty/kitty.conf" ]]; then
            rm -rf -- "$TARGET_HOME/.config/kitty"
            info "Removed legacy kitty config (kitty is no longer installed)."
        fi
        if [[ -d "$TARGET_HOME/.cache/kitty" ]]; then
            rm -rf -- "$TARGET_HOME/.cache/kitty"
            info "Removed legacy kitty cache."
        fi
    fi
}

restore_user_choices() {
    step "Restoring saved appearance"

    local pickers="$TARGET_HOME/.local/bin/kox-pickers"
    local state="$TARGET_HOME/.config/kox/pickers"

    if [[ -s "$state/theme" || -s "$state/accent" ]]; then
        if [[ -x "$pickers/kox-theme" ]]; then
            info "Re-applying the saved theme ..."
            # KOX_REPO lets accent-only restores find themes/<name>.css even
            # when the repository is not at the default ~/KOX-OS path.
            if KOX_REPO="$REPO_DIR" "$pickers/kox-theme" --restore; then
                ok "Theme restored."
            else
                warn "Could not restore the saved theme."
            fi
        else
            warn "kox-theme is missing; the saved theme was not restored."
        fi
    else
        info "No saved theme; keeping the shipped defaults."
    fi

    if [[ -s "$state/wallpaper" ]]; then
        if [[ -x "$pickers/kox-wallpaper" ]]; then
            info "Re-applying the saved wallpaper ..."
            if "$pickers/kox-wallpaper" --restore; then
                ok "Wallpaper restored."
            else
                warn "Could not restore the saved wallpaper."
            fi
        else
            warn "kox-wallpaper is missing; the saved wallpaper was not restored."
        fi
    fi

    if [[ -s "$state/cursor" ]]; then
        if [[ -x "$pickers/kox-cursor" ]]; then
            info "Re-applying the saved cursor ..."
            if "$pickers/kox-cursor" --restore; then
                ok "Cursor restored."
            else
                warn "Could not restore the saved cursor."
            fi
        else
            warn "kox-cursor is missing; the saved cursor was not restored."
        fi
    fi

    if [[ -s "$state/bar" ]]; then
        if [[ -x "$pickers/kox-bar" ]]; then
            info "Re-applying the saved bar style ..."
            # Deploy restores shipped waybar files; kox-bar re-renders the
            # saved style's templates with current scale + accent, swaps
            # them atomically and SIGUSR2-reloads Waybar. `kox update`
            # relies on this; live-only choice in $state/bar is preserved.
            if "$pickers/kox-bar" --restore; then
                ok "Bar style restored."
            else
                warn "Could not restore the saved bar style."
            fi
        else
            warn "kox-bar is missing; the saved bar style was not restored."
        fi
    fi
}

verify_deploy() {
    step "Verifying appearance deployment"

    local failed=0
    local qml="$TARGET_HOME/.config/kox-pickers/kox-coverflow.qml"
    local foot="$TARGET_HOME/.config/foot/foot.ini"
    local paper="$TARGET_HOME/.config/hypr/hyprpaper.conf"
    local theme_script="$TARGET_HOME/.local/bin/kox-pickers/kox-theme"

    if [[ -r "$qml" ]]; then
        ok "Theme picker QML is installed."
    else
        warn "Missing $qml; kox theme would fall back to fuzzel."
        failed=1
    fi

    if grep -qE '^[[:space:]]*\[main\][[:space:]]*$' "$foot" 2>/dev/null &&
       grep -qE '^[[:space:]]*font[[:space:]]*=.*:size=[0-9]' "$foot" 2>/dev/null; then
        ok "Foot terminal config is installed with a sized font."
    else
        warn "foot.ini is missing or has no sized [main] font."
        failed=1
    fi

    if grep -qE '^[[:space:]]*path[[:space:]]*=[[:space:]]*.*Pictures/Wallpapers/' "$paper" 2>/dev/null; then
        ok "Hyprpaper points at the wallpaper collection."
    else
        warn "hyprpaper.conf does not point into ~/Pictures/Wallpapers."
        failed=1
    fi

    if [[ -r "$theme_script" ]]; then
        local wall missing_walls=()
        while IFS= read -r wall; do
            [[ -r "$WALLPAPER_DIR/$wall" ]] || missing_walls+=("$wall")
        done < <(grep -oE 'Pictures/Wallpapers/[^|"]+' "$theme_script" 2>/dev/null |
            sed 's|.*/||' | sort -u)
        if ((${#missing_walls[@]} == 0)); then
            ok "All theme wallpapers are present."
        else
            warn "Missing theme wallpaper(s): ${missing_walls[*]}"
            failed=1
        fi
    else
        warn "kox-theme is missing; could not verify the wallpaper collection."
        failed=1
    fi

    if ((failed == 0)); then
        ok "Appearance deployment verified."
    else
        warn "Appearance deployment has gaps; see the warnings above."
    fi
}

ensure_path_block() {
    if grep -qF "$PATH_BEGIN" "$PROFILE_FILE"; then
        info "PATH block already present in ~/.bash_profile."
        return 0
    fi

    {
        printf '\n%s\n' "$PATH_BEGIN"
        printf '%s\n' \
            '# Put K.OX user scripts on PATH for login shells.' \
            'case ":$PATH:" in' \
            '    *":$HOME/.local/bin:"*) ;;' \
            '    *) export PATH="$HOME/.local/bin:$PATH" ;;' \
            'esac'
        printf '%s\n' "$PATH_END"
    } >>"$PROFILE_FILE"

    ok "Added ~/.local/bin to PATH in ~/.bash_profile."
}

# Rewrite a marker-delimited block in place. Keeps everything outside the
# markers untouched, preserves the file mode, and renames the replacement over
# the original so a login shell never observes a truncated profile.
rewrite_marked_block() {
    local file="$1" begin="$2" end="$3" emitter="$4"
    local tmp block

    tmp="$(mktemp -- "${file}.kox.XXXXXX")" || return 1
    block="$(mktemp -- "${TMPDIR:-/tmp}/kox-block.XXXXXX")" || {
        rm -f -- "$tmp"
        return 1
    }

    if ! "$emitter" >"$block"; then
        rm -f -- "$tmp" "$block"
        return 1
    fi

    if ! awk -v begin="$begin" -v end="$end" -v block="$block" '
        BEGIN {
            while ((getline line < block) > 0) body = body line "\n"
            close(block)
            sub(/^\n+/, "", body)
        }
        $0 == begin { printf "%s", body; skip = 1; next }
        skip && $0 == end { skip = 0; next }
        !skip { print }
    ' "$file" >"$tmp"; then
        rm -f -- "$tmp" "$block"
        return 1
    fi

    chmod --reference="$file" -- "$tmp" 2>/dev/null || true
    mv -f -- "$tmp" "$file"
    rm -f -- "$block"
}

# Pre-marker installs (and the repo's original ~/.bash_profile) wrote the
# autologin block without begin/end markers and without any session env. Remove
# that known block so the managed v2 block can take its place; leaving both
# would let the old `exec` fire before the new exports run.
strip_legacy_autologin_block() {
    local file="$1" tmp

    tmp="$(mktemp -- "${file}.kox.XXXXXX")" || return 1
    if ! awk '
        $0 == "# KOX OS - start the Wayland session automatically at login." { skip = 1; next }
        skip && $0 == "fi" { skip = 0; next }
        !skip { print }
    ' "$file" >"$tmp"; then
        rm -f -- "$tmp"
        return 1
    fi

    chmod --reference="$file" -- "$tmp" 2>/dev/null || true
    mv -f -- "$tmp" "$file"
}

ensure_autologin_block() {
    local legacy_marker="KOX OS - start the Wayland session automatically at login."

    if grep -qF "$AUTOLOGIN_BEGIN" "$PROFILE_FILE"; then
        # Always refresh the managed block. This is how an existing install
        # gains the fresh-install fixes (XDG_RUNTIME_DIR, session type,
        # Wayland Firefox, PATH) instead of being left on the old v1 block.
        info "Refreshing the managed Hyprland autologin block ..."
        rewrite_marked_block "$PROFILE_FILE" "$AUTOLOGIN_BEGIN" "$AUTOLOGIN_END" \
            emit_autologin_block ||
            die "Could not refresh the autologin block in $PROFILE_FILE."
        ok "Autologin block refreshed (session environment + PATH)."
        return 0
    fi

    if grep -qF "$legacy_marker" "$PROFILE_FILE"; then
        info "Replacing the legacy autologin block ..."
        strip_legacy_autologin_block "$PROFILE_FILE" ||
            die "Could not remove the legacy autologin block from $PROFILE_FILE."
    fi

    emit_autologin_block >>"$PROFILE_FILE"

    ok "Added guarded TTY1 Hyprland autologin to ~/.bash_profile."
}

emit_autologin_block() {
    printf '\n%s\n' "$AUTOLOGIN_BEGIN"
    cat <<'EOF'
# K.OX - start the Wayland session automatically on tty1 logins.
# Skipped for SSH/terminals, an existing display, or KOX_NO_SESSION=1.
# Export the session environment first: a fresh TTY login has almost none,
# and portals, D-Bus and Firefox break without it.
# exec replaces the login shell, so quitting Hyprland returns to the prompt.
if [[ "$(tty)" == "/dev/tty1" ]] \
   && [[ -z "$WAYLAND_DISPLAY" && -z "$DISPLAY" ]] \
   && [[ -z "$KOX_NO_SESSION" ]] \
   && command -v start-hyprland >/dev/null 2>&1
then
    # K.OX user scripts (kox-waybar-autostart, kox-session-env, kox-scale, ...)
    # must be reachable before the session starts, not only in interactive
    # shells. This is deliberately inside the guarded block and before exec.
    case ":$PATH:" in
        *":$HOME/.local/bin:"*) ;;
        *) export PATH="$HOME/.local/bin:$PATH" ;;
    esac

    # elogind/logind normally creates the runtime directory at login. Export
    # the conventional path if the session manager did not provide one; a
    # missing directory is then reported by Hyprland rather than silently
    # leaving clients without XDG_RUNTIME_DIR.
    if [[ -z "${XDG_RUNTIME_DIR:-}" ]]; then
        export XDG_RUNTIME_DIR="/run/user/$(id -u)"
    fi

    export XDG_SESSION_TYPE=wayland
    export XDG_SESSION_DESKTOP=Hyprland
    export XDG_CURRENT_DESKTOP=Hyprland
    export MOZ_ENABLE_WAYLAND=1

    # Some TTY logins (notably OpenRC/elogind) do not export the session bus
    # address. Point D-Bus clients at the standard user bus socket when it is
    # present; never invent an address that does not exist.
    if [[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" \
       && -n "${XDG_RUNTIME_DIR:-}" \
       && -S "$XDG_RUNTIME_DIR/bus" ]]; then
        export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
    fi

    # K.OX: launch via the proper watchdog launcher (no boot warning).
    exec start-hyprland
fi
EOF
    printf '%s\n' "$AUTOLOGIN_END"
}

configure_zsh_autologin() {
    # CachyOS and other Arch spins default to zsh as the login shell. The
    # guarded block goes into ~/.zprofile so it is actually read at login;
    # the ~/.bash_profile copy alone never runs for these users.
    local login_shell
    login_shell="$(getent passwd "$TARGET_USER" | cut -d: -f7 2>/dev/null || true)"
    [[ "$login_shell" == "zsh" ]] || return 0

    local zp="$TARGET_HOME/.zprofile"
    local legacy_marker="KOX OS - start the Wayland session automatically at login."

    if [[ ! -f "$zp" ]]; then
        printf '%s\n' '# K.OX - zprofile written by install.sh.' >"$zp"
    fi

    if grep -qF "$AUTOLOGIN_BEGIN" "$zp"; then
        rewrite_marked_block "$zp" "$AUTOLOGIN_BEGIN" "$AUTOLOGIN_END" \
            emit_autologin_block ||
            die "Could not refresh the autologin block in $zp."
        ok "Autologin block refreshed in ~/.zprofile."
        return 0
    fi

    if grep -qF "$legacy_marker" "$zp"; then
        strip_legacy_autologin_block "$zp" ||
            die "Could not remove the legacy autologin block from $zp."
    fi

    emit_autologin_block >>"$zp"
    ok "Added guarded TTY1 Hyprland autologin to ~/.zprofile (login shell is zsh)."
}

configure_shell() {
    step "Configuring login shell and autologin"

    touch "$PROFILE_FILE"
    if [[ ! -s "$PROFILE_FILE" ]]; then
        printf '%s\n' '[[ -f ~/.bashrc ]] && . ~/.bashrc' >"$PROFILE_FILE"
    fi

    ensure_path_block
    ensure_autologin_block
    configure_zsh_autologin

    ok "Shell configuration complete."
}

configure_bluez_autoenable() {
    # BlueZ powers adapters on at boot only when AutoEnable is true; the
    # packaged file ships it commented. Make it explicit so the Bluetooth
    # widget is not stuck on "off" after a fresh install.
    if [[ -f /etc/bluetooth/main.conf ]] &&
        ! grep -qE '^[[:space:]]*AutoEnable=true' /etc/bluetooth/main.conf; then
        sudo sed -i 's/^#AutoEnable=true/AutoEnable=true/' /etc/bluetooth/main.conf
        ok "BlueZ AutoEnable=true."
    fi
}

user_unit_exists() { # $1 = unit (with or without .service) -> 0 if listed
    local unit="${1%.service}.service"
    systemctl --user list-unit-files --no-legend --no-pager "$unit" 2>/dev/null |
        awk -v u="$unit" '$1 == u { found = 1 } END { exit(found ? 0 : 1) }'
}

setup_services_pika() {
    # PikaOS/systemd: enable the mandated units only after verifying each one
    # exists on this machine; a missing unit warns and never aborts. PipeWire
    # also socket-activates at login, so an absent .service is degraded, not
    # fatal. Arch-only steps never run here.
    step "Enabling PikaOS system services"

    ensure_system_service "NetworkManager" NetworkManager
    ensure_system_service "Bluetooth" bluetooth
    ensure_system_service "Power Profiles Daemon" power-profiles-daemon
    configure_bluez_autoenable

    step "Enabling PikaOS PipeWire user services"

    export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    if [[ ! -d "$XDG_RUNTIME_DIR" ]]; then
        info "Creating $XDG_RUNTIME_DIR ..."
        if sudo install -d -m 0700 -o "$(id -u)" -g "$(id -g)" "$XDG_RUNTIME_DIR"; then
            ok "Created $XDG_RUNTIME_DIR."
        else
            warn "Could not create $XDG_RUNTIME_DIR; user services may fail."
        fi
    fi

    if (( SYSTEMD_RUNNING )); then
        local unit
        for unit in pipewire.service pipewire-pulse.service wireplumber.service; do
            if user_unit_exists "$unit"; then
                ensure_user_service "$unit" "$unit"
            else
                warn "No user unit found for $unit on this Pika system; skipping (PipeWire may still socket-activate or start via session autostart)."
            fi
        done
    else
        info "Offline install: PipeWire user units start at the first Hyprland login via kox-pulse-autostart."
    fi
}

setup_services() {
    if [[ "$INIT_SYSTEM" == systemd ]]; then
        if [[ "$DISTRO_FAMILY" == pika ]]; then
            setup_services_pika
            return 0
        fi

        step "Enabling systemd system services"

        ensure_system_service "NetworkManager" NetworkManager
        ensure_system_service "Bluetooth" bluetooth
        ensure_system_service "Power Profiles Daemon" power-profiles-daemon
        # D-Bus is socket-activated by systemd; there is no unit to enable.

        if [[ -e /etc/systemd/system/multi-user.target.wants/connman.service ]]; then
            info "Disabling connman (NetworkManager owns the network stack) ..."
            if (( SYSTEMD_RUNNING )); then
                sudo systemctl disable --now connman >/dev/null 2>&1 || true
            else
                sudo systemctl --root=/ disable connman >/dev/null 2>&1 || true
            fi
            ok "connman disabled."
        fi

        configure_bluez_autoenable

        step "Enabling PipeWire user services"

        export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
        if [[ ! -d "$XDG_RUNTIME_DIR" ]]; then
            info "Creating $XDG_RUNTIME_DIR ..."
            if sudo install -d -m 0700 -o "$(id -u)" -g "$(id -g)" "$XDG_RUNTIME_DIR"; then
                ok "Created $XDG_RUNTIME_DIR."
            else
                warn "Could not create $XDG_RUNTIME_DIR; user services may fail."
            fi
        fi

        if (( SYSTEMD_RUNNING )); then
            ensure_user_service pipewire.socket "PipeWire socket"
            ensure_user_service pipewire-pulse.socket "PipeWire Pulse socket"
            ensure_user_service wireplumber.service "WirePlumber"
        else
            info "Offline install: PipeWire user units start at the first Hyprland login via kox-pulse-autostart."
        fi
        return 0
    fi

    step "Enabling OpenRC system services"

    ensure_system_service "D-Bus" dbus
    ensure_system_service "NetworkManager" NetworkManager
    ensure_system_service "Bluetooth" bluetoothd bluetooth
    ensure_system_service "Power Profiles Daemon" power-profiles-daemon

    # Artix's live environment ships connman. Left enabled it races
    # NetworkManager for wlan0/eth0, and the Waybar Wi-Fi widget (nmcli)
    # then sees no usable interface. NetworkManager is the supported stack.
    if [[ -e /etc/runlevels/default/connmand ]]; then
        info "Disabling connmand (NetworkManager owns the network stack) ..."
        sudo rc-update del connmand default >/dev/null 2>&1 || true
        sudo rc-service connmand stop >/dev/null 2>&1 || true
        ok "connmand disabled."
    fi

    configure_bluez_autoenable

    step "Enabling PipeWire user services"

    export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    if [[ ! -d "$XDG_RUNTIME_DIR" ]]; then
        info "Creating $XDG_RUNTIME_DIR ..."
        if sudo install -d -m 0700 -o "$(id -u)" -g "$(id -g)" "$XDG_RUNTIME_DIR"; then
            ok "Created $XDG_RUNTIME_DIR."
        else
            warn "Could not create $XDG_RUNTIME_DIR; user services may fail."
        fi
    fi

    if [[ -x /etc/user/init.d/dbus ]]; then
        if rc-service --user dbus status >/dev/null 2>&1; then
            ok "Session D-Bus is already running."
        elif rc-service --user dbus start >/dev/null 2>&1; then
            ok "Session D-Bus started."
        else
            warn "Could not start the session D-Bus service."
        fi
    else
        warn "No session D-Bus OpenRC user service found."
    fi

    ensure_user_service pipewire "PipeWire"
    ensure_user_service wireplumber "WirePlumber"

    if [[ -x /etc/user/init.d/pipewire-pulse ]]; then
        ensure_user_service pipewire-pulse "PipeWire Pulse"
    else
        warn "No OpenRC user service for pipewire-pulse; K.OX starts it via kox-pulse-autostart inside Hyprland."
    fi
}

setup_groups() {
    step "Configuring user groups"

    local wanted=(wheel network audio video storage)
    local present=() missing=()
    local group

    for group in "${wanted[@]}"; do
        if getent group "$group" >/dev/null 2>&1; then
            present+=("$group")
        else
            missing+=("$group")
        fi
    done
    if ((${#missing[@]})); then
        warn "Missing system group(s): ${missing[*]}"
    fi
    if ((${#present[@]} == 0)); then
        return 0
    fi

    local current needed=()
    current="$(id -nG "$TARGET_USER" 2>/dev/null || true)"
    for group in "${present[@]}"; do
        if ! grep -qw -- "$group" <<<"$current"; then
            needed+=("$group")
        fi
    done

    if ((${#needed[@]} == 0)); then
        ok "$TARGET_USER is already a member of: ${present[*]}"
        return 0
    fi

    local csv
    csv="$(IFS=,; printf '%s' "${needed[*]}")"
    if sudo usermod -aG "$csv" "$TARGET_USER"; then
        ok "Added $TARGET_USER to: ${needed[*]}"
        info "Group changes take effect after you log out or reboot."
    else
        warn "Could not add $TARGET_USER to: ${needed[*]}"
    fi
}

install_system_files() {
    step "Installing K.OX system configuration"

    local rule_src="$REPO_DIR/etc/polkit-1/rules.d/49-kox-network.rules"
    local rule_dst="/etc/polkit-1/rules.d/49-kox-network.rules"

    # NetworkManager's stock polkit rule only allows the wheel group.
    # Without this rule every Wi-Fi connect/forget from the panel fails with
    # "Insufficient privileges". The network group is the intended gate.
    # (The polkit-gnome agent autostarted from hypr/autostart.lua covers
    # interactive auth such as udisks LUKS unlock; this rule keeps panel
    # network actions prompt-free.)
    if [[ -f "$rule_src" ]]; then
        if sudo install -Dm644 -o root -g root "$rule_src" "$rule_dst"; then
            ok "Installed NetworkManager polkit rule."
        else
            warn "Could not install the NetworkManager polkit rule."
        fi
    else
        warn "Missing $rule_src; Wi-Fi management may require authentication."
    fi

    # Arch/systemd only: some Arch logind policies require interactive
    # authentication for suspend/power-off/reboot. The polkit-gnome agent
    # autostarted from hypr/autostart.lua can answer those prompts now, but
    # this rule keeps the power menu prompt-free for local sessions (an
    # explicit, defensive counterpart to the default policy).
    if [[ "$INIT_SYSTEM" == systemd && "$DISTRO_FAMILY" == arch ]]; then
        local lr_src="$REPO_DIR/etc/polkit-1/rules.d/10-kox-login1-noauth.rules"
        local lr_dst="/etc/polkit-1/rules.d/10-kox-login1-noauth.rules"
        if [[ -f "$lr_src" ]]; then
            if sudo install -Dm644 -o root -g root "$lr_src" "$lr_dst"; then
                ok "Installed Arch logind polkit rule (power menu)."
            else
                warn "Could not install the Arch logind polkit rule."
            fi
        fi
    fi
}

# -----------------------------------------------------------------------------
# Plymouth boot splash (Arch/systemd only)
#
# Install counterpart to scripts/remove-plymouth.sh. main stays strictly
# OpenRC-compatible: every function below is a no-op unless the detected
# platform is Arch/CachyOS with systemd.
# -----------------------------------------------------------------------------
plymouth_hooks_line() {
    # Emit a HOOKS=(...) line with plymouth after udev (or base), or nothing
    # when the hook is already present. Pure function, safe to test.
    local hooks_line="$1" inner anchor=-1 i
    inner="${hooks_line#*(}"
    inner="${inner%)*}"
    local -a hooks=() out=()
    read -r -a hooks <<< "$inner"

    for i in "${!hooks[@]}"; do
        [[ "${hooks[$i]}" == plymouth ]] && return 0
    done

    for i in "${!hooks[@]}"; do
        [[ "${hooks[$i]}" == udev ]] && { anchor=$i; break; }
    done
    if (( anchor < 0 )); then
        for i in "${!hooks[@]}"; do
            [[ "${hooks[$i]}" == base ]] && { anchor=$i; break; }
        done
    fi

    if (( anchor >= 0 )); then
        out=("${hooks[@]:0:anchor+1}" plymouth "${hooks[@]:anchor+1}")
    else
        out=("${hooks[@]}" plymouth)
    fi
    printf 'HOOKS=(%s)\n' "${out[*]}"
}

grub_splash_line() {
    # Emit GRUB_CMDLINE_LINUX_DEFAULT with splash appended (keeping the
    # original quoting), or nothing when splash is already present.
    local line="$1" key raw value quote='"'
    key="${line%%=*}"
    raw="${line#*=}"
    if [[ "$raw" == \"*\" ]]; then
        value="${raw:1:${#raw}-2}"
    elif [[ "$raw" == \'*\' ]]; then
        quote="'"
        value="${raw:1:${#raw}-2}"
    else
        value="$raw"
    fi

    [[ "$value" =~ (^|[[:space:]])splash([[:space:]]|$) ]] && return 0

    local new_value="splash"
    [[ -n "$value" ]] && new_value="$value splash"
    printf '%s=%s%s%s\n' "$key" "$quote" "$new_value" "$quote"
}

write_root_file() {
    # Replace a root-owned system file, keeping a timestamped backup beside
    # it. Only the two boot-config files below use this path.
    local file="$1" ts="$2" content="$3" tmp
    tmp="$(mktemp)" || { warn "Could not create a temporary file for $file."; return 1; }
    printf '%s\n' "$content" > "$tmp" || {
        warn "Could not write a temporary copy of $file."
        rm -f -- "$tmp"
        return 1
    }

    if ! sudo cp -a -- "$file" "$file.kox-install-plymouth.$ts.bak"; then
        warn "Could not back up $file; leaving it unchanged."
        rm -f -- "$tmp"
        return 1
    fi
    if ! sudo install -m 644 -- "$tmp" "$file"; then
        warn "Could not write $file; its backup is $file.kox-install-plymouth.$ts.bak."
        rm -f -- "$tmp"
        return 1
    fi

    rm -f -- "$tmp"
    ok "Updated $file (backup: $file.kox-install-plymouth.$ts.bak)."
}

ensure_mkinitcpio_plymouth_hook() {
    local ts="$1" conf="${2:-/etc/mkinitcpio.conf}" hooks_line new_line
    if [[ ! -f "$conf" ]]; then
        warn "$conf not found; the plymouth hook was not added."
        return 1
    fi

    hooks_line="$(grep -m1 -E '^[[:space:]]*HOOKS=\(' "$conf" 2>/dev/null || true)"
    if [[ -z "$hooks_line" ]]; then
        warn "No HOOKS=(...) line in $conf; the plymouth hook was not added."
        return 1
    fi

    new_line="$(plymouth_hooks_line "$hooks_line")"
    if [[ -z "$new_line" ]]; then
        info "mkinitcpio: plymouth hook already present."
        return 0
    fi

    write_root_file "$conf" "$ts" "$(awk -v repl="$new_line" \
        '/^[[:space:]]*HOOKS=\(/ && !done { print repl; done=1; next } { print }' "$conf")" || return 1
    info "mkinitcpio: $new_line"
}

ensure_grub_splash() {
    local ts="$1" grub="${2:-/etc/default/grub}" line new_line
    if [[ ! -f "$grub" ]]; then
        warn "$grub not found; the splash kernel parameter was not added."
        return 1
    fi

    line="$(grep -m1 -E '^[[:space:]]*GRUB_CMDLINE_LINUX_DEFAULT=' "$grub" 2>/dev/null || true)"
    if [[ -z "$line" ]]; then
        warn "No GRUB_CMDLINE_LINUX_DEFAULT line in $grub; splash was not added."
        return 1
    fi

    new_line="$(grub_splash_line "$line")"
    if [[ -z "$new_line" ]]; then
        info "GRUB: splash already present."
        return 0
    fi

    write_root_file "$grub" "$ts" "$(awk -v repl="$new_line" \
        '/^[[:space:]]*GRUB_CMDLINE_LINUX_DEFAULT=/ && !done { print repl; done=1; next } { print }' "$grub")" || return 1
    info "GRUB: $new_line"
}

install_plymouth() {
    if [[ "$DISTRO_FAMILY" != arch || "$INIT_SYSTEM" != systemd ]]; then
        info "Plymouth is Arch/systemd-only; skipping on ${DISTRO_FAMILY:-unknown}/${INIT_SYSTEM:-unknown}."
        return 0
    fi

    step "Installing the KOX Plymouth boot splash"

    local theme_src="$REPO_DIR/plymouth/themes/kox"
    local theme_dst="/usr/share/plymouth/themes/kox"
    local ts
    ts="$(date +%Y%m%d%H%M%S)"

    if [[ ! -d "$theme_src" ]]; then
        warn "Missing $theme_src; the KOX Plymouth theme was not installed."
        return 0
    fi

    info "Ensuring plymouth is installed ..."
    if ! sudo pacman -S --needed --noconfirm plymouth; then
        warn "Could not install plymouth; the boot splash is unchanged."
        return 0
    fi

    info "Installing the KOX Plymouth theme in $theme_dst ..."
    if ! sudo install -d -m 755 "$theme_dst"; then
        warn "Could not create $theme_dst; the boot splash is unchanged."
        return 0
    fi
    if ! sudo cp -a -- "$theme_src/." "$theme_dst/"; then
        warn "Could not copy the KOX Plymouth theme; the boot splash is unchanged."
        return 0
    fi

    if command -v plymouth-set-default-theme >/dev/null 2>&1; then
        if sudo plymouth-set-default-theme kox; then
            ok "Plymouth default theme set to kox."
        else
            warn "Could not set the Plymouth default theme to kox."
        fi
    else
        warn "plymouth-set-default-theme is missing; the default theme was not changed."
    fi

    ensure_mkinitcpio_plymouth_hook "$ts" || true
    ensure_grub_splash "$ts" || true

    if command -v grub-mkconfig >/dev/null 2>&1; then
        if sudo grub-mkconfig -o /boot/grub/grub.cfg; then
            ok "Rebuilt /boot/grub/grub.cfg."
        else
            warn "grub-mkconfig failed; the GRUB menu was not rebuilt."
        fi
    else
        warn "grub-mkconfig not found; the GRUB menu was not rebuilt."
    fi

    if command -v mkinitcpio >/dev/null 2>&1; then
        if sudo mkinitcpio -P; then
            ok "Rebuilt the initramfs (mkinitcpio -P)."
        else
            warn "mkinitcpio -P failed; the KOX splash may not appear."
        fi
    else
        warn "mkinitcpio not found; the initramfs was not rebuilt."
    fi

    # Boot services (arch/systemd only; install_plymouth already gated
    # above). The plymouth package normally enables these via presets;
    # enable explicitly so a preset-less image still boots the splash.
    if command -v systemctl >/dev/null 2>&1; then
        if sudo systemctl enable plymouth-start.service plymouth-quit.service plymouth-quit-wait.service >/dev/null 2>&1; then
            ok "Plymouth boot services enabled."
        else
            warn "Could not enable Plymouth boot services; splash may not appear."
        fi
    fi

    info "Reboot to see the KOX splash. No reboot was performed."
}

verify_critical_services() {
    step "Checking critical services"

    printf 'Checking critical services...\n'

    local unhealthy=0

    if [[ "$INIT_SYSTEM" == systemd ]]; then
        if (( SYSTEMD_RUNNING )); then
            if systemctl is-active --quiet dbus 2>/dev/null; then
                ok "dbus is active."
            else
                warn "dbus is NOT active (systemctl is-active dbus). Portals and app launch will fail."
                unhealthy=1
            fi
        else
            info "Offline install: dbus starts with the next boot."
        fi
    else
        if rc-service dbus status >/dev/null 2>&1; then
            ok "dbus is running."
        else
            warn "dbus is NOT running (rc-service dbus status). Portals and app launch will fail."
            unhealthy=1
        fi
    fi

    # A missing portal binary is the other half of the black-screen failure
    # mode: the bus can be up while no portal service answers activation.
    if command -v xdg-desktop-portal >/dev/null 2>&1; then
        ok "xdg-desktop-portal is installed."
    else
        warn "xdg-desktop-portal is missing; GTK/portal apps may not launch."
        unhealthy=1
    fi

    if ((unhealthy == 0)); then
        ok "Critical services look healthy."
    fi
    return 0
}

# Phase 9 I6: counts table + chosen fallbacks + backup/log pointers + next
# steps. Display only -- never affects the exit code (core failures already
# exited non-zero via die/ERR before this point).
print_install_summary() {
    step "Install summary"
    local commit="unknown"
    if [[ -d "$REPO_DIR/.git" ]] && command -v git >/dev/null 2>&1; then
        commit="$(git -C "$REPO_DIR" rev-parse HEAD 2>/dev/null || printf unknown)"
    fi
    printf '  Distro/branch : %s (%s)\n' "${DISTRO_FAMILY:-unknown}" "${DISTRO_BRANCH:-unknown}"
    printf '  Git commit    : %s\n' "$commit"
    printf '  Packages      : %d installed, %d skipped, %d failed\n' \
        "${#INSTALL_INSTALLED[@]}" "${#INSTALL_SKIPPED[@]}" "${#INSTALL_FAILED[@]}"
    printf '  Fallbacks     : quickshell=%s adw_gtk=%s fonts=%s\n' \
        "${QUICKSHELL_PATH:-unset}" "${ADW_FALLBACK_PATH:-unset}" "${FONT_PATH:-unset}"
    printf '  Backup (whole): %s\n' "${BACKUP_DIR:-none recorded}"
    if [[ -n "${PIKA_BACKUP_DIR:-}" ]]; then
        printf '  Backup (pika) : %s\n' "$PIKA_BACKUP_DIR"
    fi
    printf '  Log file      : %s\n' "${INSTALL_LOG_FILE:-not recorded}"
    if [[ -n "${INSTALL_MANIFEST_FILE:-}" ]]; then
        printf '  Manifest      : %s\n' "$INSTALL_MANIFEST_FILE"
    fi
    printf '\n  Next steps:\n'
    printf '    1. Log out and back in\n'
    printf '    2. Run: kox doctor\n'
    printf '    3. Run: kox update --dry-run\n'
    printf '    4. Run: bash scripts/pika-evidence.sh\n'
}

print_final() {
    printf '\n  %s%s━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━%s\n' "$PINK" "$BOLD" "$RESET"
    printf '  %s%s  K.OX  ·  INSTALLED%s\n' "$PINK" "$BOLD" "$RESET"
    printf '  %s%s━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━%s\n' "$PINK" "$BOLD" "$RESET"
    printf '\n  %sWelcome, %s.%s\n\n' "$BOLD" "$KOX_USER_NAME" "$RESET"
    printf '  %sReboot to start your new desktop:%s\n' "$DIM" "$RESET"
    printf '    %s%ssudo reboot%s\n\n' "$BOLD" "$CYAN" "$RESET"
    printf '  On reboot, log in on %sTTY1%s and Hyprland will start automatically.\n' "$BOLD" "$RESET"
    printf '  TTY2-TTY6 remain plain consoles if you ever need to troubleshoot.\n'
    printf '  After login, run %skox doctor%s to verify the installation.\n' "$BOLD" "$RESET"

    if [[ -n "$BACKUP_DIR" ]]; then
        printf '\n  Your previous configuration was backed up to:\n'
        printf '    %s%s%s\n' "$CYAN" "$BACKUP_DIR" "$RESET"
    fi

    if ((WARNINGS == 1)); then
        printf '\n  %s1 non-fatal warning was reported above.%s\n' "$YELLOW" "$RESET"
    elif ((WARNINGS > 1)); then
        printf '\n  %s%d non-fatal warnings were reported above.%s\n' "$YELLOW" "$WARNINGS" "$RESET"
    fi

    printf '\n  %s%sK.OX is ready.%s\n\n' "$GREEN" "$BOLD" "$RESET"
}

# -----------------------------------------------------------------------------
# Dry-run walker (v2 Phase 6a, D11) — SEPARATE from deploy_tree above.
# The rename loop in deploy_tree is never touched by dry-run: this walker
# only READS the source trees and destination paths and prints the planned
# action per destination (create/overwrite/skip). It writes nothing: no
# files, no directories, no manifest, no backups, no logs. Offline by
# construction — sudo auth, the internet check, package installation, and
# service setup are reported as deferred, never attempted. Refusals that
# DO apply (interactive gate, root refusal, target-home, platform, repo
# completeness) share the exact functions/strings of the real preflight.
# Output lines are `<action>\t<path-relative-to-TARGET_HOME>` in a fixed
# tree order (deploy_tree call sites in main(): .config, .local, themes,
# bar-styles — plus wallpapers with their create/skip semantics).
# -----------------------------------------------------------------------------
dryrun_tree_lines() { # $1=src $2=dest-rel $3=tree|wallpaper
    local src="$1" destrel="$2" mode="$3"
    [[ -d "$src" ]] || return 0
    local entry rel dest
    while IFS= read -r -d '' entry; do
        rel="${entry#"$src"/}"
        dest="$TARGET_HOME/$destrel/$rel"
        if [[ "$mode" == "wallpaper" ]]; then
            # deploy_wallpapers semantics: present+non-empty -> skip.
            if [[ -s "$dest" ]]; then
                printf 'skip\t%s/%s\n' "$destrel" "$rel"
            else
                printf 'create\t%s/%s\n' "$destrel" "$rel"
            fi
        elif [[ "$mode" == "themes" ]]; then
            # deploy_tree_skip_identical semantics: identical content -> skip.
            if theme_entry_identical "$entry" "$dest"; then
                printf 'skip\t%s/%s\n' "$destrel" "$rel"
            elif [[ -e "$dest" || -L "$dest" ]]; then
                printf 'overwrite\t%s/%s\n' "$destrel" "$rel"
            else
                printf 'create\t%s/%s\n' "$destrel" "$rel"
            fi
        elif [[ -e "$dest" || -L "$dest" ]]; then
            # deploy_tree replaces unconditionally (mv -fT per entry).
            printf 'overwrite\t%s/%s\n' "$destrel" "$rel"
        else
            printf 'create\t%s/%s\n' "$destrel" "$rel"
        fi
    done < <(find "$src" -mindepth 1 \( -type f -o -type l \) -print0 | LC_ALL=C sort -z)
}

dryrun_plan_lines() {
    dryrun_tree_lines "$REPO_DIR/.config" ".config" tree
    dryrun_tree_lines "$REPO_DIR/.local" ".local" tree
    dryrun_tree_lines "$REPO_DIR/themes" ".local/share/kox/themes" themes
    dryrun_tree_lines "$REPO_DIR/bar-styles" ".local/share/kox/bar-styles" tree
    dryrun_tree_lines "$REPO_DIR/wallpapers" "Pictures/Wallpapers" wallpaper
}

# Phase 9 I4: package-stage plan lines for --dry-run. Every line is prefixed
# [dry-run] and NOTHING here executes (no apt-get update, no apt-cache probe):
# the real run performs availability filtering first. The legacy tree plan
# (create/overwrite/skip lines) keeps its format for the manifest-identical
# fixture contract; these lines are human-plan additions only.
dry_package_plan_lines() {
    if [[ "${DISTRO_FAMILY:-}" == pika ]]; then
        printf '[dry-run] sudo apt-get update\n'
        local -a debs=()
        local seen=" "
        local arch deb tier note tok
        while IFS='|' read -r arch deb tier note || [[ -n "${arch:-}" ]]; do
            case "${arch:-}" in
                ''|'#'*) continue ;;
            esac
            case "$tier" in
                core|optional) ;;
                *) continue ;;
            esac
            if [[ -z "$deb" || "$deb" == "-" ]]; then
                continue
            fi
            local -a toks=()
            read -ra toks <<< "$deb"
            for tok in "${toks[@]}"; do
                case "$seen" in
                    *" $tok "*) ;;
                    *) debs+=("$tok"); seen+="$tok " ;;
                esac
            done
        done < "$REPO_DIR/packages/pika.map"
        printf '[dry-run] sudo apt-get install -y'
        printf ' %s' "${debs[@]}"
        printf '\n'
        printf '[dry-run] quickshell decision tree (apt | source-build | skip)\n'
        printf '[dry-run] adw-gtk acquisition (tarball | build | skip)\n'
        printf '[dry-run] JetBrainsMono Nerd Font (apt fonts-jetbrains-mono + download)\n'
    else
        printf '[dry-run] sudo pacman -S --needed --noconfirm %s\n' "${PACKAGES[*]}"
    fi
    printf '[dry-run] backup existing configs (timestamped snapshot before deploy)\n'
    printf '[dry-run] deploy dotfiles (tree plan below)\n'
    printf '[dry-run] enable services (verify each unit exists first)\n'
}

dry_run_main() { # $@ = original args (scans for --porcelain)
    local porcelain=0 arg plan
    for arg in "$@"; do [[ "$arg" == "--porcelain" ]] && porcelain=1; done

    # Same gates as preflight, in the same order, minus the network/sudo
    # stages (deferred below). Porcelain mode keeps stdout pure plan lines.
    if (( porcelain )); then
        {
            if [[ "${KOX_ASSUME_DEFAULTS:-0}" != "1" ]]; then
                [[ -t 0 ]] || die "This installer is interactive. Run it directly from a terminal."
            fi
            refuse_root
            [[ -n "$TARGET_HOME" && -d "$TARGET_HOME" ]] || die "Could not determine the home directory for $TARGET_USER."
            require_repo_cwd
            [[ -n "$INIT_SYSTEM" ]] || die "Platform detection did not run."
            validate_repo_completeness
        } >/dev/null
        printf '%s\n' "$(dryrun_plan_lines)"
        return 0
    fi

    step "Dry-run plan (read-only; nothing will be written)"
    if [[ "${KOX_ASSUME_DEFAULTS:-0}" != "1" ]]; then
        [[ -t 0 ]] || die "This installer is interactive. Run it directly from a terminal."
    fi
    refuse_root
    [[ -n "$TARGET_HOME" && -d "$TARGET_HOME" ]] || die "Could not determine the home directory for $TARGET_USER."
    ok "Running as non-root user: $TARGET_USER"
    require_repo_cwd
    [[ -n "$INIT_SYSTEM" ]] || die "Platform detection did not run."
    ok "$PLATFORM_LABEL detected"
    info "Distro: ${DISTRO_FAMILY:-unknown} (branch: ${DISTRO_BRANCH:-unknown})"
    validate_repo_completeness
    info "Deferred in dry-run (offline; never attempted): sudo authentication, internet check, package installation, service setup, system files, manifest writing."
    info "Planned package/system commands:"
    dry_package_plan_lines
    plan="$(dryrun_plan_lines)"
    info "Planned actions:"
    [[ -n "$plan" ]] && printf '%s\n' "$plan"
    local n_create n_overwrite n_skip
    n_create="$(printf '%s\n' "$plan" | grep -c '^create'$'\t' || true)"
    n_overwrite="$(printf '%s\n' "$plan" | grep -c '^overwrite'$'\t' || true)"
    n_skip="$(printf '%s\n' "$plan" | grep -c '^skip'$'\t' || true)"
    printf 'Plan summary: %s create, %s overwrite, %s skip\n' "$n_create" "$n_overwrite" "$n_skip"
    ok "Dry-run complete: no files, directories, manifest, or state were written."
    return 0
}

# -----------------------------------------------------------------------------
# Install journal (Phase 9 I2): timestamped tee log + machine-readable
# manifest. The entry wrapper (bottom of file) tees real runs to
# ~/.local/state/kox/install-<UTC>.log and points this manifest at the sibling
# .json. Dry-run and restore modes never set these up (they write nothing).
# -----------------------------------------------------------------------------
install_json_escape() {
    printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
}

install_json_array() { # $@ = items -> ["a", "b"]  ([] when empty)
    local out="[" first=1 item
    for item in "$@"; do
        if (( first )); then first=0; else out+=","; fi
        out+=" \"$(install_json_escape "$item")\""
    done
    printf '%s]' "$out"
}

setup_install_logging() {
    INSTALL_RUN_ID="$(date -u +%Y%m%dT%H%M%SZ 2>/dev/null || printf unknown)"
    local state_dir="$TARGET_HOME/.local/state/kox"
    if ! mkdir -p -- "$state_dir" 2>/dev/null; then
        INSTALL_LOG_FILE=""
        INSTALL_MANIFEST_FILE=""
        return 0
    fi
    # Same-second re-runs must not overwrite an earlier log/manifest (I3):
    # suffix the run id until both paths are free.
    local base_id="$INSTALL_RUN_ID" n=1
    while [[ -e "$state_dir/install-$INSTALL_RUN_ID.log" || -e "$state_dir/install-$INSTALL_RUN_ID.json" ]]; do
        INSTALL_RUN_ID="${base_id}-${n}"
        n=$((n + 1))
    done
    INSTALL_LOG_FILE="$state_dir/install-$INSTALL_RUN_ID.log"
    INSTALL_MANIFEST_FILE="$state_dir/install-$INSTALL_RUN_ID.json"
    if ! : > "$INSTALL_LOG_FILE" 2>/dev/null; then
        INSTALL_LOG_FILE=""
        INSTALL_MANIFEST_FILE=""
    fi
}

write_install_manifest() {
    [[ -n "${INSTALL_MANIFEST_FILE:-}" && -n "${INSTALL_RUN_ID:-}" ]] || return 0
    local manifest_dir
    manifest_dir="$(dirname -- "$INSTALL_MANIFEST_FILE")"
    mkdir -p -- "$manifest_dir" 2>/dev/null || return 0
    local commit="unknown"
    if [[ -d "$REPO_DIR/.git" ]] && command -v git >/dev/null 2>&1; then
        commit="$(git -C "$REPO_DIR" rev-parse HEAD 2>/dev/null || printf unknown)"
    fi
    local tmp=""
    if ! tmp="$(mktemp "$manifest_dir/.install-manifest.XXXXXX" 2>/dev/null)"; then
        return 0
    fi
    {
        printf '{\n'
        printf '  "timestamp_utc": "%s",\n' "$(install_json_escape "$INSTALL_RUN_ID")"
        printf '  "distro": "%s",\n' "$(install_json_escape "${DISTRO_FAMILY:-unknown}")"
        printf '  "branch": "%s",\n' "$(install_json_escape "${DISTRO_BRANCH:-unknown}")"
        printf '  "git_commit": "%s",\n' "$(install_json_escape "$commit")"
        printf '  "backup_dir": "%s",\n' "$(install_json_escape "${BACKUP_DIR:-}")"
        printf '  "pika_backup_dir": "%s",\n' "$(install_json_escape "${PIKA_BACKUP_DIR:-}")"
        printf '  "log_file": "%s",\n' "$(install_json_escape "${INSTALL_LOG_FILE:-}")"
        printf '  "fallbacks": {\n'
        printf '    "quickshell": "%s",\n' "$(install_json_escape "${QUICKSHELL_PATH:-unset}")"
        printf '    "adw_gtk": "%s",\n' "$(install_json_escape "${ADW_FALLBACK_PATH:-unset}")"
        printf '    "fonts": "%s"\n' "$(install_json_escape "${FONT_PATH:-unset}")"
        printf '  },\n'
        printf '  "installed": %s,\n' "$(install_json_array "${INSTALL_INSTALLED[@]}")"
        printf '  "skipped": %s,\n' "$(install_json_array "${INSTALL_SKIPPED[@]}")"
        printf '  "failed": %s\n' "$(install_json_array "${INSTALL_FAILED[@]}")"
        printf '}\n'
    } > "$tmp" || { rm -f -- "$tmp"; return 0; }
    if ! mv -f -- "$tmp" "$INSTALL_MANIFEST_FILE" 2>/dev/null; then
        rm -f -- "$tmp" 2>/dev/null || true
    fi
}

# -----------------------------------------------------------------------------
# Deploy manifest (v2 Phase 6a; contract C9 as aligned: canonical key is
# bind_count=). Written ONLY by a real deploy, atomically (temp+rename in
# the manifest directory). bind_count is derived at deploy time — after
# the deployed config is in place and Hyprland reloaded where running —
# from the deployed configuration's runtime bind list when a session is
# reachable; with no session at deploy time it stays UNVERIFIED (the
# binds health row then WARNs, never FAILs, per C9). Doctor/check and
# dry-run never write this file.
# -----------------------------------------------------------------------------
# Static bind derivation (Phase 6c; contract C9 as corrected): count
# the binds the DEPLOYED config source will register, without any
# session. Understood forms (anything else -> UNVERIFIED, never guess):
#   - statement-initial `safe_bind(` calls in any .config/hypr/*.lua
#     (the safe_bind definition line itself is not a call);
#   - numeric loops `for v = a, b [, step] do ... end` with integer
#     literal bounds: body statement-initial safe_bind calls multiply
#     by the iteration count; nested blocks inside such a loop are
#     not understood (UNVERIFIED);
#   - conditional (if-block) statement-initial safe_bind calls count
#     once each: the static expectation is what the deployed source
#     registers where its guarded DSP APIs exist (the healthy state);
#   - the rescue `pcall(hl.bind, ...)` in hyprland.lua counts ZERO:
#     it is a temporary guard removed once bindings register;
#   - `hl.bind` inside the safe_bind definition is its implementation,
#     not a bind; any other hl.bind occurrence -> UNVERIFIED;
#   - known dynamic loads only: dofile/loadfile with a literal
#     ".config/hypr/<name>.lua" path, literal require("name"), and
#     hyprland.lua's `pcall(require, module)` loader loop. Generic
#     for/while loops containing binds, dynamic generation beyond the
#     numeric form, nested numeric loops, non-statement-initial
#     safe_bind uses, missing bindings.lua/hyprland.lua -> UNVERIFIED.
static_bind_count() { # $1 = deployed .config/hypr dir -> count|UNVERIFIED
    local cfg="$1"
    [[ -d "$cfg" && -f "$cfg/bindings.lua" && -f "$cfg/hyprland.lua" ]] || { printf 'UNVERIFIED\n'; return 0; }
    local total=0 f n
    for f in "$cfg"/*.lua; do
        n="$(awk '
function indent_of(s,   x) { x = 0; while (substr(s, x + 1, 1) == " ") x++; return substr(s, 1, x) }
function fail() { exit 42 }
BEGIN { total = 0; in_def = 0; def_indent = ""; loop_mode = 0; loop_indent = ""; loop_iters = 0; loop_binds = 0 }
FNR == 1 { in_def = 0; loop_mode = 0; loop_binds = 0 }
/^[ \t]*--/ { next }
{
    line = $0
    ind = indent_of(line)
    rest = substr(line, length(ind) + 1)

    if (in_def) {
        if (ind == def_indent && rest ~ /^end(\s|$)/) in_def = 0
        next
    }
    if (line ~ /local[ \t]+function[ \t]+safe_bind[ \t]*\(/) { in_def = 1; def_indent = ind; next }

    # dynamic loads: only known literal forms are understood
    if (line ~ /\<(dofile|loadfile)\>/) {
        if (line !~ /"[^"]*\.config\/hypr\/[A-Za-z0-9_.-]+\.lua"/ && line !~ /\x27[^\x27]*\.config\/hypr\/[A-Za-z0-9_.-]+\.lua\x27/) fail()
    }
    if (line ~ /\<require\>[ \t]*\(/) {
        if (line !~ /require[ \t]*\([ \t]*"[^"]+"[ \t]*\)/) fail()
    } else if (line ~ /\<require\>/) {
        if (line !~ /require[ \t]*,[ \t]*module/) fail()
    }

    # hl.bind occurrences (rescue form in hyprland.lua excluded)
    if (line ~ /hl\.bind[ \t]*\(/) {
        is_rescue = (FILENAME ~ /hyprland\.lua$/ && line ~ /pcall\([ \t]*hl\.bind[ \t]*,/)
        if (!is_rescue) fail()
    }

    # safe_bind occurrences
    has_sb = (line ~ /\<safe_bind\>/)
    if (has_sb) {
        if (rest ~ /^safe_bind[ \t]*\(/ && line !~ /\<safe_bind\>.*\<safe_bind\>/) {
            if (loop_mode == 1) loop_binds++
            else if (loop_mode == 2) fail()
            else total++
        } else fail()
    }

    # loop open/close tracking (indent-based; numeric form understood)
    if (loop_mode > 0) {
        if (substr(line, 1, length(loop_indent)) == loop_indent && substr(line, length(loop_indent) + 1) ~ /^end(\s|$)/) {
            if (loop_mode == 1) total += loop_binds * loop_iters
            loop_mode = 0; loop_binds = 0
            next
        }
        if (loop_mode == 1 && rest ~ /^(for|while|if|function|do)(\s|$)/) fail()
    } else if (rest ~ /^for[ \t]+[A-Za-z_][A-Za-z0-9_]*[ \t]*=[ \t]*-?[0-9]+[ \t]*,/ ) {
        # numeric loop: parse bounds after =
        after = substr(line, index(line, "=") + 1)
        # strip trailing do / comment
        sub(/[ \t]*do[ \t]*(--.*)?$/, "", after)
        sub(/[ \t]*--.*$/, "", after)
        nspan = split(after, parts, ",")
        if (nspan < 2 || nspan > 3) fail()
        for (i = 1; i <= nspan; i++) {
            gsub(/[ \t]/, "", parts[i])
            if (parts[i] !~ /^-?[0-9]+$/) fail()
        }
        lo = parts[1] + 0; hi = parts[2] + 0; step = (nspan == 3 ? parts[3] + 0 : 1)
        if (step == 0) fail()
        if ((hi - lo) * step < 0) loop_iters = 0
        else loop_iters = int((hi - lo) / step) + 1
        loop_mode = 1; loop_indent = ind; loop_binds = 0
    } else if (rest ~ /^for(\s|$)/ || rest ~ /^while(\s|$)/) {
        if (rest ~ /\<do\>/) { loop_mode = 2; loop_indent = ind }
    }
}
END { if (loop_mode > 0 || in_def) exit 42; print total }
' "$f" 2>/dev/null)" || { printf 'UNVERIFIED\n'; return 0; }
        [[ "$n" =~ ^[0-9]+$ ]] || { printf 'UNVERIFIED\n'; return 0; }
        total=$((total + n))
    done
    printf '%s\n' "$total"
}

write_deploy_manifest() {
    local state_dir="$TARGET_HOME/.local/state/kox"
    local dest="$state_dir/manifest"
    mkdir -p -- "$state_dir" || { warn "Could not create $state_dir for the deploy manifest."; return 0; }

    # Static expected count from the deployed source (never a session);
    # live count is informational only and influences no verdict.
    local binds binds_live="UNVERIFIED"
    binds="$(static_bind_count "$TARGET_HOME/.config/hypr")"
    if command -v hyprctl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
        local binds_out binds_n
        binds_out="$(hyprctl binds -j 2>/dev/null || true)"
        if [[ -n "$binds_out" ]]; then
            binds_n="$(printf '%s' "$binds_out" | jq length 2>/dev/null || true)"
            [[ "$binds_n" =~ ^[0-9]+$ ]] && binds_live="$binds_n"
        fi
    fi

    local deployed_head branch
    deployed_head="$(git -C "$REPO_DIR" rev-parse HEAD 2>/dev/null || printf 'unknown')"
    branch="$(git -C "$REPO_DIR" symbolic-ref --short -q HEAD 2>/dev/null || printf 'detached')"

    local tmp
    tmp="$(mktemp "$state_dir/.manifest.XXXXXX")" || { warn "Could not write deploy manifest temp file."; return 0; }
    if {
        printf 'bind_count=%s\n' "$binds"
        printf 'bind_count_live=%s\n' "$binds_live"
        printf 'deployed_head=%s\n' "$deployed_head"
        printf 'branch=%s\n' "$branch"
        printf 'deployed_at=%s\n' "$(date +%s)"
        # Post-v2: deployed palette hashes (informational provenance;
        # skip decisions always re-hash live content, never trust this).
        local _theme_file _theme_name _theme_hash
        for _theme_file in "$TARGET_HOME/.local/share/kox/themes/"*; do
            [[ -f "$_theme_file" && ! -L "$_theme_file" ]] || continue
            _theme_name="$(basename -- "$_theme_file")"
            _theme_name="${_theme_name%.*}"
            [[ "$_theme_name" =~ ^[A-Za-z0-9_-]+$ ]] || continue
            _theme_hash="$(sha256sum -- "$_theme_file" 2>/dev/null | awk '{print $1}')"
            [[ "$_theme_hash" =~ ^[0-9a-f]{64}$ ]] || continue
            printf 'theme_%s_sha256=%s\n' "$_theme_name" "$_theme_hash"
        done
    } > "$tmp"; then
        chmod 644 "$tmp" 2>/dev/null || true
        mv -f -- "$tmp" "$dest" || { rm -f -- "$tmp"; warn "Could not install deploy manifest."; return 0; }
        ok "Deploy manifest written (bind_count=$binds)."
    else
        rm -f -- "$tmp"
        warn "Could not write deploy manifest."
    fi
    return 0
}

# -----------------------------------------------------------------------------
# Post-install report (v2 Phase 6a): splits live-verifiable checks from
# reboot-required ones and DELEGATES to tests/check.sh installer (X2 —
# no health row is reimplemented here). Report-only: the runner's exit
# code is printed, never adopted as the installer's verdict.
# -----------------------------------------------------------------------------
print_post_install_report() {
    step "Post-install report"
    info "Live-verifiable now (delegated to tests/check.sh installer):"
    if [[ -r "$REPO_DIR/tests/check.sh" ]]; then
        local report_out report_rc=0
        report_out="$(bash "$REPO_DIR/tests/check.sh" installer 2>&1)" || report_rc=$?
        printf '%s\n' "$report_out" | sed 's/^/  /'
        info "tests/check.sh installer exit=$report_rc (report-only; installer verdict unchanged)"
    else
        info "tests/check.sh not present in this repo; live verification deferred."
    fi
    info "Reboot-required: boot-time service enablement and any per-machine boot assets apply at next boot (see check output above)."
}

main() {
    local _arg _restore_next=0
    for _arg in "$@"; do
        if (( _restore_next )); then
            RESTORE_DIR="$_arg"
            _restore_next=0
            continue
        fi
        [[ "$_arg" == "--dry-run" ]] && DRY_RUN=1
        [[ "$_arg" == "--offline" ]] && OFFLINE=1
        [[ "$_arg" == "--restore" ]] && _restore_next=1
        [[ "$_arg" == "--restore-latest" ]] && RESTORE_LATEST=1
    done
    (( _restore_next )) && die "--restore requires a snapshot directory argument."
    [[ "${KOX_OFFLINE:-}" == "1" ]] && OFFLINE=1
    [[ "${KOX_INSTALL_DRY_RUN:-}" == "1" ]] && DRY_RUN=1
    detect_platform
    if [[ -n "$RESTORE_DIR" || "$RESTORE_LATEST" == "1" ]]; then
        print_banner
        refuse_root
        require_repo_cwd
        if [[ "$RESTORE_LATEST" == "1" ]]; then
            restore_latest_snapshot
        else
            restore_snapshot_dir "$RESTORE_DIR"
        fi
        return $?
    fi
    if (( DRY_RUN )); then
        local _porc=0
        for _arg in "$@"; do [[ "$_arg" == "--porcelain" ]] && _porc=1; done
        (( _porc )) || print_banner
        dry_run_main "$@"
        return $?
    fi
    print_banner
    preflight
    start_sudo_keepalive
    ask_user_name
    install_packages
    backup_existing_configs
    deploy_dotfiles
    deploy_wallpapers
    deploy_themes
    deploy_bar_styles
    make_scripts_executable
    migrate_legacy_kitty
    restore_user_choices
    configure_shell
    setup_services
    setup_groups
    install_system_files
    install_plymouth
    # Optional extras (I3 fixed order: gates -> availability -> packages ->
    # backup -> dotfiles -> services -> extras -> summary). Pika-only
    # acquisition paths live here; the Ndot lockscreen font is distro-neutral.
    if [[ "$DISTRO_FAMILY" == pika ]]; then
        install_quickshell_pika
        install_pika_adw_gtk3_fallback
        install_pika_nerd_font
    fi
    install_ndot_font
    verify_critical_services
    verify_deploy
    write_deploy_manifest
    write_install_manifest
    print_post_install_report
    print_install_summary
    print_final
}

# Allow the test suite to source the helpers without running the installer.
# Real runs are teed to the I2 timestamped log (exit code propagated via
# PIPESTATUS); dry-run and restore modes pass through unlogged/unwritten.
if [[ "${BASH_SOURCE[0]:-$0}" == "$0" ]]; then
    _install_passthrough=0
    for _install_arg in "$@"; do
        case "$_install_arg" in
            --dry-run|--restore|--restore-latest) _install_passthrough=1 ;;
        esac
    done
    [[ "${KOX_INSTALL_DRY_RUN:-}" == "1" ]] && _install_passthrough=1
    if (( _install_passthrough )); then
        main "$@"
    else
        setup_install_logging
        if [[ -n "${INSTALL_LOG_FILE:-}" ]]; then
            main "$@" 2>&1 | tee "$INSTALL_LOG_FILE"
            exit "${PIPESTATUS[0]}"
        else
            main "$@"
        fi
    fi
fi
