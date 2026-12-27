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
  printf 'Search everything…\\n'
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

printf '\nsmoke: %s passed, %s failed\n' "$PASS" "$FAIL"
(( FAIL == 0 ))
