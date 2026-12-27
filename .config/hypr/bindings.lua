-- bindings.lua: Omarchy Quattro-inspired keyboard workflow on CachyOS.
-- Reference: omacom/omarchy branch quattro, manual/07-hotkeys.md +
-- default/hypr/bindings/{applications,tiling,clipboard,media,utilities}.lua
-- Rule: Omarchy-specific commands (omarchy-*, omarchy-shell, walkers/menus)
-- are substituted with stock Linux equivalents or omitted (see
-- ~/OMARCHY_HOTKEY_MAPPING.md). pcall-guarded binds skip cleanly if a Lua
-- DSP API is absent in this Hyprland build instead of breaking the config.

local mainMod = "SUPER"
-- home is resolved at runtime so this config is portable across users/machines
local home = os.getenv("HOME") or "/root"
local defaults = {}
do
  local ok, value = pcall(dofile, home .. "/.config/hypr/defaults.lua")
  if ok and type(value) == "table" then defaults = value end
end
local function app(name, fallback)
  local value = defaults[name]
  if type(value) == "string" and value:match("^[%w._+-]+$") then return value end
  return fallback
end
local terminal = home .. "/.local/bin/kox-terminal"
local editor = app("editor", "micro")
local fileManager = app("fileManager", "nautilus")

-- Exposed to hyprland.lua's emergency-mode guard. Zero means the normal
-- keymap did not register, so the rescue bind must stay active.
KOX_BINDINGS_REGISTERED = 0

local function safe_bind(keys, action, opts)
  local ok, err = pcall(hl.bind, keys, action, opts)
  if ok then
    KOX_BINDINGS_REGISTERED = KOX_BINDINGS_REGISTERED + 1
  else
    print("[bindings] skipped '" .. keys .. "': " .. tostring(err))
  end
end

------------------
---- APP LAUNCH ---
------------------
-- Omarchy: Super+Return terminal / Super+Shift+Return browser (exact function)
safe_bind(mainMod .. " + Return", hl.dsp.exec_cmd(terminal))
safe_bind(mainMod .. " + SHIFT + Return", hl.dsp.exec_cmd("kox-browser https://"))
safe_bind(mainMod .. " + SHIFT + B", hl.dsp.exec_cmd("kox-browser https://"))
safe_bind(mainMod .. " + SHIFT + ALT + B", hl.dsp.exec_cmd("kox-browser --private https://"))
-- Omarchy: Super+Shift+F files / Super+Shift+Alt+F files-in-term-cwd (exact)
safe_bind(mainMod .. " + SHIFT + F", hl.dsp.exec_cmd("xdg-open \"$HOME\""))
safe_bind(mainMod .. " + SHIFT + ALT + F", hl.dsp.exec_cmd("cachy-nautilus-cwd"))
-- Approx: editor (micro) / activity (btop) replace Neovim/Omarchy panels
safe_bind(mainMod .. " + SHIFT + N", hl.dsp.exec_cmd(terminal .. " -e " .. editor))
safe_bind(mainMod .. " + CTRL + T", hl.dsp.exec_cmd(terminal .. " -e btop"))

------------------
---- MENUS --------
------------------
-- Approx: fuzzel replaces the Omarchy menu; powermenu script replaces system menu
safe_bind(mainMod .. " + Space", hl.dsp.exec_cmd(home .. "/.local/bin/kox-menu root"))
safe_bind(mainMod .. " + Escape", hl.dsp.exec_cmd("cachy-powermenu"))
-- Approx: keybinding reference opens in the terminal (Super+K in Omarchy)
safe_bind(mainMod .. " + K", hl.dsp.exec_cmd(terminal .. " -e less " .. home .. "/OMARCHY_HOTKEY_MAPPING.md"))

------------------
---- WINDOWS ------
------------------
safe_bind(mainMod .. " + W", hl.dsp.window.close())
safe_bind(mainMod .. " + Q", hl.dsp.window.close())
-- Close all windows: python+hyprctl replaces the omarchy helper script.
-- NOTE: Hyprland 0.56 uses Lua dispatch; legacy `dispatch closewindow` is rejected.
safe_bind("CTRL + ALT + Delete", hl.dsp.exec_cmd("cachy-close-all"))
safe_bind(mainMod .. " + T", hl.dsp.window.float({ action = "toggle" }))
safe_bind(mainMod .. " + F", hl.dsp.window.fullscreen({ mode = "fullscreen" }))
safe_bind(mainMod .. " + ALT + F", hl.dsp.window.fullscreen({ mode = "maximized" }))
safe_bind(mainMod .. " + J", hl.dsp.layout("togglesplit")) -- dwindle toggle, same as Omarchy
safe_bind(mainMod .. " + P", hl.dsp.window.pseudo())
-- Approx: pin toggle stands in for Omarchy's pop (float+pin) helper.
-- NOTE: Lua dispatch syntax (Hyprland 0.56 rejects legacy `dispatch pin`).
safe_bind(mainMod .. " + O", hl.dsp.exec_cmd("hyprctl dispatch 'hl.dsp.window.pin()'"))

-- Focus / swap with arrows
safe_bind(mainMod .. " + left", hl.dsp.focus({ direction = "left" }))
safe_bind(mainMod .. " + right", hl.dsp.focus({ direction = "right" }))
safe_bind(mainMod .. " + up", hl.dsp.focus({ direction = "up" }))
safe_bind(mainMod .. " + down", hl.dsp.focus({ direction = "down" }))
safe_bind(mainMod .. " + SHIFT + left", hl.dsp.window.swap({ direction = "l" }))
safe_bind(mainMod .. " + SHIFT + right", hl.dsp.window.swap({ direction = "r" }))
safe_bind(mainMod .. " + SHIFT + up", hl.dsp.window.swap({ direction = "u" }))
safe_bind(mainMod .. " + SHIFT + down", hl.dsp.window.swap({ direction = "d" }))

-- Workspaces 1-10, move-with-follow, move-silent (exact layout as Omarchy)
for i = 1, 10 do
  local key = i % 10
  safe_bind(mainMod .. " + " .. key, hl.dsp.focus({ workspace = i }))
  safe_bind(mainMod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = i }))
  safe_bind(mainMod .. " + SHIFT + ALT + " .. key, hl.dsp.window.move({ workspace = i, follow = false }))
end

-- Workspace cycling: next / previous / former (exact)
safe_bind(mainMod .. " + Tab", hl.dsp.focus({ workspace = "e+1" }))
safe_bind(mainMod .. " + SHIFT + Tab", hl.dsp.focus({ workspace = "e-1" }))
safe_bind(mainMod .. " + CTRL + Tab", hl.dsp.focus({ workspace = "previous" }))

-- Scratchpad (exact)
safe_bind(mainMod .. " + S", hl.dsp.workspace.toggle_special("scratchpad"))
safe_bind(mainMod .. " + grave", hl.dsp.workspace.toggle_special("scratchpad"))
safe_bind(mainMod .. " + ALT + S", hl.dsp.window.move({ workspace = "special:scratchpad", follow = false }))
safe_bind(mainMod .. " + SHIFT + grave", hl.dsp.window.move({ workspace = "special:scratchpad", follow = false }))

-- Alt+Tab window cycling on workspace (approx of Omarchy's cycle+raise)
if hl.dsp.window.cycle_next then
  safe_bind("ALT + Tab", hl.dsp.window.cycle_next())
  safe_bind("ALT + SHIFT + Tab", hl.dsp.window.cycle_next({ next = false }))
end

-- Mouse window management + workspace scroll (exact)
safe_bind(mainMod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }))
safe_bind(mainMod .. " + mouse_up", hl.dsp.focus({ workspace = "e-1" }))
safe_bind(mainMod .. " + mouse:272", hl.dsp.window.drag(), { mouse = true })
safe_bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Grouping (exact if the DSP group API exists in this build)
if hl.dsp.group then
  safe_bind(mainMod .. " + G", hl.dsp.group.toggle())
  safe_bind(mainMod .. " + ALT + G", hl.dsp.window.move({ out_of_group = true }))
  safe_bind(mainMod .. " + ALT + Tab", hl.dsp.group.next())
  safe_bind(mainMod .. " + ALT + SHIFT + Tab", hl.dsp.group.prev())
end

------------------
---- CLIPBOARD ----
------------------
-- Universal copy/cut/paste: same technique as Omarchy (synthetic key events
-- via send_key_state), guarded so a missing API only skips these three binds.
if hl.dsp.send_key_state and hl.dispatch and hl.timer then
  local function send_once(mods, key)
    return function()
      hl.dispatch(hl.dsp.send_key_state({ mods = mods, key = key, state = "down" }))
      hl.timer(function()
        hl.dispatch(hl.dsp.send_key_state({ mods = mods, key = key, state = "up" }))
      end, { timeout = 50, type = "oneshot" })
    end
  end
  safe_bind(mainMod .. " + C", send_once("CTRL", "C"))
  -- Super+V opens the KOX clipboard history; plain paste moves to
  -- Super+Shift+V so the picker does not steal the paste shortcut.
  safe_bind(mainMod .. " + SHIFT + V", send_once("CTRL", "V"))
  safe_bind(mainMod .. " + X", send_once("CTRL", "X"))
end
-- Clipboard history picker (cliphist + fuzzel), Super+V and Super+Ctrl+V.
-- Absolute path via $HOME: the compositor's PATH is not guaranteed to carry
-- ~/.local/bin, and a bind that silently fails is worse than no bind. The
-- picker script is called directly instead of through the kox CLI, so the
-- bind has exactly one process between it and fuzzel.
local clipboard_picker = home .. "/.local/bin/kox-pickers/kox-clipboard"
safe_bind(mainMod .. " + V", hl.dsp.exec_cmd(clipboard_picker))
safe_bind(mainMod .. " + CTRL + V", hl.dsp.exec_cmd(clipboard_picker))

------------------
---- CAPTURE ------
------------------
-- Approx: grim+slurp replaces omarchy-capture; Print=fullscreen,
-- Super+Ctrl+C=region (for keyboards without Print), Alt+Print=record toggle
safe_bind("Print", hl.dsp.exec_cmd("cachy-screenshot fullscreen"))
safe_bind(mainMod .. " + CTRL + C", hl.dsp.exec_cmd("cachy-screenshot region"))
safe_bind("ALT + Print", hl.dsp.exec_cmd("cachy-screenrecord"))
-- kox-record: wf-recorder toggle (see ARCHITECTURE.md §5.9). Pressing either
-- bind again stops the recording; --region picks the area with slurp first.
safe_bind(mainMod .. " + SHIFT + R", hl.dsp.exec_cmd("kox-record"))
safe_bind(mainMod .. " + SHIFT + ALT + R", hl.dsp.exec_cmd("kox-record --region"))
safe_bind(mainMod .. " + Print", hl.dsp.exec_cmd("hyprpicker -a"))

------------------
---- AUDIO/MEDIA --
------------------
-- Native wpctl/playerctl/brightnessctl replace omarchy-* scripts (same effect)
-- NOTE (2026-09-22): Evision RGB Keyboard (USB 320f:505b) sends BOGUS HID
-- consumer reports alongside normal key reports: physical "p" also emits
-- XF86AudioLowerVolume, physical "\" also emits XF86AudioRaiseVolume, and
-- physical "]" also emits XF86AudioPause/Play. Kernel hid-evision only
-- filters 320f:5041, so this 505b unit uses hid-generic with no filtering
-- (verified via /sys/bus/hid/devices/0003:320F:505B.* -> hid-generic).
-- 2026-09-23 update: volume knob NEEDS Raise/LowerVolume, but ghost p/\ share
-- the identical scancode+keycode (c00ea/VOLUMEDOWN, c00e9/VOLUMEUP on event5),
-- so hwdb cannot separate them. Fix: route through cachy-vol, which drops
-- the action only when cachy-kb-watch saw the matching event4 letter within
-- 0.25s (ghost), and passes knob turns through. Same for play-pause via
-- cachy-media (ghost "]"). Wrappers fail open (knob works) if the watcher
-- has no state yet (e.g. before `input` group re-login).
safe_bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("cachy-vol up"), { locked = true, repeating = true })
safe_bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("cachy-vol down"), { locked = true, repeating = true })
safe_bind("XF86AudioMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"), { locked = true, repeating = true })
safe_bind("XF86AudioMicMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"), { locked = true, repeating = true })
safe_bind("XF86MonBrightnessUp", hl.dsp.exec_cmd("brightnessctl -e4 -n2 set 5%+"), { locked = true, repeating = true })
safe_bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("brightnessctl -e4 -n2 set 5%-"), { locked = true, repeating = true })
-- Omarchy precise/shortcut variants: Alt=1% steps, Shift=min/max
safe_bind("ALT + XF86AudioRaiseVolume", hl.dsp.exec_cmd("cachy-vol up1"), { locked = true, repeating = true })
safe_bind("ALT + XF86AudioLowerVolume", hl.dsp.exec_cmd("cachy-vol down1"), { locked = true, repeating = true })
safe_bind("ALT + XF86MonBrightnessUp", hl.dsp.exec_cmd("brightnessctl -e4 -n2 set 1%+"), { locked = true, repeating = true })
safe_bind("ALT + XF86MonBrightnessDown", hl.dsp.exec_cmd("brightnessctl -e4 -n2 set 1%-"), { locked = true, repeating = true })
safe_bind("SHIFT + XF86MonBrightnessUp", hl.dsp.exec_cmd("brightnessctl -e4 -n2 set 100%"), { locked = true, repeating = true })
safe_bind("SHIFT + XF86MonBrightnessDown", hl.dsp.exec_cmd("brightnessctl -e4 -n2 set 1"), { locked = true, repeating = true })
safe_bind("XF86AudioNext", hl.dsp.exec_cmd("cachy-media next"), { locked = true })
safe_bind("XF86AudioPause", hl.dsp.exec_cmd("cachy-media play-pause"), { locked = true })
safe_bind("XF86AudioPlay", hl.dsp.exec_cmd("cachy-media play-pause"), { locked = true })
safe_bind("XF86AudioPrev", hl.dsp.exec_cmd("cachy-media previous"), { locked = true })
safe_bind("SHIFT + XF86AudioMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"), { locked = true })

------------------
---- TOGGLES ------
------------------
-- Approx: mako modes replace the Omarchy notification-silencing toggle
safe_bind(mainMod .. " + comma", hl.dsp.exec_cmd("makoctl dismiss -a last"), { description = "Dismiss notification" })
safe_bind(mainMod .. " + SHIFT + comma", hl.dsp.exec_cmd("makoctl dismiss -a"))
safe_bind(mainMod .. " + CTRL + comma", hl.dsp.exec_cmd("makoctl mode -t do-not-disturb"))
-- Approx: SIGUSR1 toggles waybar (Omarchy toggles its own bar the same way)
safe_bind(mainMod .. " + SHIFT + Space", hl.dsp.exec_cmd("sh -c 'pgrep -x waybar >/dev/null && pkill -USR1 waybar || waybar'"))
-- Omarchy-style pickers: wallpaper (Super+Ctrl+Space) and theme (Super+Ctrl+Shift+Space).
-- 2026-11-15: repointed to the kox-pickers family. The old cachy-* pickers
-- cannot run on this machine: their previews needed ImageMagick (absent) and
-- their coverflow.qml (never installed here) needed qt6-5compat, so they
-- always degraded to fuzzel with "Preview failed" spam.
safe_bind(mainMod .. " + CTRL + Space", hl.dsp.exec_cmd("kox wallpaper"))
safe_bind(mainMod .. " + CTRL + SHIFT + Space", hl.dsp.exec_cmd("kox theme"))
-- Cursor selector (extra beyond Omarchy parity): kox-cursor (visual
-- coverflow picker with per-theme Xcursor preview cards + live preview;
-- fuzzel fallback. The old cachy-cursor could not run here — its
-- ImageMagick previews are impossible on this machine).
safe_bind(mainMod .. " + CTRL + SHIFT + C", hl.dsp.exec_cmd("kox cursor"))
-- Bar style selector (extra beyond Omarchy parity): switches the Waybar
-- layout/look; styles live in ~/.local/share/kox/bar-styles (stub for now).
safe_bind(mainMod .. " + CTRL + SHIFT + B", hl.dsp.exec_cmd("kox bar"))
-- Lock the session with the KOX lockscreen (quickshell): WlSessionLock +
-- PAM clock/password UI in ~/.config/quickshell/lock.qml, spawned on
-- demand by kox-lock (no resident daemon). kox-lock falls back to the
-- rice's stock hyprlock (~/.config/hypr/hyprlock.conf) if quickshell is
-- missing or fails to start.
-- Wired 2026-11-12; previous bind was `cachy-lock` (Ryoku orbital, whose
-- bundle no longer exists), before that plain `hyprlock`.
safe_bind(mainMod .. " + CTRL + L", hl.dsp.exec_cmd("kox-lock"))
-- kox-sudo warm timestamp (v2.1 Phase 2): Ctrl+S opens the duration
-- picker; Ctrl+Shift+S re-locks immediately. Absolute paths via $HOME,
-- same cold-boot PATH rationale as the clipboard picker above.
local sudo_tool = home .. "/.local/bin/kox-sudo"
safe_bind(mainMod .. " + CTRL + S", hl.dsp.exec_cmd(sudo_tool .. " picker"))
safe_bind(mainMod .. " + CTRL + SHIFT + S", hl.dsp.exec_cmd(sudo_tool .. " disarm"))
-- kox-caffeine stay-awake toggle (v2.1 Phase 3, D4).
safe_bind(mainMod .. " + CTRL + I", hl.dsp.exec_cmd(home .. "/.local/bin/kox-caffeine toggle"))
-- App launcher on Alt+Space (swapped with the KOX menu chord, human ruling).
safe_bind(mainMod .. " + ALT + Space", hl.dsp.exec_cmd("cachy-launcher"))
-- Zoom in/out (same idea as Omarchy cursor zoom)
if hl.get_config then
  safe_bind(mainMod .. " + CTRL + Z", function()
    local zoom = hl.get_config("cursor.zoom_factor") or 1
    hl.config({ cursor = { zoom_factor = zoom + 1 } })
  end)
  safe_bind(mainMod .. " + CTRL + ALT + Z", function()
    hl.config({ cursor = { zoom_factor = 1 } })
  end)
end

------------------
---- KOX EXTRAS --
------------------
-- K.OX additions beyond the rice set (non-conflicting):
--   Super+D: second launcher bind (cachy-launcher is `exec fuzzel`)
safe_bind(mainMod .. " + D", hl.dsp.exec_cmd("cachy-launcher"))
--   Super+Shift+T / Super+Shift+W: KOX visual pickers (theme / wallpaper)
--   via the new kox-pickers family (Quickshell coverflow + fuzzel fallback)
safe_bind(mainMod .. " + SHIFT + T", hl.dsp.exec_cmd("kox theme"))
safe_bind(mainMod .. " + SHIFT + W", hl.dsp.exec_cmd("kox wallpaper"))
--   Super+M: exit the compositor
safe_bind(mainMod .. " + M", hl.dsp.exit())
