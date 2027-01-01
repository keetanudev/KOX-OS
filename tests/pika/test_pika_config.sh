#!/usr/bin/env bash
# tests/pika/test_pika_config.sh — pika-port Hyprland config adaptations.
#
# H2: the polkit agent exec must be hyprpolkitagent's libexec path (Sid
# policykit-1-gnome is removed from official amd64) and no polkit-gnome
# path may remain in the pika-port Hyprland config.
# H5 will extend this file with the GTK-theme default assertions.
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

printf 'test_pika_config: pass=%s fail=%s\n' "$PASS" "$FAIL"
exit $(( FAIL > 0 ))
