#!/usr/bin/env bash
# tests/pika/test_pkgmap.sh — packages/pika.map completeness + sanity.
#
# Extracts the Arch package arrays by sourcing install.sh in a child bash
# (its bottom guard prevents main from running), then asserts every one of
# them — plus the literal plymouth install — has a pika.map row. Also guards
# the mission STOP condition: no core row may be unmappable.
set -u

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
MAP="$ROOT/packages/pika.map"

PASS=0; FAIL=0
ok()  { PASS=$((PASS + 1)); printf '  [ok] %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf '  [FAIL] %s\n' "$1"; }

printf '%s\n' 'test_pkgmap: completeness vs install.sh arrays'
[[ -r "$MAP" ]] || { bad "packages/pika.map readable"; printf 'test_pkgmap: pass=%s fail=%s\n' "$PASS" "$FAIL"; exit 1; }

pkgs=$(bash -c '
    cd "$1" || exit 1
    source ./install.sh 2>/dev/null
    printf "%s\n" "${PACKAGES_COMMON[@]}" "${PACKAGES_OPENRC[@]}" "${PACKAGES_AUR_GTK[@]}" plymouth
' _ "$ROOT")
if [[ -z "$pkgs" ]]; then
    bad "extracted Arch package list from install.sh (empty)"
else
    ok "extracted Arch package list from install.sh"
fi

total=0; missing=0
while IFS= read -r pkg; do
    [[ -n "$pkg" ]] || continue
    total=$((total + 1))
    if ! awk -F'|' -v p="$pkg" '$1 == p { found = 1 } END { exit(found ? 0 : 1) }' "$MAP"; then
        bad "pika.map row missing for Arch package: $pkg"
        missing=$((missing + 1))
    fi
done <<< "$pkgs"
if [[ $missing -eq 0 ]]; then
    ok "every Arch package ($total incl. plymouth) has a pika.map row"
else
    bad "$missing Arch package(s) lack a pika.map row"
fi

printf '%s\n' 'test_pkgmap: row shape (4 fields, valid tier, core must map)'
shape_bad=$(awk -F'|' '
    /^[[:space:]]*(#|$)/ { next }
    NF != 4 { print NR ": fields=" NF ": " $0; bad++ }
    $3 !~ /^(core|optional|skip)$/ { print NR ": tier=" $3 ": " $0; bad++ }
    END { exit(bad ? 1 : 0) }
' "$MAP" || true)
if [[ -z "$shape_bad" ]]; then
    ok "every non-comment row has exactly 4 fields and a core|optional|skip tier"
else
    bad "malformed pika.map rows:"; printf '%s\n' "$shape_bad"
fi

core_unmapped=$(awk -F'|' '
    /^[[:space:]]*(#|$)/ { next }
    $3 == "core" && ($2 == "-" || $2 == "" || $4 ~ /unmapped/) { print NR ": " $0; bad++ }
    END { exit(bad ? 1 : 0) }
' "$MAP" || true)
if [[ -z "$core_unmapped" ]]; then
    ok "no core row is unmappable (STOP-condition guard)"
else
    bad "core row(s) unmappable:"; printf '%s\n' "$core_unmapped"
fi

rows=$(grep -vcE '^[[:space:]]*(#|$)' "$MAP" || true)
printf '  pika.map data rows: %s (required Arch packages: %s)\n' "$rows" "$total"
if [[ "$rows" -ge "$total" ]]; then
    ok "row count covers the Arch list (extras allowed for seeded rows)"
else
    bad "row count $rows < Arch package count $total"
fi

printf '%s\n' 'test_pkgmap: seeded mappings (mission Phase 4)'
assert_row() { # <arch> <deb-exact> <label>
    if awk -F'|' -v a="$1" -v d="$2" '$1 == a && $2 == d { found = 1 } END { exit(found ? 0 : 1) }' "$MAP"; then
        ok "$3"
    else
        bad "$3 (row $1|$2 not found)"
    fi
}
assert_row base-devel "build-essential" "seed: base-devel -> build-essential"
assert_row python "python3" "seed: python -> python3"
assert_row python-gobject "python3-gi" "seed: python-gobject -> python3-gi"
assert_row gtk3 "libgtk-3-0t64 gir1.2-gtk-3.0" "H3: gtk3 -> libgtk-3-0t64 + gir1.2-gtk-3.0 (libgtk-3-0 absent from sid)"
assert_row networkmanager "network-manager" "seed: networkmanager -> network-manager"
assert_row bluez-utils "bluez" "seed: bluez-utils -> bluez"
assert_row pipewire "pipewire" "seed: pipewire -> pipewire"
assert_row pipewire-pulse "pipewire-pulse" "seed: pipewire-pulse -> pipewire-pulse"
assert_row wireplumber "wireplumber" "seed: wireplumber -> wireplumber"
assert_row waybar "waybar" "seed: waybar -> waybar"
assert_row fuzzel "fuzzel" "seed: fuzzel -> fuzzel"
assert_row grim "grim" "seed: grim -> grim"
assert_row slurp "slurp" "seed: slurp -> slurp"
assert_row wl-clipboard "wl-clipboard" "seed: wl-clipboard -> wl-clipboard"
assert_row brightnessctl "brightnessctl" "seed: brightnessctl -> brightnessctl"
assert_row playerctl "playerctl" "seed: playerctl -> playerctl"
assert_row pavucontrol "pavucontrol" "seed: pavucontrol -> pavucontrol"
assert_row jq "jq" "seed: jq -> jq"
assert_row git "git" "seed: git -> git"
assert_row curl "curl" "seed: curl -> curl"
assert_row wget "wget" "seed: wget -> wget"
assert_row xorg-xwayland "xwayland" "H1: xorg-xwayland -> xwayland (sid 2:26.1.0-1)"
assert_row mako "mako-notifier" "H1: mako -> mako-notifier (sid 1.11.0-2)"
assert_row polkit-gnome "hyprpolkitagent" "H1: polkit-gnome -> hyprpolkitagent (sid 0.2.0-1, not policykit-1-gnome)"
assert_row papirus-icon-theme "papirus-icon-theme" "seed: papirus-icon-theme -> same"
assert_row noto-fonts-emoji "fonts-noto-color-emoji" "seed: noto-fonts-emoji -> fonts-noto-color-emoji"
assert_row ttf-jetbrains-mono-nerd "fonts-jetbrains-mono" "seed: ttf-jetbrains-mono-nerd -> fonts-jetbrains-mono"
assert_row adw-gtk-theme "adw-gtk3-theme" "F4: adw-gtk-theme row maps to adw-gtk3-theme (apt candidate name)"

printf '%s\n' 'test_pkgmap: verify-on-target notes'
assert_note() { # <arch> <needle> <label>
    if awk -F'|' -v a="$1" -v n="$2" '$1 == a && index($4, n) { found = 1 } END { exit(found ? 0 : 1) }' "$MAP"; then
        ok "$3"
    else
        bad "$3 ($1 note lacks '$2')"
    fi
}
for pkg in hyprland hyprlock hypridle hyprpaper xdg-desktop-portal-hyprland cliphist sddm; do
    assert_note "$pkg" "verify-on-target" "$pkg marked verify-on-target"
done
assert_note adw-gtk-theme "acquisition-tarball-first" "adw-gtk-theme note documents tarball-first acquisition (I10)"

printf 'test_pkgmap: pass=%s fail=%s\n' "$PASS" "$FAIL"
exit $(( FAIL > 0 ))
