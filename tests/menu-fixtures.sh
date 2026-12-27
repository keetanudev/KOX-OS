#!/usr/bin/env bash
# tests/menu-fixtures.sh — sandbox fixtures for v2.1 Phase 4.
#
# Stub fuzzel/kox/kox-caffeine/kox-sudo/systemctl/cachy-hyprctl/
# notify-send/hyprctl on PATH; the REAL kox-confirm is exercised.
# No live session, no real commands run.
set -u

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d /tmp/kox-menu-fixtures.XXXXXX)"
PASS=0; FAIL=0
ok()  { PASS=$((PASS + 1)); printf '  [ok] %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf '  [FAIL] %s\n' "$1"; }

STUB="$WORK/stub-bin"
mkdir -p "$STUB" "$WORK/menu.d"
cp "$ROOT/.local/share/kox/menu.d/"*.txt "$WORK/menu.d/"

mkstub() { # mkstub <name> — logs "name:args" to stub log
    printf '#!/usr/bin/env bash\nprintf "%s:%%s\\n" "$*" >> "$KOX_STUB_LOG"\nexit 0\n' "$1" > "$STUB/$1"
    chmod +x "$STUB/$1"
}
for c in kox kox-caffeine kox-sudo kox-doctor-gui kox-learn-keybinds cachy-hyprctl systemctl notify-send; do
    mkstub "$c"
done
cat > "$STUB/fuzzel" <<'EOF'
#!/usr/bin/env bash
printf 'fuzzel-args:%s\n' "$*" >> "$KOX_STUB_LOG"
cat > "$KOX_STUB_FUZZEL_IN"
[[ -e "$KOX_STUB_FUZZEL_FAIL" ]] && exit 1
cat "$KOX_STUB_FUZZEL_OUT" 2>/dev/null
EOF
chmod +x "$STUB/fuzzel"

export KOX_STUB_LOG="$WORK/stub.log"
export KOX_STUB_FUZZEL_OUT="$WORK/fuzzel-out"
export KOX_STUB_FUZZEL_IN="$WORK/fuzzel-in"
export KOX_STUB_FUZZEL_FAIL="$WORK/fuzzel-fail"
: > "$KOX_STUB_LOG"; : > "$KOX_STUB_FUZZEL_OUT"

cleanup() {
    if [[ "${KEEP_FIXTURES:-0}" == "1" ]]; then
        printf 'fixtures kept at %s\n' "$WORK"
    else
        rm -rf "$WORK"
    fi
}
trap cleanup EXIT

run_menu() { # run_menu <args...>
    env PATH="$STUB:$ROOT/.local/bin:$PATH" \
        KOX_MENU_DATA_DIR="$WORK/menu.d" WAYLAND_DISPLAY=wayland-fake \
        "$ROOT/.local/bin/kox-menu" "$@"
}

printf 'kox-menu fixtures (sandbox)\n'

# ---- root: all sections prefixed, exact-match dispatch ------------------
printf 'System › Stay awake (toggle)\n' > "$KOX_STUB_FUZZEL_OUT"
run_menu root >/dev/null 2>&1
grep -Fq 'Appearance › Theme' "$KOX_STUB_FUZZEL_IN" \
    && grep -Fq 'System › Stay awake (toggle)' "$KOX_STUB_FUZZEL_IN" \
    && grep -Fq 'Learn › Keybinds (Enter runs)' "$KOX_STUB_FUZZEL_IN" \
    && ok "root: all sections concatenated with prefixes" \
    || bad "root: section prefixes ($(head -3 "$KOX_STUB_FUZZEL_IN" 2>/dev/null | tr '\n' ';'))"
grep -Fq 'kox-caffeine:toggle' "$KOX_STUB_LOG" \
    && ok "root: exact line -> system.caffeine-toggle dispatched" \
    || bad "root: caffeine dispatched"

# ---- section: filtered -----------------------------------------------------
printf 'Appearance › Theme\n' > "$KOX_STUB_FUZZEL_OUT"
run_menu section appearance >/dev/null 2>&1
if grep -Fq 'Appearance ›' "$KOX_STUB_FUZZEL_IN" && ! grep -Fq 'System ›' "$KOX_STUB_FUZZEL_IN"; then
    ok "section appearance: only Appearance rows offered"
else
    bad "section appearance filter"
fi
grep -Fq 'kox:theme' "$KOX_STUB_LOG" \
    && ok "section: appearance.theme -> kox theme" || bad "section: theme dispatched"

# ---- exec: valid + invalid ids ----------------------------------------------
run_menu exec learn.keybinds >/dev/null 2>&1 \
    && grep -Fq 'kox-learn-keybinds:' "$KOX_STUB_LOG" \
    && ok "exec valid id: learn.keybinds dispatched" || bad "exec valid id"
run_menu exec no.such.id >/dev/null 2>&1; [[ $? -eq 2 ]] \
    && ok "exec unknown id: exit 2" || bad "exec unknown id exit 2"

# ---- security: unknown/metachar lines never execute --------------------------
printf 'System › Stay awake (toggle); rm -rf /\n' > "$KOX_STUB_FUZZEL_OUT"
before="$(wc -l < "$KOX_STUB_LOG")"
run_menu root >/dev/null 2>&1
after="$(wc -l < "$KOX_STUB_LOG")"
# fuzzel stub itself logs one line; no action stub may appear after it.
newlines="$(tail -n +"$((before + 1))" "$KOX_STUB_LOG")"
[[ "$newlines" != *'kox-caffeine:'* && "$newlines" != *'systemctl:'* ]] \
    && ok "security: unmatched line = no-op (no eval/expansion)" \
    || bad "security: unmatched line no-op (got: $newlines)"
printf 'Evil $(touch %s/pwned)|system.lock\n' "$WORK" >> "$WORK/menu.d/system.txt"
printf 'System › Evil $(touch %s/pwned)\n' "$WORK" > "$KOX_STUB_FUZZEL_OUT"
run_menu root >/dev/null 2>&1
[[ ! -e "$WORK/pwned" ]] && grep -Fq 'kox:lock' "$KOX_STUB_LOG" \
    && ok "security: metachar label executes only its table action, nothing expanded" \
    || bad "security: metachar label (pwned=$([[ -e "$WORK/pwned" ]] && echo yes))"
grep -v 'Evil' "$WORK/menu.d/system.txt" > "$WORK/menu.d/system.txt.tmp" \
    && mv "$WORK/menu.d/system.txt.tmp" "$WORK/menu.d/system.txt"

# ---- confirm dialogs (real kox-confirm, C16) ---------------------------------
printf 'Confirm Reboot\n' > "$KOX_STUB_FUZZEL_OUT"
run_menu exec system.reboot >/dev/null 2>&1
grep -Fq 'systemctl:reboot' "$KOX_STUB_LOG" \
    && ok "confirm: 'Confirm Reboot' -> systemctl reboot" || bad "confirm reboot proceeds"
head -1 "$KOX_STUB_FUZZEL_IN" | grep -qx 'Cancel' \
    && ok "confirm: Cancel listed first" || bad "confirm: Cancel first (got: $(head -1 "$KOX_STUB_FUZZEL_IN"))"
printf 'Cancel\n' > "$KOX_STUB_FUZZEL_OUT"
run_menu exec system.poweroff >/dev/null 2>&1
grep -Fq 'systemctl:poweroff' "$KOX_STUB_LOG" \
    && bad "confirm: Cancel must not power off" || ok "confirm: Cancel = no-op"
touch "$KOX_STUB_FUZZEL_FAIL"
run_menu exec system.logout >/dev/null 2>&1
rm -f "$KOX_STUB_FUZZEL_FAIL"
grep -Fq 'cachy-hyprctl' "$KOX_STUB_LOG" \
    && bad "confirm: Esc must not log out" || ok "confirm: Esc = cancel"

# ---- Learn palette -------------------------------------------------------------
cat > "$STUB/hyprctl" <<EOF
#!/usr/bin/env bash
if [[ "\$1 \$2" == "binds -j" ]]; then
  cat <<'JSON'
[{"locked":false,"mouse":false,"release":false,"repeat":false,"longPress":false,"non_consuming":false,"auto_consuming":false,"has_description":false,"modmask":68,"submap":"","submap_universal":"false","key":"S","keycode":0,"catch_all":false,"description":"","allow_input_capture":false,"dispatcher":"HL.Dispatcher(exec_cmd)","arg":"999"},
 {"locked":false,"mouse":false,"release":false,"repeat":false,"longPress":false,"non_consuming":false,"auto_consuming":false,"has_description":false,"modmask":64,"submap":"","submap_universal":"false","key":"left","keycode":0,"catch_all":false,"description":"","allow_input_capture":false,"dispatcher":"HL.Dispatcher(focus)","arg":"5"},
 {"locked":false,"mouse":false,"release":false,"repeat":false,"longPress":false,"non_consuming":false,"auto_consuming":false,"has_description":false,"modmask":76,"submap":"","submap_universal":"false","key":"Z","keycode":0,"catch_all":false,"description":"","allow_input_capture":false,"dispatcher":"function: 0xdead","arg":"7"}]
JSON
  exit 0
fi
exit 0
EOF
chmod +x "$STUB/hyprctl"
cat > "$WORK/bindings-test.lua" <<EOF
safe_bind(mainMod .. " + CTRL + S", hl.dsp.exec_cmd("touch $WORK/learn-exec-ran"))
EOF
run_learn() {
    env PATH="$STUB:$ROOT/.local/bin:$PATH" WAYLAND_DISPLAY=wayland-fake \
        KOX_LEARN_BINDINGS="$WORK/bindings-test.lua" \
        "$ROOT/.local/bin/kox-learn-keybinds" >/dev/null 2>&1
}
printf 'CTRL+SUPER+S — touch %s/learn-exec-ran\n' "$WORK" > "$KOX_STUB_FUZZEL_OUT"
run_learn
sleep 0.5
[[ -e "$WORK/learn-exec-ran" ]] \
    && ok "learn: exec_cmd literal bind executes on Enter" \
    || bad "learn: exec bind executes ($(grep -c 'view only' "$KOX_STUB_FUZZEL_IN" 2>/dev/null) view-only rows)"
printf 'SUPER+LEFT — focus (view only)\n' > "$KOX_STUB_FUZZEL_OUT"
run_learn
grep -Fq 'notify-send:KOX Learn HL.Dispatcher(focus) arg=5' "$KOX_STUB_LOG" \
    && ok "learn: dispatcher bind is view-only with detail notice" \
    || bad "learn: view-only detail (log tail: $(tail -2 "$KOX_STUB_LOG" | tr '\n' ';'))"
printf 'CTRL+ALT+SUPER+Z — function: 0xdead (view only)\n' > "$KOX_STUB_FUZZEL_OUT"
run_learn
grep -Fq 'notify-send:KOX Learn function: 0xdead arg=7' "$KOX_STUB_LOG" \
    && ok "learn: function bind is view-only" || bad "learn: function view-only"

# ---- Doctor GUI ------------------------------------------------------------------
cat > "$WORK/check-stub.sh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' 'check.sh: context=doctor' '[PASS] 04-binds: binds=3 matches manifest' \
  '[WARN] 20-sudo-safety: sudo-safety: dropin-missing(D2-not-applied)' \
  '3 passed, 1 warned, 0 failed, 16 skipped'
EOF
chmod +x "$WORK/check-stub.sh"
printf '[WARN] 20-sudo-safety: sudo-safety: dropin-missing(D2-not-applied)\n' > "$KOX_STUB_FUZZEL_OUT"
env PATH="$STUB:$PATH" WAYLAND_DISPLAY=wayland-fake KOX_DOCTOR_CHECK="$WORK/check-stub.sh" \
    "$ROOT/.local/bin/kox-doctor-gui" >/dev/null 2>&1
grep -Fq 'notify-send:KOX Doctor [WARN] 20-sudo-safety' "$KOX_STUB_LOG" \
    && ok "doctor-gui: row selection shows detail via mako" \
    || bad "doctor-gui detail (tail: $(tail -2 "$KOX_STUB_LOG" | tr '\n' ';'))"
env PATH="$STUB:$PATH" WAYLAND_DISPLAY=wayland-fake KOX_DOCTOR_CHECK="$WORK/missing.sh" \
    "$ROOT/.local/bin/kox-doctor-gui" >/dev/null 2>&1; [[ $? -eq 1 ]] \
    && ok "doctor-gui: missing check.sh -> exit 1 with notice" || bad "doctor-gui missing check"

# ---- Bar button + chord + sudo-free ----------------------------------------------
bar_ok=1
for d in accent-line dense floating full minimal; do
    grep -Fq '"custom/menu"' "$ROOT/bar-styles/$d/config.template" || bar_ok=0
    grep -Fq '"modules-left": ["custom/menu"]' "$ROOT/bar-styles/$d/config.template" \
        || grep -Fq '"modules-left": ["custom/menu", "hyprland/workspaces"' "$ROOT/bar-styles/$d/config.template" || bar_ok=0
done
[[ $bar_ok -eq 1 ]] && ok "bar button: custom/menu in modules-left, all 5 templates" \
    || bad "bar button templates"
grep -Fq 'safe_bind(mainMod .. " + ALT + Space", hl.dsp.exec_cmd(home .. "/.local/bin/kox-menu root"))' \
    "$ROOT/.config/hypr/bindings.lua" \
    && ok "chord: Super+Alt+Space statement-initial safe_bind" || bad "chord line"
start="$(grep -n 'static_bind_count()' "$ROOT/install.sh" | cut -d: -f1)"
end="$(awk -v s="$start" 'NR>s && /^write_deploy_manifest\(\)/{print NR-2; exit}' "$ROOT/install.sh")"
sed -n "${start},${end}p" "$ROOT/install.sh" > "$WORK/sbc.sh"
got="$(bash -c "source '$WORK/sbc.sh'; static_bind_count '$ROOT/.config/hypr'")"
[[ "$got" == "122" ]] && ok "static bind derivation = 122" || bad "static derivation (got: $got)"
if grep -q 'sudo -n' "$ROOT/.local/bin/kox"; then
    bad "sudo-free: grep 'sudo -n' .local/bin/kox must be empty"
else
    ok "sudo-free: grep 'sudo -n' .local/bin/kox = zero matches (C13)"
fi

printf '\nkox-menu fixtures: %s passed, %s failed\n' "$PASS" "$FAIL"
(( FAIL == 0 ))
