#
# ~/.bash_profile
#

[[ -f ~/.bashrc ]] && . ~/.bashrc

# Added by Antigravity CLI installer (portable: $HOME, not a machine path)
case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) export PATH="$HOME/.local/bin:$PATH" ;;
esac

# >>> KOX OS autologin >>>
# KOX OS - start the Wayland session automatically at login.
# Fires only when: it is a real login on tty1 ($(tty) is /dev/tty1, so
# terminal emulators and SSH can never trigger this), no Wayland/X display
# is already set, Hyprland is installed, and KOX_NO_SESSION is unset
# (export KOX_NO_SESSION=1 for a plain console login on tty1).
# A fresh TTY login carries almost no session environment. Export it before
# the compositor starts, or portals, D-Bus activation and Firefox come up
# without a runtime directory or a Wayland session type (black screen /
# apps that never appear).
# exec replaces the login shell: quitting Hyprland drops back to the TTY
# login prompt, and tty2..6 always remain plain consoles.
if [[ "$(tty)" == "/dev/tty1" ]] \
   && [[ -z "$WAYLAND_DISPLAY" && -z "$DISPLAY" ]] \
   && [[ -z "$KOX_NO_SESSION" ]] \
   && command -v start-hyprland >/dev/null 2>&1
then
    # KOX user scripts (kox-waybar-autostart, kox-session-env, kox-scale, ...)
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

    # KOX OS: launch via the proper watchdog launcher (no boot warning).
    exec start-hyprland
fi
# <<< KOX OS autologin <<<
