#!/usr/bin/env bash
# tests/pika/test_pika_config.sh — pika-port Hyprland config adaptations.
#
# H2: the polkit agent exec must be hyprpolkitagent's libexec path (Sid
# policykit-1-gnome is removed from official amd64) and no polkit-gnome
# path may remain in the pika-port Hyprland config.
# H5: every THEMES entry's gtk field must resolve to an installed theme
# (adw-gtk3 / adw-gtk3-dark from the F4 fallback); no entry may name a
# skipped AUR GTK theme absent from Sid.
set -u

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
HYPR="$ROOT/.config/hypr"

PASS=0; FAIL=0
ok()  { PASS=$((PASS + 1)); printf '  [ok] %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf '  [FAIL] %s\n' "$1"; }

printf '%s\n' 'test_pika_config: polkit agent (H2)'
if grep -Fq '/usr/libexec/hyprpolkitagent' "$HYPR/autostart.lua"; then
    ok "autostart execs /usr/libexec/hyprpolkitagent"
else
    bad "autostart missing /usr/libexec/hyprpolkitagent exec"
fi
if grep -Fq 'class = "^hyprpolkitagent$"' "$HYPR/rules.lua"; then
    ok "window rule matches the hyprpolkitagent class"
else
    bad "rules.lua missing hyprpolkitagent class rule"
fi
if grep -rq 'polkit-gnome' "$HYPR"; then
    bad "polkit-gnome remains in pika-port Hyprland config:"
    grep -rn 'polkit-gnome' "$HYPR" | sed 's/^/    /'
else
    ok "no polkit-gnome path/string remains in .config/hypr"
fi

printf '%s\n' 'test_pika_config: GTK theme default (H5)'
THEME_SCRIPT="$ROOT/.local/bin/kox-pickers/kox-theme"
if grep -Fq '"cachy-dark|adw-gtk3-dark|' "$THEME_SCRIPT"; then
    ok "default theme cachy-dark resolves to adw-gtk3-dark"
else
    bad "default theme does not resolve to adw-gtk3-dark"
fi
gtk_values="$(awk '/^THEMES=\(/{f=1;next} /^\)/{f=0} f' "$THEME_SCRIPT" \
    | sed -n 's/.*"\([^|]*\)|\([^|]*\)|.*/\2/p')"
gtk_bad=0; gtk_seen=0
for gtk in $gtk_values; do
    gtk_seen=$((gtk_seen + 1))
    case "$gtk" in
        adw-gtk3|adw-gtk3-dark) ;;
        *) bad "THEMES gtk field names non-installed theme: $gtk"; gtk_bad=$((gtk_bad + 1)) ;;
    esac
done
if [[ $gtk_seen -eq 11 && $gtk_bad -eq 0 ]]; then
    ok "all 11 THEMES gtk fields resolve to adw-gtk3/adw-gtk3-dark"
else
    bad "THEMES gtk fields (seen=$gtk_seen bad=$gtk_bad)"
fi
if grep -Eq '\|(Ant-Dracula|Nordic|Orchis-dark|Materia-dark|catppuccin-mocha-mauve|Tokyonight-Dark|Everforest-Dark)\|' "$THEME_SCRIPT"; then
    bad "a THEMES entry still names a skipped AUR GTK theme"
else
    ok "no THEMES entry names a skipped AUR GTK theme"
fi

printf 'test_pika_config: pass=%s fail=%s\n' "$PASS" "$FAIL"
exit $(( FAIL > 0 ))
