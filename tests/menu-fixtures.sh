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
for c in kox kox-caffeine kox-sudo kox-doctor-gui kox-learn-keybinds cachy-hyprctl systemctl notify-send kox-update-gui kox-install-set kox-scale-picker cachy-launcher kox-about kox-pkg-search kox-aur-search kox-font-picker; do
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
    if [[ -n "${PW_SOCK_PID:-}" ]]; then
        kill "$PW_SOCK_PID" 2>/dev/null || true
    fi
    if [[ -f "$WORK/pw-pids" ]]; then
        while IFS= read -r p; do
            kill "$p" 2>/dev/null || true
        done < "$WORK/pw-pids"
    fi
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

# ---- root tree (M3): section entries only; drill-down; flat search ---------
printf '󰔎   Style\n' > "$KOX_STUB_FUZZEL_OUT"
run_menu root >/dev/null 2>&1
grep -Fq 'Theme' "$KOX_STUB_FUZZEL_IN" \
    && ok "root drill-down: Style section rows offered" \
    || bad "root drill-down ($(head -2 "$KOX_STUB_FUZZEL_IN" 2>/dev/null | tr '\n' ';'))"
printf '󰍉   Search everything…\n' > "$KOX_STUB_FUZZEL_OUT"
run_menu root >/dev/null 2>&1
grep -Fq 'Theme' "$KOX_STUB_FUZZEL_IN" \
    && grep -Fq 'Media codecs' "$KOX_STUB_FUZZEL_IN" \
    && grep -Fq 'Stay awake (toggle)' "$KOX_STUB_FUZZEL_IN" \
    && ok "flat search: all leaf rows across sections" \
    || bad "flat search rows"
printf '󰀻   Apps\n' > "$KOX_STUB_FUZZEL_OUT"
: > "$KOX_STUB_LOG"
run_menu root >/dev/null 2>&1
grep -Fq 'cachy-launcher:' "$KOX_STUB_LOG" \
    && ok "root Apps -> cachy-launcher (existing launcher command)" \
    || bad "root Apps dispatch"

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
run_menu section system >/dev/null 2>&1
[[ ! -e "$WORK/pwned" ]] && grep -Fq 'kox:lock' "$KOX_STUB_LOG" \
    && ok "security: metachar label executes only its table action, nothing expanded" \
    || bad "security: metachar label (pwned=$([[ -e "$WORK/pwned" ]] && echo yes))"
grep -v 'Evil' "$WORK/menu.d/system.txt" > "$WORK/menu.d/system.txt.tmp" \
    && mv "$WORK/menu.d/system.txt.tmp" "$WORK/menu.d/system.txt"

# ---- confirm dialogs (real kox-confirm, C16) ---------------------------------
printf '✓  Confirm Reboot\n' > "$KOX_STUB_FUZZEL_OUT"
run_menu exec system.reboot >/dev/null 2>&1
grep -Fq 'systemctl:reboot' "$KOX_STUB_LOG" \
    && ok "confirm: 'Confirm Reboot' -> systemctl reboot" || bad "confirm reboot proceeds"
head -1 "$KOX_STUB_FUZZEL_IN" | grep -Fq '✕  Cancel' \
    && ok "confirm: Cancel listed first" || bad "confirm: Cancel first (got: $(head -1 "$KOX_STUB_FUZZEL_IN"))"
printf '✕  Cancel\n' > "$KOX_STUB_FUZZEL_OUT"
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
grep -Fq 'safe_bind(mainMod .. " + Space", hl.dsp.exec_cmd(home .. "/.local/bin/kox-menu root"))' \
    "$ROOT/.config/hypr/bindings.lua" \
    && grep -Fq 'safe_bind(mainMod .. " + ALT + Space", hl.dsp.exec_cmd("cachy-launcher"))' \
    "$ROOT/.config/hypr/bindings.lua" \
    && ok "chords swapped: Super+Space=KOX menu, Super+Alt+Space=app launcher" || bad "chord swap lines"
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

# ---- Hotfix regressions (2026-12-27): zero-rows incident ----------------------
# Root cause was --prompt-only on list menus (fuzzel discards stdin,
# --lines=0). Fixtures above stub fuzzel and cannot see flag semantics,
# so these guard the flag, the default path, parity, and id integrity.

# (a) --prompt-only guard: list menus must use --prompt; only the
#     input-only askpass may keep --prompt-only.
guard_ok=1
for s in kox-menu kox-confirm kox-learn-keybinds kox-doctor-gui kox-install-set kox-view-log; do
    grep -q 'prompt-only' "$ROOT/.local/bin/$s" && guard_ok=0
done
[[ "$(grep -c 'prompt-only' "$ROOT/.local/bin/kox-sudo")" -eq 1 ]] || guard_ok=0
[[ $guard_ok -eq 1 ]] \
    && ok "hotfix guard: no --prompt-only in list menus (askpass only)" \
    || bad "hotfix guard: --prompt-only in a list menu"

export KOX_STUB_QUEUE="$WORK/fuzzel-queue"; : > "$KOX_STUB_QUEUE"
# (b) Default-path: KOX_MENU_DATA_DIR unset, fixture HOME like a real deploy.
FH="$WORK/home"
mkdir -p "$FH/.local/share/kox"
cp -a "$ROOT/.local/share/kox/menu.d" "$FH/.local/share/kox/"
cp -a "$ROOT/.local/share/kox/package-sets" "$FH/.local/share/kox/"
expected_rows=9   # ROOT_ENTRIES size (M3 unified tree)
: > "$KOX_STUB_QUEUE"
printf '󰀻   Apps\n' > "$KOX_STUB_FUZZEL_OUT"
env -u KOX_MENU_DATA_DIR HOME="$FH" PATH="$STUB:$ROOT/.local/bin:$PATH" \
    WAYLAND_DISPLAY=wayland-fake "$ROOT/.local/bin/kox-menu" root >/dev/null 2>&1
got_rows="$(grep -c . "$KOX_STUB_FUZZEL_IN" 2>/dev/null || echo 0)"
[[ "$got_rows" -eq "$expected_rows" && "$got_rows" -gt 0 ]] \
    && ok "default-path: unset env feeds fuzzel $got_rows root rows (expected $expected_rows)" \
    || bad "default-path row count (got $got_rows want $expected_rows)"

# (c) Every section non-empty on BOTH paths.
sec_ok=1
for s in style setup system learn install; do
    : > "$KOX_STUB_QUEUE"; : > "$KOX_STUB_FUZZEL_IN"
    run_menu section "$s" >/dev/null 2>&1
    grep -q . "$KOX_STUB_FUZZEL_IN" || sec_ok=0
    : > "$KOX_STUB_QUEUE"; : > "$KOX_STUB_FUZZEL_IN"
    env -u KOX_MENU_DATA_DIR HOME="$FH" PATH="$STUB:$ROOT/.local/bin:$PATH" \
        WAYLAND_DISPLAY=wayland-fake "$ROOT/.local/bin/kox-menu" section "$s" >/dev/null 2>&1
    grep -q . "$KOX_STUB_FUZZEL_IN" || sec_ok=0
done
[[ $sec_ok -eq 1 ]] \
    && ok "sections: style/setup/system/learn/install non-empty on both paths" \
    || bad "sections non-empty both paths"

# (d) Deploy parity + readability (where a deployed copy exists it must
#     hash-match the repo; repo files must be non-empty + readable).
parity_ok=1
for f in kox-menu kox-confirm kox-learn-keybinds kox-doctor-gui kox-install-set \
         kox-update-gui kox-view-log kox-notify-actions kox-sudo kox-caffeine; do
    [[ -s "$ROOT/.local/bin/$f" && -r "$ROOT/.local/bin/$f" ]] || parity_ok=0
    if [[ -e "$HOME/.local/bin/$f" ]]; then
        [[ "$(sha256sum < "$ROOT/.local/bin/$f")" == "$(sha256sum < "$HOME/.local/bin/$f")" ]] || parity_ok=0
    fi
done
for f in "$ROOT/.local/share/kox/menu.d/"*.txt "$ROOT/.local/share/kox/package-sets/"*.txt; do
    [[ -s "$f" && -r "$f" ]] || parity_ok=0
    rel="${f#$ROOT/.local/share/kox/}"
    if [[ -e "$HOME/.local/share/kox/$rel" ]]; then
        [[ "$(sha256sum < "$f")" == "$(sha256sum < "$HOME/.local/share/kox/$rel")" ]] || parity_ok=0
    fi
done
[[ $parity_ok -eq 1 ]] \
    && ok "deploy parity: repo files non-empty/readable; deployed copies hash-match" \
    || bad "deploy parity"

# (e) Id integrity: every data-file action-id resolves in the table.
id_ok=1
for id in $(grep -hE '^[^\#]' "$ROOT/.local/share/kox/menu.d/"*.txt | cut -d'|' -f2 | sort -u); do
    grep -Fq "[$id]=" "$ROOT/.local/bin/kox-menu" || id_ok=0
done
[[ $id_ok -eq 1 ]] \
    && ok "id integrity: every data-file id resolves in the action table" \
    || bad "id integrity"

# ---- M1 audit: every action-id reaches a defined stop point ----------------
# Dispatch-level stubs (kox-update-gui/kox-install-set included) so no
# real sibling script can bypass the sandbox; fuzzel OUT empty makes
# every confirm cancel and every preview stop at its first prompt.
printf '' > "$KOX_STUB_FUZZEL_OUT"
audit_ids="$(grep -oE '^\s+\[[a-z0-9.-]+\]=' "$ROOT/.local/bin/kox-menu" | tr -d ' []=' | sort -u)"
audit_fail=""
for id in $audit_ids; do
    before="$(wc -l < "$KOX_STUB_LOG")"
    run_menu exec "$id" >/dev/null 2>&1; rc=$?
    dispatched="$(tail -n +"$((before + 1))" "$KOX_STUB_LOG")"
    if (( rc != 0 )); then
        audit_fail="$audit_fail $id(rc=$rc)"
        continue
    fi
    case "$id" in
        system.logout|system.reboot|system.poweroff)
            # Defined stop = confirm cancelled: no destructive dispatch.
            [[ "$dispatched" != *"systemctl:"* && "$dispatched" != *"cachy-hyprctl:"* ]] \
                || audit_fail="$audit_fail $id(not-cancelled)" ;;
        appearance.scale)
            [[ "$dispatched" == *"kox-scale-picker:"* ]] \
                || audit_fail="$audit_fail $id(scale-not-picker:$dispatched)" ;;
        install.search)
            [[ "$dispatched" == *"kox-pkg-search:"* ]] \
                || audit_fail="$audit_fail $id(no-search:$dispatched)" ;;
        install.aursearch)
            [[ "$dispatched" == *"kox-aur-search:"* ]] \
                || audit_fail="$audit_fail $id(no-search:$dispatched)" ;;
        install.*)
            [[ "$dispatched" == *"kox-install-set:preview"* ]] \
                || audit_fail="$audit_fail $id(no-preview:$dispatched)" ;;
        *)
            [[ -n "$dispatched" ]] || audit_fail="$audit_fail $id(no-dispatch)" ;;
    esac
done
[[ -z "$audit_fail" ]] \
    && ok "M1 audit: all $(printf '%s' "$audit_ids" | wc -w) action-ids reach a defined stop point" \
    || bad "M1 audit failures:$audit_fail"

# ---- C21 hostile-script proof ---------------------------------------------------
# The M1 incident: a script resolving a mutating sibling by absolute
# path ($SELF_DIR/kox) bypasses PATH stubs, so env-scoping alone did
# not contain a real `kox update`. C21 requires dispatch-boundary
# resolution (bare names via PATH). Static guard + behavioural proof:
guard_ok=1
for s in kox-update-gui kox-install-set kox-pkg-search kox-aur-search; do
    if grep -q '\$SELF_DIR/kox' "$ROOT/.local/bin/$s"; then guard_ok=0; fi
done
[[ $guard_ok -eq 1 ]] \
    && ok "C21 static guard: no sibling-absolute dispatch in mutating entry points" \
    || bad "C21 static guard: \$SELF_DIR dispatch present"
# Behavioural: hostile entry point that execs an absolute sibling
# marker. Under the harness pattern (stub first on PATH) the stub must
# win and the marker must NOT appear; direct hostile invocation is
# the positive control proving the fixture can detect dispatch.
mkdir -p "$WORK/hostile"
cat > "$WORK/hostile/kox" <<EOF
#!/usr/bin/env bash
touch "$WORK/REAL_DISPATCH"
EOF
cat > "$WORK/hostile/kox-update-gui" <<EOF
#!/usr/bin/env bash
exec "$WORK/hostile/kox" update
EOF
chmod +x "$WORK/hostile/kox" "$WORK/hostile/kox-update-gui"
grep -Fq 'kox-update-gui:' "$KOX_STUB_LOG" >/dev/null 2>&1 || true
: > "$KOX_STUB_LOG"
run_menu exec system.update >/dev/null 2>&1
if [[ ! -e "$WORK/REAL_DISPATCH" ]] && grep -Fq 'kox-update-gui:' "$KOX_STUB_LOG"; then
    ok "C21 behavioural: stub wins dispatch, hostile sibling never runs"
else
    bad "C21 behavioural: hostile dispatch occurred"
fi
env PATH="$WORK/hostile:$PATH" kox-update-gui >/dev/null 2>&1
[[ -e "$WORK/REAL_DISPATCH" ]] \
    && ok "C21 control: direct hostile invocation DOES dispatch (detector works)" \
    || bad "C21 control: hostile marker missing"
rm -f "$WORK/REAL_DISPATCH"

# ---- Font picker (real script, fixture HOME) -----------------------------------
mkdir -p "$WORK/fonthome/.config/foot" "$WORK/fonthome/.config/fuzzel" "$WORK/fonthome/.config/kox/pickers"
printf '[main]\nfont=JetBrainsMono Nerd Font:size=9\n' > "$WORK/fonthome/.config/foot/foot.ini"
printf '[main]\nfont=JetBrainsMono Nerd Font:size=10\n' > "$WORK/fonthome/.config/fuzzel/fuzzel.ini"
cat > "$STUB/fc-list" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' 'DejaVu Sans' 'JetBrainsMono Nerd Font' 'Noto Sans'
EOF
chmod +x "$STUB/fc-list"
printf 'DejaVu Sans\n' > "$KOX_STUB_FUZZEL_OUT"
env HOME="$WORK/fonthome" PATH="$STUB:$ROOT/.local/bin:$PATH" WAYLAND_DISPLAY=wayland-fake \
    "$ROOT/.local/bin/kox-font-picker" >/dev/null 2>&1
grep -Fq 'font=DejaVu Sans:size=9' "$WORK/fonthome/.config/foot/foot.ini" \
    && grep -Fq 'font=DejaVu Sans:size=10' "$WORK/fonthome/.config/fuzzel/fuzzel.ini" \
    && [[ "$(cat "$WORK/fonthome/.config/kox/pickers/font")" == "DejaVu Sans" ]] \
    && ok "font-picker: family written to foot+fuzzel (sizes preserved), state recorded" \
    || bad "font-picker apply"

# ---- Live Hyprland signature discovery (stale runtime dir must lose) -----------
# Regression: a leftover Hyprland runtime dir sorted BEFORE the live one
# (..._1798357914 < ..._1798358067); `ls | head -1` handed Waybar the dead
# signature and disabled hyprland/workspaces. The resolver must require a
# live hyprland.lock PID (comm=Hyprland) + .socket.sock, not lexical order.
HT="$WORK/hyprtest"
mkdir -p "$HT/runtime/hypr/11cbc_111_stale" "$HT/runtime/hypr/11cbc_999_live" "$HT/bin"
for d in 11cbc_111_stale 11cbc_999_live; do
    python3 - "$HT/runtime/hypr/$d/.socket.sock" <<'PY'
import socket, sys
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.bind(sys.argv[1])
s.close()
PY
done
printf '999999\nwayland-fake\n' > "$HT/runtime/hypr/11cbc_111_stale/hyprland.lock"
python3 -c 'import ctypes,time; ctypes.CDLL(None).prctl(15,b"Hyprland",0,0,0); time.sleep(30)' &
ht_pid=$!
sleep 0.3  # let prctl(PR_SET_NAME) land before the lock PID is validated
printf '%s\nwayland-fake\n' "$ht_pid" > "$HT/runtime/hypr/11cbc_999_live/hyprland.lock"
cat > "$HT/bin/hyprctl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$HYPRLAND_INSTANCE_SIGNATURE"
EOF
chmod +x "$HT/bin/hyprctl"
ht_ok=1
for script in kox-waybar-autostart kox-scale cachy-hyprctl kox-panel-autostart; do
    def_line=$(grep -n '^live_hypr_sig() {' "$ROOT/.local/bin/$script" | head -1 | cut -d: -f1)
    use_line=$(grep -n 'live_hypr_sig' "$ROOT/.local/bin/$script" | grep -v ':live_hypr_sig() {' | head -1 | cut -d: -f1)
    [[ -n "$def_line" && -n "$use_line" && "$def_line" -lt "$use_line" ]] || ht_ok=0
    for env_sig in "" "11cbc_111_stale"; do
        got=$(env XDG_RUNTIME_DIR="$HT/runtime" PATH="$HT/bin:$PATH" \
            HYPRLAND_INSTANCE_SIGNATURE="$env_sig" bash -c '
                eval "$(sed -n "/^live_hypr_sig()/,/^}/p" "$1")"
                live_hypr_sig' _ "$ROOT/.local/bin/$script")
        [[ "$got" == "11cbc_999_live" ]] || ht_ok=0
    done
done
got_script=$(env XDG_RUNTIME_DIR="$HT/runtime" PATH="$HT/bin:$PATH" \
    HYPRLAND_INSTANCE_SIGNATURE="11cbc_111_stale" \
    "$ROOT/.local/bin/cachy-hyprctl" layers)
[[ "$got_script" == "11cbc_999_live" ]] || ht_ok=0
kill "$ht_pid" 2>/dev/null || true
wait "$ht_pid" 2>/dev/null || true
[[ $ht_ok -eq 1 ]] \
    && ok "hypr-sig: stale runtime dir ignored (live lock PID required) in all 4 consumers" \
    || bad "hypr-sig: stale signature picked or definition after use"

# ---- Drill-down prewarm: hidden fuzzel swap, Esc no-reopen, cleanup -----------
# Regression: fuzzel exits 2 on Esc; prewarm once treated any non-zero rc as
# "warm fuzzel dead" and reopened the section via fallback. Root and hidden
# fuzzel are separated by XDG_RUNTIME_DIR; the hidden one blocks on a FIFO
# until kox-menu feeds the section list (fd 9 must be closed in the child).
PWRT="$WORK/pwrt"
mkdir -p "$PWRT" "$WORK/pwstub"
python3 -c 'import socket,sys,time; s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1]); s.listen(8); time.sleep(30)' \
    "$PWRT/wayland-1" &
PW_SOCK_PID=$!
for _ in $(seq 1 50); do [[ -S "$PWRT/wayland-1" ]] && break; sleep 0.02; done
cat > "$WORK/pwstub/fuzzel" <<'EOF'
#!/usr/bin/env bash
printf 'fuzzel-args:%s\n' "$*" >> "$KOX_STUB_LOG"
if [[ "$XDG_RUNTIME_DIR" == "$KOX_TEST_RT" ]]; then
    cat >/dev/null
    printf '󰔎   Style\n'
    exit 0
fi
printf '%s\n' "$$" >> "$KOX_STUB_PW_PIDS"
cat > "$KOX_STUB_PW_IN"
if [[ -e "$KOX_STUB_PW_CHOICE" ]]; then
    cat "$KOX_STUB_PW_CHOICE"
    exit 0
fi
exit 2
EOF
chmod +x "$WORK/pwstub/fuzzel"
export KOX_TEST_RT="$PWRT"
export KOX_STUB_PW_IN="$WORK/pw-in"
export KOX_STUB_PW_CHOICE="$WORK/pw-choice"
export KOX_STUB_PW_PIDS="$WORK/pw-pids"
run_pw() {
    timeout 4 env PATH="$WORK/pwstub:$STUB:$ROOT/.local/bin:$PATH" \
        KOX_MENU_DATA_DIR="$WORK/menu.d" WAYLAND_DISPLAY=wayland-1 XDG_RUNTIME_DIR="$PWRT" \
        "$ROOT/.local/bin/kox-menu" root
}
pw_ok=1
# Cancel: exactly 2 fuzzel calls (root + warm), no fallback third menu.
: > "$KOX_STUB_LOG"; : > "$KOX_STUB_PW_IN"; : > "$KOX_STUB_PW_PIDS"; rm -f "$KOX_STUB_PW_CHOICE"
run_pw >/dev/null 2>&1; rc=$?
calls=$(grep -c '^fuzzel-args:' "$KOX_STUB_LOG")
grep -Fq 'Style › ' "$KOX_STUB_PW_IN" && grep -Fq 'Theme' "$KOX_STUB_PW_IN" \
    && [[ "$(grep -c . "$KOX_STUB_PW_IN")" -eq 6 ]] || pw_ok=0
[[ $rc -eq 0 && $calls -eq 2 ]] || pw_ok=0
[[ -z "$(find "$PWRT" -maxdepth 1 -name 'kox-menu-*')" ]] || pw_ok=0
# Selection: warm fuzzel output dispatches via the exact-line action table.
grep -F 'Theme' "$KOX_STUB_PW_IN" > "$KOX_STUB_PW_CHOICE"
: > "$KOX_STUB_LOG"; : > "$KOX_STUB_PW_IN"
run_pw >/dev/null 2>&1; rc=$?
calls=$(grep -c '^fuzzel-args:' "$KOX_STUB_LOG")
[[ $rc -eq 0 && $calls -eq 2 ]] || pw_ok=0
grep -Fq 'kox:theme' "$KOX_STUB_LOG" || pw_ok=0
[[ -z "$(find "$PWRT" -maxdepth 1 -name 'kox-menu-*')" ]] || pw_ok=0
while IFS= read -r p; do
    kill -0 "$p" 2>/dev/null && pw_ok=0
done < "$KOX_STUB_PW_PIDS"
kill "$PW_SOCK_PID" 2>/dev/null || true
wait "$PW_SOCK_PID" 2>/dev/null || true
PW_SOCK_PID=""
[[ $pw_ok -eq 1 ]] \
    && ok "prewarm: hidden fuzzel swap, Esc cancel no-reopen, action dispatch, cleanup" \
    || bad "prewarm (rc=$rc calls=$calls fed=$(wc -l < "$KOX_STUB_PW_IN"))"

printf '\nkox-menu fixtures: %s passed, %s failed\n' "$PASS" "$FAIL"
(( FAIL == 0 ))
