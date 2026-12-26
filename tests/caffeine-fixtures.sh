#!/usr/bin/env bash
# tests/caffeine-fixtures.sh — sandbox fixtures for v2.1 Phase 3.
#
# Stub holder + stub pkill on PATH; a real unix socket stands in for
# the Wayland socket. No live session is touched: the real C client's
# Wayland behaviour was VERIFIED live in Phase 1; here we verify the
# kox-caffeine lifecycle, the C build, and fail-closed paths.
set -u

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
KOX_CAF="$ROOT/.local/bin/kox-caffeine"
WORK="$(mktemp -d /tmp/kox-caffeine-fixtures.XXXXXX)"
PASS=0; FAIL=0
ok()  { PASS=$((PASS + 1)); printf '  [ok] %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf '  [FAIL] %s\n' "$1"; }

STUB="$WORK/stub-bin"
mkdir -p "$STUB" "$WORK/runtime" "$WORK/bin"
cat > "$STUB/inhibitor" <<'EOF'
#!/usr/bin/env bash
# Stub holder: mirrors the C client's contract — run until killed, or
# until the fake Wayland socket disappears.
printf 'spawned:%s\n' "$$" >> "$KOX_STUB_LOG"
while [[ -S "$KOX_STUB_SOCKET" ]]; do sleep 0.2; done
EOF
cat > "$STUB/pkill" <<'EOF'
#!/usr/bin/env bash
printf 'pkill:%s\n' "$*" >> "$KOX_STUB_LOG"
exit 0
EOF
chmod +x "$STUB/inhibitor" "$STUB/pkill"
export KOX_STUB_LOG="$WORK/stub.log"
SOCK="$WORK/wayland-fake"
python3 -c 'import socket,sys,time; s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1]); time.sleep(300)' "$SOCK" &
SOCK_PID=$!
for _ in $(seq 1 50); do [[ -S "$SOCK" ]] && break; sleep 0.2; done
export KOX_STUB_SOCKET="$SOCK"
: > "$KOX_STUB_LOG"

cleanup() {
    [[ -n "${SOCK_PID:-}" ]] && kill "$SOCK_PID" 2>/dev/null
    if [[ -r "$WORK/runtime/caffeine.pid" ]]; then
        kill "$(cat "$WORK/runtime/caffeine.pid")" 2>/dev/null
    fi
    if [[ "${KEEP_FIXTURES:-0}" == "1" ]]; then
        printf 'fixtures kept at %s\n' "$WORK"
    else
        rm -rf "$WORK"
    fi
}
trap cleanup EXIT

run_caf() { # run_caf <args...> — kox-caffeine in the fixture env
    env PATH="$STUB:$PATH" \
        XDG_RUNTIME_DIR="$WORK/xdg" \
        KOX_CAFFEINE_RUNTIME_DIR="$WORK/runtime" \
        KOX_CAFFEINE_INHIBITOR="$STUB/inhibitor" \
        WAYLAND_DISPLAY=wayland-fake \
        "$KOX_CAF" "$@"
}

printf 'kox-caffeine fixtures (sandbox)\n'

# ---- status default off -------------------------------------------------
out="$(run_caf status)"; [[ "$out" == "off" ]] \
    && ok "status default: off" || bad "status default (got: $out)"
out="$(run_caf status --json)"
[[ "$out" == *'"text":""'* && "$out" == *'"tooltip":"Stay awake: OFF"'* ]] \
    && ok "status --json off: empty text + OFF tooltip" || bad "status --json off (got: $out)"

# ---- on: state, holder, pid file, signal, json --------------------------
run_caf on >/dev/null 2>&1 \
    && ok "on: exit 0" || bad "on: exit 0"
[[ "$(cat "$WORK/runtime/caffeine.state" 2>/dev/null)" == "on" ]] \
    && ok "on: state file = on" || bad "on: state file = on"
pid1="$(cat "$WORK/runtime/caffeine.pid" 2>/dev/null)"
[[ "$pid1" =~ ^[0-9]+$ ]] && kill -0 "$pid1" 2>/dev/null \
    && ok "on: holder spawned, pid alive" || bad "on: holder spawned"
grep -Fq 'pkill:-RTMIN+10 -x waybar' "$KOX_STUB_LOG" \
    && ok "on: SIGRTMIN+10 sent to waybar" || bad "on: SIGRTMIN+10 sent"
out="$(run_caf status)"; [[ "$out" == "on" ]] \
    && ok "status on: prints on" || bad "status on (got: $out)"
out="$(run_caf status --json)"
[[ "$out" == *'"class":"caffeine-on"'* && "$out" == *'☕'* ]] \
    && ok "status --json on: caffeine-on class + glyph" || bad "status --json on (got: $out)"

# ---- on idempotent -------------------------------------------------------
run_caf on >/dev/null 2>&1
pid2="$(cat "$WORK/runtime/caffeine.pid" 2>/dev/null)"
[[ "$pid1" == "$pid2" ]] \
    && ok "on idempotent: same holder pid" || bad "on idempotent (pid1=$pid1 pid2=$pid2)"

# ---- off: holder killed, state off, signal, idempotent -------------------
run_caf off >/dev/null 2>&1 \
    && ok "off: exit 0" || bad "off: exit 0"
sleep 0.5
kill -0 "$pid1" 2>/dev/null && bad "off: holder killed" || ok "off: holder killed"
[[ "$(cat "$WORK/runtime/caffeine.state")" == "off" && ! -e "$WORK/runtime/caffeine.pid" ]] \
    && ok "off: state off, pid cleared" || bad "off: state off, pid cleared"
run_caf off >/dev/null 2>&1 \
    && ok "off idempotent: exit 0" || bad "off idempotent"

# ---- toggle flips both ways ----------------------------------------------
run_caf toggle >/dev/null 2>&1
[[ "$(cat "$WORK/runtime/caffeine.state")" == "on" ]] \
    && ok "toggle off->on" || bad "toggle off->on"
run_caf toggle >/dev/null 2>&1
[[ "$(cat "$WORK/runtime/caffeine.state")" == "off" ]] \
    && ok "toggle on->off" || bad "toggle on->off"

# ---- stale PID sweep -------------------------------------------------------
sleep 0.1
printf '999999\n' > "$WORK/runtime/caffeine.pid"
printf 'on\n' > "$WORK/runtime/caffeine.state"
out="$(run_caf status)"
[[ "$out" == "off" && "$(cat "$WORK/runtime/caffeine.state")" == "off" ]] \
    && ok "stale sweep: dead holder -> status off, state rewritten" \
    || bad "stale sweep (out=$out)"

# ---- fail-closed: no Wayland display --------------------------------------
out="$(env -u WAYLAND_DISPLAY PATH="$STUB:$PATH" \
    XDG_RUNTIME_DIR="$WORK/xdg" KOX_CAFFEINE_RUNTIME_DIR="$WORK/runtime" \
    KOX_CAFFEINE_INHIBITOR="$STUB/inhibitor" "$KOX_CAF" on 2>&1)"; rc=$?
[[ $rc -eq 1 && "$out" == *"fail-closed"* && "$(cat "$WORK/runtime/caffeine.state")" == "off" ]] \
    && ok "fail-closed: no WAYLAND_DISPLAY -> exit 1, state off, clear error" \
    || bad "fail-closed no-display (rc=$rc out=$out)"

# ---- fail-closed: no mechanism available ------------------------------------
out="$(env PATH="$STUB:$PATH" \
    XDG_RUNTIME_DIR="$WORK/xdg" KOX_CAFFEINE_RUNTIME_DIR="$WORK/runtime" \
    KOX_CAFFEINE_INHIBITOR=none KOX_CAFFEINE_BIN_DIR="$WORK/bin" \
    WAYLAND_DISPLAY=wayland-fake "$KOX_CAF" on 2>&1)"; rc=$?
# systemd-inhibit exists on this host, so the fallback may legitimately
# succeed; accept either (both are sanctioned mechanisms) but require
# state/holder consistency either way.
st="$(cat "$WORK/runtime/caffeine.state")"
if [[ $rc -eq 0 && "$st" == "on" ]]; then
    ok "mechanism fallback: systemd-inhibit path engaged (rc=0, state on)"
    run_caf off >/dev/null 2>&1
else
    [[ $rc -eq 1 && "$st" == "off" ]] \
        && ok "fail-closed: no mechanism -> exit 1, state off" \
        || bad "no-mechanism consistency (rc=$rc st=$st)"
fi

# ---- session-liveness: socket dies -> holder exits -> status sweeps off ----
run_caf on >/dev/null 2>&1
kill "$SOCK_PID" 2>/dev/null; SOCK_PID=""
rm -f "$SOCK"
hp="$(cat "$WORK/runtime/caffeine.pid")"
i=0
while kill -0 "$hp" 2>/dev/null && (( i < 40 )); do sleep 0.25; i=$((i + 1)); done
kill -0 "$hp" 2>/dev/null && bad "self-check: holder exits when socket dies" \
    || ok "self-check: holder exits when socket dies"
out="$(run_caf status)"
[[ "$out" == "off" ]] \
    && ok "self-check: status sweeps to off after holder death" \
    || bad "self-check sweep (out=$out)"
kill "$hp" 2>/dev/null; rm -f "$WORK/runtime/caffeine.pid"

# ---- C client builds in sandbox ---------------------------------------------
if command -v gcc >/dev/null 2>&1 && command -v wayland-scanner >/dev/null 2>&1 \
   && command -v pkg-config >/dev/null 2>&1; then
    env KOX_CAFFEINE_BIN_DIR="$WORK/bin" \
        KOX_CAFFEINE_SRC_DIR="$ROOT/.local/share/kox/caffeine" \
        XDG_RUNTIME_DIR="$WORK/xdg" KOX_CAFFEINE_RUNTIME_DIR="$WORK/runtime" \
        "$KOX_CAF" status >/dev/null 2>&1   # status must not build; build via on below
    # Drive the builder through `on` with a stub-seamed runtime but the
    # REAL build path: hide the stub inhibitor, fake a display env; the
    # C client will fail to connect (no server) -> fail-closed, but the
    # binary must exist afterwards.
    env PATH="$STUB:$PATH" \
        KOX_CAFFEINE_BIN_DIR="$WORK/bin" \
        KOX_CAFFEINE_SRC_DIR="$ROOT/.local/share/kox/caffeine" \
        XDG_RUNTIME_DIR="$WORK/xdg" KOX_CAFFEINE_RUNTIME_DIR="$WORK/runtime" \
        WAYLAND_DISPLAY=wayland-fake "$KOX_CAF" on >/dev/null 2>&1
    if [[ -x "$WORK/bin/kox-inhibit" ]]; then
        ok "C client: builds via kox-caffeine build path"
        out="$(env -u WAYLAND_DISPLAY "$WORK/bin/kox-inhibit" 2>&1)"; rc=$?
        [[ $rc -ne 0 ]] && ok "C client: no display -> nonzero exit (fail-closed)" \
            || bad "C client no-display exit (rc=$rc)"
    else
        bad "C client: builds via kox-caffeine build path"
    fi
    run_caf off >/dev/null 2>&1
else
    ok "C client build SKIPPED (toolchain absent in sandbox)"
fi

printf '\nkox-caffeine fixtures: %s passed, %s failed\n' "$PASS" "$FAIL"
(( FAIL == 0 ))
