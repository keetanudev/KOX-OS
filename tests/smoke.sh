#!/usr/bin/env bash
# tests/smoke.sh — deployed-tree smoke tier (v2.1 M3).
#
# Exercises the DEPLOYED tree (~/.local/bin + ~/.local/share/kox) the
# way the live session sees it: default env (no KOX_MENU_DATA_DIR),
# stub fuzzel capturing stdin, stub foot capturing argv. No live
# mutation: every interactive surface is stubbed, the terminal spawn
# is captured not executed.
#
# Tier expectations (M3): root row count == approved root size (9:
# Apps Learn Style Setup Install Update About System Search);
# every section drill-down non-empty; flat search non-empty;
# terminal-spawn shape asserted.
set -u

WORK="$(mktemp -d /tmp/kox-smoke.XXXXXX)"
PASS=0; FAIL=0
ok()  { PASS=$((PASS + 1)); printf '  [ok] %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf '  [FAIL] %s\n' "$1"; }
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$WORK/stub"
cat > "$WORK/stub/fuzzel" <<EOF
#!/usr/bin/env bash
printf -- '===CALL===\\n' >> "$WORK/in.txt"
cat >> "$WORK/in.txt"
exit 1
EOF
cat > "$WORK/stub/foot" <<EOF
#!/usr/bin/env bash
printf 'foot:%s\\n' "\$*" >> "$WORK/log.txt"
exit 0
EOF
chmod +x "$WORK/stub/fuzzel" "$WORK/stub/foot"
: > "$WORK/in.txt"; : > "$WORK/log.txt"

run_deployed() { # run_deployed <kox-menu args...>
    env -u KOX_MENU_DATA_DIR PATH="$WORK/stub:$PATH" WAYLAND_DISPLAY=wayland-fake \
        "$HOME/.local/bin/kox-menu" "$@"
}

printf 'smoke tier (deployed tree, stubbed surfaces)\n'

# Root: exactly the 9 approved entries, first call only.
: > "$WORK/in.txt"
run_deployed root >/dev/null 2>&1
root_rows="$(awk '/===CALL===/{n++; next} n==1 && NF' "$WORK/in.txt" | wc -l)"
[[ "$root_rows" -eq 9 ]] \
    && ok "root row count = 9 (approved tree size)" \
    || bad "root row count (got $root_rows)"
for want in Apps Learn Style Setup Install Update About System; do
    grep -Fq "$want" "$WORK/in.txt" || bad "root entry missing: $want"
done
grep -Fq 'Search everything…' "$WORK/in.txt" \
    && ok "root entries present incl. Search everything…" || bad "root Search entry"

# Per-section drill-downs non-empty (default path).
sec_ok=1
for s in style setup system learn install; do
    : > "$WORK/in.txt"
    run_deployed section "$s" >/dev/null 2>&1
    rows="$(grep -c . "$WORK/in.txt")"
    [[ "$rows" -gt 0 ]] || sec_ok=0
done
[[ $sec_ok -eq 1 ]] && ok "drill-downs: style/setup/system/learn/install all non-empty" \
    || bad "drill-down non-empty"

# Flat search non-empty: root selection replays through a queue stub.
cat > "$WORK/stub/fuzzel" <<EOF
#!/usr/bin/env bash
printf -- '===CALL===\\n' >> "$WORK/in.txt"
cat >> "$WORK/in.txt"
if [[ ! -e "$WORK/queue-done" ]]; then
  touch "$WORK/queue-done"
  printf '󰍉   Search everything…\\n'
fi
exit 0
EOF
chmod +x "$WORK/stub/fuzzel"
: > "$WORK/in.txt"; rm -f "$WORK/queue-done"
run_deployed root >/dev/null 2>&1
flat_rows="$(awk '/===CALL===/{n++; next} n==2 && NF' "$WORK/in.txt" | wc -l)"
[[ "$flat_rows" -gt 9 ]] \
    && ok "flat search: $flat_rows leaf rows (> root size)" \
    || bad "flat search rows (got $flat_rows)"

# Terminal-spawn shape (kox-run-visible via deployed helper, stub foot).
env PATH="$WORK/stub:$PATH" WAYLAND_DISPLAY=wayland-fake \
    "$HOME/.local/bin/kox-run-visible" "Smoke" true smoke-arg >/dev/null 2>&1
sleep 0.5
if grep -Fq 'foot:--app-id=kox-term --title=KOX: Smoke sh -c true smoke-arg' "$WORK/log.txt" \
   && grep -Fq 'Press Enter to close' "$WORK/log.txt"; then
    ok "terminal spawn: foot argv + stay-open wrapper shape"
else
    bad "terminal spawn shape ($(cat "$WORK/log.txt" 2>/dev/null))"
fi

# H2 no-leak baseline (must precede every deployed invocation below).
SMOKE_SNAPSHOT_BEFORE="$({
    for d in "$HOME/.local/state/kox" "$HOME/.local/share/kox" \
             "$HOME/.config/hypr" "$HOME/.config/waybar" "$HOME/.config/fuzzel" \
             "$HOME/.config/mako" "$HOME/.config/foot" "$HOME/.config/kox" \
             "$HOME/.config/kox-panel" "$HOME/.config/kox-pickers" \
             "$HOME/.config/quickshell"; do
        [[ -d "$d" ]] && find "$d" -type f 2>/dev/null
    done | sort | xargs -r sha256sum 2>/dev/null; } | sha256sum | cut -d' ' -f1)"

# ---- H2: referenced-binary probe ---------------------------------------------
# Execution references only (command position, non-comment lines): this
# is what would have caught "kitty.conf shipped, kitty @ set-colors leg,
# no kitty binary". Class-name string compares/comments are not refs.
probe_refs() { # probe_refs <bin> — referencing deployed files or empty
    grep -rlE "(^|[[:space:];&|])$1([[:space:]]|$)" \
        "$HOME/.local/bin" "$HOME/.config/hypr" "$HOME/.config/waybar" \
        "$HOME/.config/mako" "$HOME/.config/fuzzel" "$HOME/.config/foot" \
        2>/dev/null | grep -v 'Binary' | head -3 || true
}
probe_fail=""
for bin in foot fuzzel makoctl hyprctl hypridle hyprlock hyprpaper waybar \
           quickshell pacman systemctl notify-send; do
    refs="$(probe_refs "$bin")"
    if [[ -n "$refs" ]] && ! command -v "$bin" >/dev/null 2>&1; then
        probe_fail="$probe_fail $bin<-$refs"
    fi
done
[[ -z "$probe_fail" ]] \
    && ok "referenced binaries: all execution-referenced binaries present" \
    || bad "referenced binaries missing:$probe_fail"
# kitty: historically referenced by the theme-preview leg + shipped
# kitty.conf. Today: no execution reference may exist. Report either way.
kitty_refs="$(probe_refs kitty)"
if [[ -n "$kitty_refs" ]] && ! command -v kitty >/dev/null 2>&1; then
    bad "kitty: execution-referenced but absent ($kitty_refs)"
else
    ok "kitty: absent-and-unreferenced or present (refs: ${kitty_refs:-none})"
fi
# Deployed default terminal must exist.
deft="$(sed -nE 's/^[[:space:]]*terminal[[:space:]]*=[[:space:]]*"([A-Za-z0-9._-]+)"[,}]?[[:space:]]*$/\1/p' \
    "$HOME/.config/hypr/defaults.lua" 2>/dev/null | head -1)"
[[ -n "$deft" ]] && command -v "$deft" >/dev/null 2>&1 \
    && ok "default terminal '$deft' (defaults.lua) is installed" \
    || bad "default terminal '${deft:-<unset>}' not installed"

# ---- H2: env set/unset default coverage ---------------------------------------
# KOX_TERM_BIN set to a nonexistent binary -> fail-closed (exit 1).
env PATH="$WORK/stub:$PATH" WAYLAND_DISPLAY=wayland-fake KOX_TERM_BIN=/nonexistent/term \
    "$HOME/.local/bin/kox-run-visible" "Smoke" true >/dev/null 2>&1; [[ $? -eq 1 ]] \
    && ok "env KOX_TERM_BIN set-bogus: fail-closed exit 1" || bad "KOX_TERM_BIN bogus"
# KOX_DOCTOR_CHECK unset -> default repo check.sh must exist.
[[ -r "$HOME/KOX-OS/tests/check.sh" ]] \
    && ok "env KOX_DOCTOR_CHECK unset: default check.sh present" \
    || bad "KOX_DOCTOR_CHECK default path"
# KOX_LEARN_BINDINGS unset -> deployed bindings.lua must exist.
[[ -r "$HOME/.config/hypr/bindings.lua" ]] \
    && ok "env KOX_LEARN_BINDINGS unset: deployed bindings.lua present" \
    || bad "KOX_LEARN_BINDINGS default path"
# KOX_PKG_SEARCH_CACHE set -> snapshot list drives selection.
printf 'smokepkg-a\nsmokepkg-b\n' > "$WORK/pkgcache.txt"
printf 'smokepkg-b\n' > "$WORK/fuzzel-queue"
cat > "$WORK/stub/fuzzel" <<EOF
#!/usr/bin/env bash
cat >> "$WORK/in.txt"
head -1 "$WORK/fuzzel-queue"
tail -n +2 "$WORK/fuzzel-queue" > "$WORK/fuzzel-queue.tmp" && mv "$WORK/fuzzel-queue.tmp" "$WORK/fuzzel-queue"
EOF
chmod +x "$WORK/stub/fuzzel"
env PATH="$WORK/stub:$PATH" WAYLAND_DISPLAY=wayland-fake KOX_PKG_SEARCH_CACHE="$WORK/pkgcache.txt" \
    "$HOME/.local/bin/kox-pkg-search" >/dev/null 2>&1
sleep 0.5
grep -Fq 'Install smokepkg-b' "$WORK/log.txt" \
    && ok "env KOX_PKG_SEARCH_CACHE set: selection -> terminal install" \
    || bad "KOX_PKG_SEARCH_CACHE set path"

# ---- H2: C11 reachability (deployed) --------------------------------------------
c11_ok=1
for chord in 'ALT + Space' 'CTRL + I' 'CTRL + S"'; do
    grep -Fq "$chord" "$HOME/.config/hypr/bindings.lua" || c11_ok=0
done
for mod in 'custom/menu' 'custom/caffeine' 'custom/sudo-timer'; do
    grep -Fq "\"$mod\"" "$HOME/.config/waybar/config.jsonc" || c11_ok=0
done
[[ $c11_ok -eq 1 ]] \
    && ok "C11: chords + bar widgets present in deployed config" \
    || bad "C11 deployed reachability"

# ---- H2: id-integrity (deployed) ---------------------------------------------------
id_ok=1
for id in $(grep -hE '^[^\#]' "$HOME/.local/share/kox/menu.d/"*.txt 2>/dev/null | cut -d'|' -f2 | sort -u); do
    grep -Fq "[$id]=" "$HOME/.local/bin/kox-menu" || id_ok=0
done
[[ $id_ok -eq 1 ]] \
    && ok "id-integrity (deployed): every data id resolves in deployed table" \
    || bad "id-integrity deployed"


# ---- H2+: fuzzel config parity (every menu looks the same) -------------------
cfg_val() { grep -E "^$2=" "$1" 2>/dev/null | head -1 | cut -d= -f2-; }
parity_ok=1
for key in font width horizontal-pad vertical-pad inner-pad line-height; do  # lines excluded: powermenu is content-fixed at 5
    [[ "$(cfg_val "$HOME/.config/fuzzel/fuzzel.ini" "$key")" == \
       "$(cfg_val "$HOME/.config/fuzzel/powermenu.ini" "$key")" ]] || parity_ok=0
done
for key in background text placeholder input border; do
    [[ "$(cfg_val "$HOME/.config/fuzzel/fuzzel.ini" "$key")" == \
       "$(cfg_val "$HOME/.config/fuzzel/powermenu.ini" "$key")" ]] || parity_ok=0
done
[[ "$(cfg_val "$HOME/.config/fuzzel/fuzzel.ini" radius)" == \
   "$(cfg_val "$HOME/.config/fuzzel/powermenu.ini" radius)" ]] || parity_ok=0
fuzzel --check-config --config "$HOME/.config/fuzzel/powermenu.ini" >/dev/null 2>&1 || parity_ok=0
[[ "$(cfg_val "$HOME/.config/fuzzel/powermenu.ini" lines)" == "5" ]] || parity_ok=0
[[ $parity_ok -eq 1 ]] \
    && ok "fuzzel parity: powermenu.ini matches fuzzel.ini look (geometry+palette)" \
    || bad "fuzzel parity powermenu vs main"

# ---- H2: no-leak snapshot over KOX-owned trees -------------------------------
live_snapshot() {
    local d
    { for d in "$HOME/.local/state/kox" "$HOME/.local/share/kox" \
               "$HOME/.config/hypr" "$HOME/.config/waybar" "$HOME/.config/fuzzel" \
               "$HOME/.config/mako" "$HOME/.config/foot" "$HOME/.config/kox" \
               "$HOME/.config/kox-panel" "$HOME/.config/kox-pickers" \
               "$HOME/.config/quickshell"; do
        [[ -d "$d" ]] && find "$d" -type f 2>/dev/null
      done | sort | xargs -r sha256sum 2>/dev/null; } | sha256sum | cut -d' ' -f1
}
[[ "$(live_snapshot)" == "$SMOKE_SNAPSHOT_BEFORE" ]] \
    && ok "no-leak: KOX-owned live trees unchanged by smoke run" \
    || bad "no-leak: live tree changed during smoke"

printf '\nsmoke: %s passed, %s failed\n' "$PASS" "$FAIL"
(( FAIL == 0 ))
