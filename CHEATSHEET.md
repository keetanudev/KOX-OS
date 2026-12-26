# K.OX — Cheatsheet & Keybinds

Every keybind in this sheet is registered in [`.config/hypr/bindings.lua`](.config/hypr/bindings.lua), except the rescue terminal, which comes from [`.config/hypr/hyprland.lua`](.config/hypr/hyprland.lua). The modifier key is **SUPER** (the Windows/Super key). Some entries appear twice on purpose: two keys, same action.

## 🚀 Essential Keybinds

| Key | Action |
| --- | --- |
| `SUPER + Return` | Open the terminal (`kox-terminal`) |
| `SUPER + SHIFT + Return` / `SUPER + SHIFT + B` | Open the browser |
| `SUPER + SHIFT + ALT + B` | Open a private browser window |
| `SUPER + SHIFT + F` | Open the file manager at `$HOME` |
| `SUPER + SHIFT + ALT + F` | Open the file manager in the terminal's working directory |
| `SUPER + SHIFT + N` | Open the editor (`editor` default, micro) in the terminal |
| `SUPER + CTRL + T` | Open `btop` in the terminal |
| `SUPER + Space` / `SUPER + D` | Open the launcher (fuzzel) |
| `SUPER + Escape` | Power menu: lock, suspend, reboot, power off, log out |
| `SUPER + K` | Open the full keybind reference in a pager |
| `SUPER + M` | Exit the Hyprland session |
| `SUPER + SHIFT + ESCAPE` | Rescue terminal — only exists while the config is broken |

## 🪟 Window Management

| Key | Action |
| --- | --- |
| `SUPER + W` / `SUPER + Q` | Close the focused window |
| `CTRL + ALT + Delete` | Close all windows |
| `SUPER + T` | Toggle floating |
| `SUPER + F` | Toggle fullscreen |
| `SUPER + ALT + F` | Toggle maximized |
| `SUPER + J` | Toggle split (dwindle layout) |
| `SUPER + P` | Toggle pseudo-tiling |
| `SUPER + O` | Toggle pin |
| `SUPER + ← / → / ↑ / ↓` | Focus the window in that direction |
| `SUPER + SHIFT + ← / → / ↑ / ↓` | Swap the focused window in that direction |
| `ALT + Tab` / `ALT + SHIFT + Tab` | Cycle windows forward / backward |
| `SUPER + G` | Toggle window group |
| `SUPER + ALT + G` | Move the window out of its group |
| `SUPER + ALT + Tab` / `SUPER + ALT + SHIFT + Tab` | Next / previous window in the group |
| `SUPER + Left-drag` | Move a window |
| `SUPER + Right-drag` | Resize a window |

> Grouping and `Alt+Tab` cycling register only when the Hyprland build exposes the matching Lua API; otherwise they are skipped cleanly.

## 🖥️ Workspaces

| Key | Action |
| --- | --- |
| `SUPER + 1 … 0` | Switch to workspace 1–10 (`0` = workspace 10) |
| `SUPER + SHIFT + 1 … 0` | Move the focused window to that workspace and follow it |
| `SUPER + SHIFT + ALT + 1 … 0` | Move the window there silently (stay on the current workspace) |
| `SUPER + Tab` / `SUPER + SHIFT + Tab` | Next / previous workspace |
| `SUPER + CTRL + Tab` | Go back to the previously used workspace |
| `SUPER + S` / `SUPER + Backtick` | Toggle the scratchpad |
| `SUPER + ALT + S` / `SUPER + SHIFT + Backtick` | Move the window to the scratchpad |
| `SUPER + Scroll down` / `SUPER + Scroll up` | Next / previous workspace |

## 🎛️ System & Media

| Key | Action |
| --- | --- |
| `Volume Up` / `Volume Down` | Volume ±5% |
| `ALT + Volume Up` / `ALT + Volume Down` | Volume ±1% |
| `Volume Mute` / `SHIFT + Volume Mute` | Mute or unmute the output |
| `Mic Mute` | Mute or unmute the microphone |
| `Brightness Up` / `Brightness Down` | Brightness ±5% |
| `ALT + Brightness Up` / `ALT + Brightness Down` | Brightness ±1% |
| `SHIFT + Brightness Up` / `SHIFT + Brightness Down` | Brightness 100% / 1% |
| `Media Next` / `Media Previous` / `Media Play/Pause` | Control the active player |
| `SUPER + ,` | Dismiss the last notification |
| `SUPER + SHIFT + ,` | Dismiss all notifications |
| `SUPER + CTRL + ,` | Toggle do-not-disturb |
| `SUPER + SHIFT + Space` | Toggle the Waybar |
| `SUPER + CTRL + Space` / `SUPER + SHIFT + W` | Wallpaper picker |
| `SUPER + CTRL + SHIFT + Space` / `SUPER + SHIFT + T` | Theme picker |
| `SUPER + CTRL + SHIFT + C` | Cursor picker |
| `SUPER + CTRL + SHIFT + B` | Bar-style picker |
| `SUPER + CTRL + L` | Lock the session |
| `SUPER + CTRL + Z` | Zoom in |
| `SUPER + CTRL + ALT + Z` | Reset zoom |

### 📋 Clipboard & Capture

| Key | Action |
| --- | --- |
| `SUPER + V` / `SUPER + CTRL + V` | Open clipboard history |
| `SUPER + C` / `SUPER + X` / `SUPER + SHIFT + V` | Copy / cut / paste |
| `Print` | Fullscreen screenshot |
| `SUPER + CTRL + C` | Region screenshot |
| `ALT + Print` | Toggle screen recording (`cachy-screenrecord`) |
| `SUPER + SHIFT + R` | Toggle fullscreen screen recording (`kox-record`) — press again to stop |
| `SUPER + SHIFT + ALT + R` | Toggle region screen recording (`kox-record --region`, pick with slurp) |
| `SUPER + Print` | Colour picker (copies the hex value) |

## 💻 The `kox` CLI

Run `kox help` for the short built-in version. `k-ox` is a symlink alias for `kox`.

| Command | Description |
| --- | --- |
| `kox update` | Update packages, pull the branch matching your distro and redeploy the dotfiles |
| `kox theme` | Open the visual theme picker |
| `kox theme <name>` | Apply a theme directly (`blue`, `pink`, or a named rice theme) |
| `kox wallpaper` | Open the visual wallpaper picker (Hyprpaper) |
| `kox wallpaper --restore` | Re-apply the saved wallpaper |
| `kox bar` | Pick a bar style (minimal / dense / floating / accent-line / full); `--restore` re-renders the saved one |
| `kox cursor` | Open the visual cursor theme picker |
| `kox scale <9-20>` | Set the UI type scale (`current`, `reset` and `apply` also work) |
| `kox default <role> <app>` | Set the default `browser`, `terminal`, `fileManager` or `editor` |
| `kox lock` | Lock the session (Quickshell + PAM) |
| `kox clipboard` | Open clipboard history (cliphist + fuzzel) |
| `kox record` | Toggle a fullscreen `wf-recorder` recording (saved to `~/Videos/Recordings/`); press again to stop |
| `kox record --region` | Toggle a region recording (pick the area with slurp) |
| `kox suspend` | Lock, then suspend (systemd or OpenRC aware) |
| `kox idle` | Show the current dim / lock / suspend timeouts |
| `kox idle <dim\|lock\|suspend> <minutes>` | Change one idle timeout (1–1440 minutes) |
| `kox doctor` | Check PipeWire, Bluetooth, Waybar and privileges |
| `kox help` | Show the command reference |

## 🔄 Daily Workflow

- **Update:** run `kox update`. It needs a clean worktree; it updates packages, pulls the branch for your distro (`main` on Artix, `arch-port` on Arch/CachyOS) and redeploys the dotfiles.
- **Change the look:** `kox theme` (or `SUPER + CTRL + SHIFT + Space`) for colours and wallpaper, `kox wallpaper` for just the wallpaper, `kox cursor` for the pointer, `kox bar` for the bar layout.
- **Scale the UI:** `kox scale 12` (range 9–20); `kox scale reset` returns to the reference look.
- **Lock or leave:** `SUPER + CTRL + L` or `kox lock`; `kox suspend` locks first and then suspends.
- **Use the clipboard:** `SUPER + V` opens the history, or run `kox clipboard`.
- **Pick your apps:** `kox default browser firefox`, `kox default terminal kitty`, `kox default editor micro`.
- **Tune idle behaviour:** `kox idle` to inspect, `kox idle lock 5` to lock after 5 minutes.
- **Check the desktop:** `kox doctor` reports PipeWire, Bluetooth, Waybar and sudo/doas in one pass.
