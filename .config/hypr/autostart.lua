-- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- --
-- K.OX — Autostart                         --
-- Runs once per Hyprland session             --
-- -- -- -- -- -- -- -- -- -- -- -- -- -- -- -- --

hl.on("hyprland.start", function()
    -- Resolve KOX's own one-shot launchers by absolute path. A cold TTY boot
    -- can reach this hook before ~/.local/bin is on PATH (the installer adds
    -- it to ~/.bash_profile, but the session must not depend on that order).
    local home = os.getenv("HOME") or ""
    local function kox(name)
        if home == "" then
            return name
        end
        return home .. "/.local/bin/" .. name
    end

    -- Status bar FIRST: a barless boot is the most visible defect a
    -- session can have. kox-waybar-autostart waits for the Wayland socket
    -- (100 ms poll, max ~5 s), resolves the waybar binary to an absolute
    -- path, and is spawn-first with instant bounded respawn (its milestone
    -- log lands in /tmp/kox-waybar.log). kox-scale apply below handles a
    -- bar that is already running.
    hl.exec_cmd(kox("kox-waybar-autostart"))

    -- Publish session env to D-Bus activation and, on systemd hosts, to the
    -- user manager (OpenRC has no systemd import; the wrapper detects it).
    -- This is the only place the portal/bus environment is published and it
    -- is spawned before mako and kox-panel-autostart, so every D-Bus consumer
    -- started below sees the session. On Arch this is
    -- `dbus-update-activation-environment --systemd --all`; on OpenRC the
    -- plain `--all` form.
    hl.exec_cmd(kox("kox-session-env"))

    -- UI scale: re-apply the stored state once per session. Consumer
    -- configs persist on disk, so on a normal boot this is a byte-level
    -- no-op (~100 ms); it exists so drift (engine curve changes, manual
    -- edits) self-heals at every boot instead of showing as a stale UI.
    -- KOX_SCALE_BOOT=1 tags the run so its verdict is written to the
    -- per-boot log ($XDG_RUNTIME_DIR/kox-scale-boot.log).
    hl.exec_cmd("KOX_SCALE_BOOT=1 " .. kox("kox-scale") .. " apply")
    hl.exec_cmd(kox("kox-pickers/kox-cursor") .. " --restore")

    -- Bluetooth widget daemon: polls BT state, writes one JSON state file
    -- and signals waybar so both BT widgets re-render in lockstep (keeps
    -- the clock notch perfectly still across connect/disconnect).
    hl.exec_cmd(kox("kox-bt-watcher"))

    -- Audio: pipewire-pulse (PulseAudio compatibility socket). Under OpenRC
    -- pipewire + wireplumber are user services; under systemd the packaged
    -- sockets are started here when needed. The wrapper is idempotent and
    -- waits for the pipewire core socket before falling back.
    hl.exec_cmd(kox("kox-pulse-autostart"))

    -- Panel daemon: bar-anchored dropdowns for wifi / bluetooth / battery
    -- (the wrapper waits for the Wayland socket, then execs kox-panel --daemon)
    hl.exec_cmd(kox("kox-panel-autostart"))

    -- Volume OSD: minimal thin white bar just below the bar on every
    -- default-sink change (knob, cachy-vol keys, panel slider). Event-driven
    -- via one pactl subscribe stream, frame-synced ease, hides ~1.6s after
    -- the last change.
    hl.exec_cmd(kox("kox-osd"))

    -- Notification daemon: socket-gated wrapper (same cold-boot reason as
    -- the bar). It waits for the Wayland socket, resolves mako to an absolute
    -- path, and refuses to start a second instance.
    hl.exec_cmd(kox("kox-mako-autostart"))

    -- Removable drives: automount, no tray, no notifications
    hl.exec_cmd("udiskie --automount --no-notify --no-tray")

    -- Polkit authentication agent: required for password prompts from
    -- udisks (unlocking LUKS drives), NetworkManager, systemd, etc.
    -- Phase 10 H2: on Pika/Debian the agent is hyprpolkitagent (sid
    -- 0.2.0-1, /usr/libexec/hyprpolkitagent; policykit-1-gnome is not in
    -- official sid). This exec_cmd swap is the minimal diff -- the package
    -- also ships a systemd user service + dbus activation, unused here.
    hl.exec_cmd("/usr/libexec/hyprpolkitagent")

    -- Wallpaper daemon
    hl.exec_cmd("hyprpaper")

    -- Clipboard history: watch the Wayland clipboard and store every change
    -- in cliphist. Two watchers are needed because wl-paste --watch follows
    -- a single MIME type; the picker (kox clipboard) restores an entry with
    -- `cliphist decode`.
    hl.exec_cmd("wl-paste --type text --watch cliphist store &")
    hl.exec_cmd("wl-paste --type image --watch cliphist store &")

    -- Idle management: dim after 2 min, lock after 5 min, suspend after
    -- 15 min. The rules live in ~/.config/hypr/hypridle.conf; the suspend
    -- action goes through kox-suspend, which picks the command for the
    -- running init system (systemd vs OpenRC).
    hl.exec_cmd("hypridle")
end)
