# Pika package names verified against Debian Sid (Phase 10 H3)

Every core and optional Debian binary name in `packages/pika.map` was
checked for existence in Debian **sid** on 2027-01-01 (H1 rows on
2027-01-02 per the hardware-failure report) via the Madison text API at
`qa.debian.org/madison.php?package=<name>&text=on` (network read; nothing
installed). Versions below are the preferred sid line (amd64, else `all`,
else first sid line). `verified-same` means the Debian name is identical
to the Arch name and was confirmed to exist in sid.

Key corrections from this sweep and the hardware failure:

- `xorg-xwayland` -> `xwayland` 2:26.1.0-1 (H1)
- `mako` -> `mako-notifier` 1.11.0-2 (H1)
- `polkit-gnome` -> `hyprpolkitagent` 0.2.0-1 (H1; `policykit-1-gnome` removed from sid amd64)
- `libgtk-3-0` -> `libgtk-3-0t64` 3.24.52-3 (H3; old name only in bullseye/bookworm)
- `adw-gtk3-theme` / `adw-gtk-theme` / `materia-gtk-theme`: absent from sid; do not reintroduce.
  ADW acquisition is tarball-first (`adw-gtk3v*.tar.xz` release asset, SHA-256 checked
  when published), then a Meson source build — never a source-only clone copy (I10).
- Cross-check on the mounted PikaOS 4 drive dpkg DB (read-only): `libgtk-3-0t64`
  3.24.52-2+pika1 is the installed GTK3 runtime name — same t64 naming.

| Debian package | Sid version | Arch package(s) | Date | Source | Notes |
|---|---|---|---|---|---|
| `adw-gtk3-theme` | `ABSENT in sid (Madison empty)` | adw-gtk-theme | 2027-01-01 | [https://qa.debian.org/madison.php?package=adw-gtk3-theme&text=on](https://qa.debian.org/madison.php?package=adw-gtk3-theme&text=on) | not in sid either tier; H3 reclassified skip - I10 acquisition tarball-first then source-build fallback |
| `blueman` | `2.4.4-1+b1` | blueman | 2027-01-01 | [https://qa.debian.org/madison.php?package=blueman&text=on](https://qa.debian.org/madison.php?package=blueman&text=on) | verified-same; tier=core |
| `bluez` | `5.88-1+b1` | bluez, bluez-utils | 2027-01-01 | [https://qa.debian.org/madison.php?package=bluez&text=on](https://qa.debian.org/madison.php?package=bluez&text=on) | verified-same; tier=core |
| `brightnessctl` | `0.5.1-3.1` | brightnessctl | 2027-01-01 | [https://qa.debian.org/madison.php?package=brightnessctl&text=on](https://qa.debian.org/madison.php?package=brightnessctl&text=on) | verified-same; tier=core |
| `btop` | `1.4.8-1` | btop | 2027-01-01 | [https://qa.debian.org/madison.php?package=btop&text=on](https://qa.debian.org/madison.php?package=btop&text=on) | tier=optional |
| `cliphist` | `0.5.0-1+b12` | cliphist | 2027-01-01 | [https://qa.debian.org/madison.php?package=cliphist&text=on](https://qa.debian.org/madison.php?package=cliphist&text=on) | tier=optional |
| `curl` | `8.24.0-1+b1` | curl | 2027-01-01 | [https://qa.debian.org/madison.php?package=curl&text=on](https://qa.debian.org/madison.php?package=curl&text=on) | tier=optional |
| `dbus` | `1.16.6-2` | dbus | 2027-01-01 | [https://qa.debian.org/madison.php?package=dbus&text=on](https://qa.debian.org/madison.php?package=dbus&text=on) | verified-same; tier=core |
| `dconf-cli` | `51.0-2` | dconf | 2027-01-01 | [https://qa.debian.org/madison.php?package=dconf-cli&text=on](https://qa.debian.org/madison.php?package=dconf-cli&text=on) | tier=core |
| `dconf-service` | `51.0-2` | dconf | 2027-01-01 | [https://qa.debian.org/madison.php?package=dconf-service&text=on](https://qa.debian.org/madison.php?package=dconf-service&text=on) | tier=core |
| `fastfetch` | `2.71.0+dfsg-1` | fastfetch | 2027-01-01 | [https://qa.debian.org/madison.php?package=fastfetch&text=on](https://qa.debian.org/madison.php?package=fastfetch&text=on) | tier=optional |
| `ffmpeg` | `7:9.1-3+b1` | ffmpeg | 2027-01-01 | [https://qa.debian.org/madison.php?package=ffmpeg&text=on](https://qa.debian.org/madison.php?package=ffmpeg&text=on) | verified-same; tier=core |
| `firefox` | `162.0.2-1` | firefox | 2027-01-01 | [https://qa.debian.org/madison.php?package=firefox&text=on](https://qa.debian.org/madison.php?package=firefox&text=on) | tier=optional |
| `fonts-jetbrains-mono` | `2.304+ds-7` | ttf-jetbrains-mono-nerd | 2027-01-01 | [https://qa.debian.org/madison.php?package=fonts-jetbrains-mono&text=on](https://qa.debian.org/madison.php?package=fonts-jetbrains-mono&text=on) | tier=optional |
| `fonts-noto-color-emoji` | `2.051-1` | noto-fonts-emoji | 2027-01-01 | [https://qa.debian.org/madison.php?package=fonts-noto-color-emoji&text=on](https://qa.debian.org/madison.php?package=fonts-noto-color-emoji&text=on) | tier=optional |
| `fonts-noto-core` | `20201225-6` | noto-fonts | 2027-01-01 | [https://qa.debian.org/madison.php?package=fonts-noto-core&text=on](https://qa.debian.org/madison.php?package=fonts-noto-core&text=on) | tier=optional |
| `foot` | `1.29.0-1` | foot | 2027-01-01 | [https://qa.debian.org/madison.php?package=foot&text=on](https://qa.debian.org/madison.php?package=foot&text=on) | verified-same; tier=core |
| `fuzzel` | `1.15.0+ds-1` | fuzzel | 2027-01-01 | [https://qa.debian.org/madison.php?package=fuzzel&text=on](https://qa.debian.org/madison.php?package=fuzzel&text=on) | verified-same; tier=core |
| `gir1.2-gtk-3.0` | `3.24.52-3` | gtk3 | 2027-01-01 | [https://qa.debian.org/madison.php?package=gir1.2-gtk-3.0&text=on](https://qa.debian.org/madison.php?package=gir1.2-gtk-3.0&text=on) | tier=core |
| `gir1.2-gtklayershell-0.1` | `0.10.1-1` | gtk-layer-shell | 2027-01-01 | [https://qa.debian.org/madison.php?package=gir1.2-gtklayershell-0.1&text=on](https://qa.debian.org/madison.php?package=gir1.2-gtklayershell-0.1&text=on) | tier=optional |
| `git` | `1:2.55.0-1` | git | 2027-01-01 | [https://qa.debian.org/madison.php?package=git&text=on](https://qa.debian.org/madison.php?package=git&text=on) | verified-same; tier=core |
| `grim` | `1.5.0+ds-1` | grim | 2027-01-01 | [https://qa.debian.org/madison.php?package=grim&text=on](https://qa.debian.org/madison.php?package=grim&text=on) | verified-same; tier=core |
| `hypridle` | `0.1.8-1+b1` | hypridle | 2027-01-01 | [https://qa.debian.org/madison.php?package=hypridle&text=on](https://qa.debian.org/madison.php?package=hypridle&text=on) | verified-same; tier=core |
| `hyprland` | `0.57.2+ds-1+b2` | hyprland | 2027-01-01 | [https://qa.debian.org/madison.php?package=hyprland&text=on](https://qa.debian.org/madison.php?package=hyprland&text=on) | verified-same; tier=core |
| `hyprlock` | `0.9.8-1` | hyprlock | 2027-01-01 | [https://qa.debian.org/madison.php?package=hyprlock&text=on](https://qa.debian.org/madison.php?package=hyprlock&text=on) | verified-same; tier=core |
| `hyprpaper` | `0.8.5-1+b1` | hyprpaper | 2027-01-01 | [https://qa.debian.org/madison.php?package=hyprpaper&text=on](https://qa.debian.org/madison.php?package=hyprpaper&text=on) | verified-same; tier=core |
| `hyprpicker` | `0.4.8-1` | hyprpicker | 2027-01-01 | [https://qa.debian.org/madison.php?package=hyprpicker&text=on](https://qa.debian.org/madison.php?package=hyprpicker&text=on) | tier=optional |
| `hyprpolkitagent` | `0.2.0-1+b1` | polkit-gnome | 2027-01-02 | [https://qa.debian.org/madison.php?package=hyprpolkitagent&text=on](https://qa.debian.org/madison.php?package=hyprpolkitagent&text=on) | H1 hardware fix; tier=core |
| `jq` | `1.8.2-2` | jq | 2027-01-01 | [https://qa.debian.org/madison.php?package=jq&text=on](https://qa.debian.org/madison.php?package=jq&text=on) | verified-same; tier=core |
| `libgtk-3-0t64` | `3.24.52-3` | gtk3 | 2027-01-01 | [https://qa.debian.org/madison.php?package=libgtk-3-0t64&text=on](https://qa.debian.org/madison.php?package=libgtk-3-0t64&text=on) | t64 rename; libgtk-3-0 only in bullseye/bookworm; tier=core |
| `libgtk-layer-shell0` | `0.10.1-1` | gtk-layer-shell | 2027-01-01 | [https://qa.debian.org/madison.php?package=libgtk-layer-shell0&text=on](https://qa.debian.org/madison.php?package=libgtk-layer-shell0&text=on) | tier=optional |
| `libnotify-bin` | `0.8.9-1` | libnotify | 2027-01-01 | [https://qa.debian.org/madison.php?package=libnotify-bin&text=on](https://qa.debian.org/madison.php?package=libnotify-bin&text=on) | tier=core |
| `libnotify4` | `0.8.9-1` | libnotify | 2027-01-01 | [https://qa.debian.org/madison.php?package=libnotify4&text=on](https://qa.debian.org/madison.php?package=libnotify4&text=on) | tier=core |
| `libpulse0` | `17.0+dfsg1-3+b2` | libpulse | 2027-01-01 | [https://qa.debian.org/madison.php?package=libpulse0&text=on](https://qa.debian.org/madison.php?package=libpulse0&text=on) | tier=core |
| `mako-notifier` | `1.11.0-2` | mako | 2027-01-02 | [https://qa.debian.org/madison.php?package=mako-notifier&text=on](https://qa.debian.org/madison.php?package=mako-notifier&text=on) | H1 hardware fix; tier=core |
| `micro` | `2.0.15-3` | micro | 2027-01-01 | [https://qa.debian.org/madison.php?package=micro&text=on](https://qa.debian.org/madison.php?package=micro&text=on) | tier=optional |
| `nautilus` | `51.0.1-3` | nautilus | 2027-01-01 | [https://qa.debian.org/madison.php?package=nautilus&text=on](https://qa.debian.org/madison.php?package=nautilus&text=on) | verified-same; tier=core |
| `network-manager` | `1.58.1-1+b1` | networkmanager | 2027-01-01 | [https://qa.debian.org/madison.php?package=network-manager&text=on](https://qa.debian.org/madison.php?package=network-manager&text=on) | tier=core |
| `papirus-icon-theme` | `20260801-1` | papirus-icon-theme | 2027-01-01 | [https://qa.debian.org/madison.php?package=papirus-icon-theme&text=on](https://qa.debian.org/madison.php?package=papirus-icon-theme&text=on) | tier=optional |
| `pavucontrol` | `6.1-1` | pavucontrol | 2027-01-01 | [https://qa.debian.org/madison.php?package=pavucontrol&text=on](https://qa.debian.org/madison.php?package=pavucontrol&text=on) | tier=optional |
| `pipewire` | `1.6.12-1+b3` | pipewire | 2027-01-01 | [https://qa.debian.org/madison.php?package=pipewire&text=on](https://qa.debian.org/madison.php?package=pipewire&text=on) | verified-same; tier=core |
| `pipewire-alsa` | `1.6.12-1+b3` | pipewire-alsa | 2027-01-01 | [https://qa.debian.org/madison.php?package=pipewire-alsa&text=on](https://qa.debian.org/madison.php?package=pipewire-alsa&text=on) | verified-same; tier=core |
| `pipewire-pulse` | `1.6.12-1+b3` | pipewire-pulse | 2027-01-01 | [https://qa.debian.org/madison.php?package=pipewire-pulse&text=on](https://qa.debian.org/madison.php?package=pipewire-pulse&text=on) | verified-same; tier=core |
| `playerctl` | `2.4.1-4` | playerctl | 2027-01-01 | [https://qa.debian.org/madison.php?package=playerctl&text=on](https://qa.debian.org/madison.php?package=playerctl&text=on) | verified-same; tier=core |
| `polkitd` | `128-1` | polkit | 2027-01-01 | [https://qa.debian.org/madison.php?package=polkitd&text=on](https://qa.debian.org/madison.php?package=polkitd&text=on) | tier=core |
| `power-profiles-daemon` | `0.30-2` | power-profiles-daemon | 2027-01-01 | [https://qa.debian.org/madison.php?package=power-profiles-daemon&text=on](https://qa.debian.org/madison.php?package=power-profiles-daemon&text=on) | verified-same; tier=core |
| `python3` | `3.14.8-1` | python | 2027-01-01 | [https://qa.debian.org/madison.php?package=python3&text=on](https://qa.debian.org/madison.php?package=python3&text=on) | tier=core |
| `python3-cairo` | `1.29.2-1` | python-cairo | 2027-01-01 | [https://qa.debian.org/madison.php?package=python3-cairo&text=on](https://qa.debian.org/madison.php?package=python3-cairo&text=on) | tier=core |
| `python3-gi` | `3.58.1-1+b1` | python-gobject | 2027-01-01 | [https://qa.debian.org/madison.php?package=python3-gi&text=on](https://qa.debian.org/madison.php?package=python3-gi&text=on) | tier=core |
| `slurp` | `1.6.0really1.5.0-1` | slurp | 2027-01-01 | [https://qa.debian.org/madison.php?package=slurp&text=on](https://qa.debian.org/madison.php?package=slurp&text=on) | verified-same; tier=core |
| `udiskie` | `2.8.2-1` | udiskie | 2027-01-01 | [https://qa.debian.org/madison.php?package=udiskie&text=on](https://qa.debian.org/madison.php?package=udiskie&text=on) | tier=optional |
| `upower` | `1.91.6-1` | upower | 2027-01-01 | [https://qa.debian.org/madison.php?package=upower&text=on](https://qa.debian.org/madison.php?package=upower&text=on) | verified-same; tier=core |
| `waybar` | `0.16.0-2` | waybar | 2027-01-01 | [https://qa.debian.org/madison.php?package=waybar&text=on](https://qa.debian.org/madison.php?package=waybar&text=on) | verified-same; tier=core |
| `wf-recorder` | `0.6.0-1.1` | wf-recorder | 2027-01-01 | [https://qa.debian.org/madison.php?package=wf-recorder&text=on](https://qa.debian.org/madison.php?package=wf-recorder&text=on) | tier=optional |
| `wget` | `1.25.0-3.1` | wget | 2027-01-01 | [https://qa.debian.org/madison.php?package=wget&text=on](https://qa.debian.org/madison.php?package=wget&text=on) | tier=optional |
| `wireplumber` | `0.5.21-1` | wireplumber | 2027-01-01 | [https://qa.debian.org/madison.php?package=wireplumber&text=on](https://qa.debian.org/madison.php?package=wireplumber&text=on) | verified-same; tier=core |
| `wl-clipboard` | `2.3.0-1` | wl-clipboard | 2027-01-01 | [https://qa.debian.org/madison.php?package=wl-clipboard&text=on](https://qa.debian.org/madison.php?package=wl-clipboard&text=on) | verified-same; tier=core |
| `wpasupplicant` | `2:2.12.2+git20261219+21d46c2c2b8f-1+b1` | wpa_supplicant | 2027-01-01 | [https://qa.debian.org/madison.php?package=wpasupplicant&text=on](https://qa.debian.org/madison.php?package=wpasupplicant&text=on) | tier=core |
| `xdg-desktop-portal` | `1.22.1+ds-1` | xdg-desktop-portal | 2027-01-01 | [https://qa.debian.org/madison.php?package=xdg-desktop-portal&text=on](https://qa.debian.org/madison.php?package=xdg-desktop-portal&text=on) | verified-same; tier=core |
| `xdg-desktop-portal-gtk` | `1.15.3-2` | xdg-desktop-portal-gtk | 2027-01-01 | [https://qa.debian.org/madison.php?package=xdg-desktop-portal-gtk&text=on](https://qa.debian.org/madison.php?package=xdg-desktop-portal-gtk&text=on) | verified-same; tier=core |
| `xdg-desktop-portal-hyprland` | `1.5.0-2+b1` | xdg-desktop-portal-hyprland | 2027-01-01 | [https://qa.debian.org/madison.php?package=xdg-desktop-portal-hyprland&text=on](https://qa.debian.org/madison.php?package=xdg-desktop-portal-hyprland&text=on) | verified-same; tier=core |
| `xdg-utils` | `1.2.1-2` | xdg-utils | 2027-01-01 | [https://qa.debian.org/madison.php?package=xdg-utils&text=on](https://qa.debian.org/madison.php?package=xdg-utils&text=on) | verified-same; tier=core |
| `xwayland` | `2:26.1.0-1` | xorg-xwayland | 2027-01-02 | [https://qa.debian.org/madison.php?package=xwayland&text=on](https://qa.debian.org/madison.php?package=xwayland&text=on) | H1 hardware fix; tier=core |

Rows: 63. Core rows must all appear here (enforced by
`tests/pika/test_pkgmap_verified.sh`). Skip-tier Arch rows (OpenRC splits,
AUR GTK themes, plymouth, seeded sddm/base-devel) are intentionally not
listed: they are never apt-installed on Pika.

