#!/usr/bin/env bash
# tests/sudo-fixtures.sh — sandbox fixtures for v2.1 Phase 2 (kox-sudo).
#
# Everything runs under mktemp with stub sudo/fuzzel/notify-send first
# on PATH. The stub sudo only logs its argv (+ whether SUDO_ASKPASS was
# set) and exits 0 (or 1 when $WORK/sudo-fail exists). NO live sudo is
# ever invoked, no root, no network, no real session. The loop's
# session-liveness check is exercised against a real unix socket held
# by a python one-liner in the sandbox.
set -u

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
KOX_SUDO="$ROOT/.local/bin/kox-sudo"
WORK="$(mktemp -d /tmp/kox-sudo-fixtures.XXXXXX)"
PASS=0
FAIL=0
ok()  { PASS=$((PASS + 1)); printf '  [ok] %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf '  [FAIL] %s\n' "$1"; }
expect() { # expect <name> <condition...>
    local name="$1"; shift
    if "$@" >/dev/null 2>&1; then ok "$name"; else bad "$name"; fi
}

STUB="$WORK/stub-bin"
mkdir -p "$STUB" "$WORK/xdg/kox" "$WORK/runtime"
cat > "$STUB/sudo" <<'EOF'
#!/usr/bin/env bash
printf 'sudo-argv:%s askpass=%s\n' "$*" "${SUDO_ASKPASS:-<unset>}" >> "$KOX_STUB_LOG"
[[ -e "$KOX_STUB_FAILFILE" ]] && exit 1
exit 0
EOF
cat > "$STUB/fuzzel" <<'EOF'
#!/usr/bin/env bash
[[ -e "$KOX_STUB_FUZZEL_FAIL" ]] && exit 1
cat "$KOX_STUB_FUZZEL_OUT" 2>/dev/null
EOF
cat > "$STUB/notify-send" <<'EOF'
#!/usr/bin/env bash
printf 'notify:%s\n' "$*" >> "$KOX_STUB_LOG"
exit 0
EOF
chmod +x "$STUB"/sudo "$STUB"/fuzzel "$STUB"/notify-send

export KOX_STUB_LOG="$WORK/stub.log"
# (socket wait inserted after SOCK_PID spawn below)
export KOX_STUB_FAILFILE="$WORK/sudo-fail"
export KOX_STUB_FUZZEL_OUT="$WORK/fuzzel-out"
export KOX_STUB_FUZZEL_FAIL="$WORK/fuzzel-fail"
: > "$KOX_STUB_LOG"; : > "$KOX_STUB_FUZZEL_OUT"

# Fake Wayland socket held by python (liveness marker for the loop).
SOCK="$WORK/wayland-test"
python3 -c 'import socket,sys,time; s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1]); time.sleep(300)' "$SOCK" &
SOCK_PID=$!
# Wait for the socket to exist before any arm (loop self-check races it).
for _ in $(seq 1 50); do [[ -S "$SOCK" ]] && break; sleep 0.2; done

cleanup() {
    [[ -n "${SOCK_PID:-}" ]] && kill "$SOCK_PID" 2>/dev/null
    # Reap any fixture loop under this sandbox runtime.
    if [[ -r "$WORK/runtime/sudo-loop.pid" ]]; then
        kill "$(cat "$WORK/runtime/sudo-loop.pid")" 2>/dev/null
    fi
    if [[ "${KEEP_FIXTURES:-0}" == "1" ]]; then
        printf 'fixtures kept at %s\n' "$WORK"
    else
        rm -rf "$WORK"
    fi
}
trap cleanup EXIT

run_sudo() { # run_sudo <args...> — kox-sudo in the fixture env
    env PATH="$STUB:$PATH" \
        XDG_RUNTIME_DIR="$WORK/xdg" \
        KOX_SUDO_RUNTIME_DIR="$WORK/runtime" \
        KOX_SUDO_INTERVAL=1 \
        KOX_SUDO_WAYLAND_SOCKET="$SOCK" \
        WAYLAND_DISPLAY=wayland-test \
        "$KOX_SUDO" "$@"
}

pid_alive() { # pid_alive <pidfile>
    local pid
    pid="$(cat "$1" 2>/dev/null)" || return 1
    [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null
}

printf 'kox-sudo fixtures (sandbox, stub sudo — no live sudo)\n'

# ---- arm (session) + status session -----------------------------------
run_sudo arm session >/dev/null 2>&1 \
    && ok "arm session: exit 0" || bad "arm session: exit 0"
expect "arm session: state file until=session" \
    grep -qx 'until=session' "$WORK/runtime/sudo.state"
expect "arm session: loop pid alive" pid_alive "$WORK/runtime/sudo-loop.pid"
expect "arm: sudo -A -v invoked with SUDO_ASKPASS=kox-sudo" \
    grep -Fq "sudo-argv:-A -v askpass=$KOX_SUDO" "$KOX_STUB_LOG"
out="$(run_sudo status)"; [[ "$out" == "∞" ]] \
    && ok "status session: prints ∞" || bad "status session: prints ∞ (got: $out)"
out="$(run_sudo status --json)"
[[ "$out" == *'"class":"session"'* ]] \
    && ok "status --json session: class session" || bad "status --json session (got: $out)"

# ---- arm 1 minute: MM:SS + low class ----------------------------------
run_sudo arm 1 >/dev/null 2>&1
out="$(run_sudo status)"
[[ "$out" =~ ^0[01]:[0-5][0-9]$ ]] \
    && ok "status timed: MM:SS format ($out)" || bad "status timed MM:SS (got: $out)"
out="$(run_sudo status --json)"
[[ "$out" == *'"class":"low"'* ]] \
    && ok "status --json timed<2min: class low" || bad "status --json low (got: $out)"

# ---- arm rejects bad args ----------------------------------------------
run_sudo arm 0 >/dev/null 2>&1; [[ $? -eq 2 ]] \
    && ok "arm 0: exit 2" || bad "arm 0: exit 2"
run_sudo arm bogus >/dev/null 2>&1; [[ $? -eq 2 ]] \
    && ok "arm bogus: exit 2" || bad "arm bogus: exit 2"

# ---- failed authentication leaves no state -----------------------------
touch "$KOX_STUB_FAILFILE"
run_sudo disarm >/dev/null 2>&1
run_sudo arm session >/dev/null 2>&1; rc=$?
rm -f "$KOX_STUB_FAILFILE"
[[ $rc -ne 0 && ! -e "$WORK/runtime/sudo.state" ]] \
    && ok "arm auth-fail: nonzero exit, no state" || bad "arm auth-fail (rc=$rc)"

# ---- disarm: loop killed, sudo -K logged, state cleared, idempotent ---
run_sudo arm session >/dev/null 2>&1
run_sudo disarm >/dev/null 2>&1 \
    && ok "disarm: exit 0" || bad "disarm: exit 0"
sleep 1
[[ ! -e "$WORK/runtime/sudo.state" && ! -e "$WORK/runtime/sudo-loop.pid" ]] \
    && ok "disarm: state+pid cleared" || bad "disarm: state+pid cleared"
expect "disarm: sudo -K invoked" grep -Fq 'sudo-argv:-K' "$KOX_STUB_LOG"
out="$(run_sudo status)"; [[ "$out" == "off" ]] \
    && ok "status off: prints off" || bad "status off (got: $out)"
out="$(run_sudo status --json)"
[[ "$out" == *'"class":"off"'* && "$out" == *'"text":""'* ]] \
    && ok "status --json off: empty text, class off" || bad "status --json off (got: $out)"
run_sudo disarm >/dev/null 2>&1 \
    && ok "disarm idempotent: second disarm exit 0" || bad "disarm idempotent"

# ---- loop self-check: dead session kills the loop ----------------------
run_sudo arm session >/dev/null 2>&1
LOOP_PID="$(cat "$WORK/runtime/sudo-loop.pid")"
kill "$SOCK_PID" 2>/dev/null; SOCK_PID=""
rm -f "$SOCK"
i=0
while kill -0 "$LOOP_PID" 2>/dev/null && (( i < 50 )); do sleep 0.2; i=$((i + 1)); done
if kill -0 "$LOOP_PID" 2>/dev/null; then
    bad "loop self-check: exits when Wayland socket dies"
else
    ok "loop self-check: exits when Wayland socket dies"
fi
[[ ! -e "$WORK/runtime/sudo.state" ]] \
    && ok "loop self-check: state cleared on exit" || bad "loop self-check: state cleared"

# Restore the socket for remaining tests.
python3 -c 'import socket,sys,time; s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1]); time.sleep(300)' "$SOCK" &
SOCK_PID=$!
for _ in $(seq 1 50); do [[ -S "$SOCK" ]] && break; sleep 0.2; done

# ---- askpass: fail-closed without Wayland, success with stub fuzzel ----
out="$(env -u WAYLAND_DISPLAY PATH="$STUB:$PATH" "$KOX_SUDO" askpass 2>/dev/null)"; rc=$?
[[ $rc -eq 1 && -z "$out" ]] \
    && ok "askpass fail-closed: no WAYLAND_DISPLAY -> exit 1, empty stdout" \
    || bad "askpass fail-closed (rc=$rc out='$out')"
printf 'secretpw\n' > "$KOX_STUB_FUZZEL_OUT"
out="$(env PATH="$STUB:$PATH" WAYLAND_DISPLAY=wayland-test "$KOX_SUDO" askpass 2>/dev/null)"; rc=$?
[[ $rc -eq 0 && "$out" == "secretpw" ]] \
    && ok "askpass success: stub fuzzel password on stdout" || bad "askpass success (rc=$rc)"
touch "$KOX_STUB_FUZZEL_FAIL"
out="$(env PATH="$STUB:$PATH" WAYLAND_DISPLAY=wayland-test "$KOX_SUDO" askpass 2>/dev/null)"; rc=$?
rm -f "$KOX_STUB_FUZZEL_FAIL"
[[ $rc -eq 1 && -z "$out" ]] \
    && ok "askpass fail-closed: fuzzel failure -> exit 1, empty stdout" \
    || bad "askpass fuzzel-fail (rc=$rc)"

# ---- picker mapping -----------------------------------------------------
printf '15 minutes\n' > "$KOX_STUB_FUZZEL_OUT"
run_sudo picker >/dev/null 2>&1
now="$(date +%s)"; until="$(grep -m1 '^until=' "$WORK/runtime/sudo.state" 2>/dev/null | cut -d= -f2-)"
if [[ "$until" =~ ^[0-9]+$ ]] && (( until > now + 780 && until <= now + 900 )); then
    ok "picker '15 minutes': armed ~15 min"
else
    bad "picker '15 minutes' (until=$until now=$now)"
fi
printf 'Disable\n' > "$KOX_STUB_FUZZEL_OUT"
run_sudo picker >/dev/null 2>&1
[[ ! -e "$WORK/runtime/sudo.state" ]] \
    && ok "picker 'Disable': disarmed" || bad "picker 'Disable': disarmed"
before="$(wc -l < "$KOX_STUB_LOG")"
touch "$KOX_STUB_FUZZEL_FAIL"
run_sudo picker >/dev/null 2>&1; rc=$?
rm -f "$KOX_STUB_FUZZEL_FAIL"
after="$(wc -l < "$KOX_STUB_LOG")"
[[ $rc -eq 0 && "$before" -eq "$after" && ! -e "$WORK/runtime/sudo.state" ]] \
    && ok "picker cancel (Esc): exit 0, no sudo calls, no state" \
    || bad "picker cancel (rc=$rc)"
printf 'garbage line\n' > "$KOX_STUB_FUZZEL_OUT"
run_sudo picker >/dev/null 2>&1
[[ ! -e "$WORK/runtime/sudo.state" ]] \
    && ok "picker unknown line: no-op" || bad "picker unknown line: no-op"

# ---- D2 drop-in: validate + idempotency + content ----------------------
DROPIN_DIR="$WORK/sudoers.d"
DROPIN_FILE="$DROPIN_DIR/kox-timestamp-global"
run_dropin() {
    env KOX_SUDO_DROPIN_DIR="$DROPIN_DIR" KOX_SUDO_DROPIN_FILE="$DROPIN_FILE" \
        "$KOX_SUDO" dropin-install >/dev/null 2>&1
}
run_dropin && ok "dropin-install: exit 0" || bad "dropin-install: exit 0"
expect "dropin: exact content" \
    grep -qx 'Defaults timestamp_type=global' "$DROPIN_FILE"
if command -v visudo >/dev/null 2>&1; then
    visudo -cf "$DROPIN_FILE" >/dev/null 2>&1 \
        && ok "dropin: visudo -cf validates" || bad "dropin: visudo -cf validates"
fi
run_dropin && ok "dropin-install idempotent: second run exit 0" \
    || bad "dropin-install idempotent"
nfiles="$(find "$DROPIN_DIR" -name 'kox-timestamp-global' | wc -l)"
[[ "$nfiles" -eq 1 ]] && grep -c . "$DROPIN_FILE" >/dev/null \
    && ok "dropin idempotent: exactly one file, one line" \
    || bad "dropin idempotent: one file"
# Invalid pre-existing content is replaced only after validation of the
# NEW content; simulate a bad existing file then reinstall.
rm -f "$DROPIN_FILE"; printf 'Defaults timestamp_type=bogus!!\n' > "$DROPIN_FILE"
run_dropin >/dev/null 2>&1
expect "dropin: reinstall repairs content" \
    grep -qx 'Defaults timestamp_type=global' "$DROPIN_FILE"

# ---- doctor row 20-sudo-safety (tests/check.sh, all contexts sampled) --
doctor_line() { # doctor_line <context> -> the 20-sudo-safety output line
    env HOME="$WORK/home" \
        KOX_SUDO_STATE_DIR="$WORK/docstate" \
        KOX_SUDO_DROPIN_FILE="${DOCTOR_DROPIN:-$WORK/no-dropin}" \
        KOX_SUDO_WAYLAND_SOCKET="$SOCK" \
        bash "$ROOT/tests/check.sh" "$1" 2>/dev/null | grep '20-sudo-safety' || true
}
mkdir -p "$WORK/docstate" "$WORK/home"
rm -f "$WORK/docstate/sudo.state" "$WORK/docstate/sudo-loop.pid"

line="$(doctor_line doctor)"
[[ "$line" == *"[WARN] 20-sudo-safety"*dropin-missing* ]] \
    && ok "doctor row: missing drop-in -> WARN" || bad "doctor row WARN (got: $line)"

DOCTOR_DROPIN="$DROPIN_FILE"
line="$(doctor_line doctor)"
[[ "$line" == *"[PASS] 20-sudo-safety"* ]] \
    && ok "doctor row: valid drop-in, no state -> PASS" || bad "doctor row PASS (got: $line)"

printf '999999\n' > "$WORK/docstate/sudo-loop.pid"
printf 'until=session\n' > "$WORK/docstate/sudo.state"
line="$(doctor_line doctor)"
[[ "$line" == *"[FAIL] 20-sudo-safety"*stale-state-no-live-loop* ]] \
    && ok "doctor row: stale state, dead loop -> FAIL" || bad "doctor row orphan FAIL (got: $line)"

line="$(doctor_line dry-run)"
[[ "$line" == *"[SKIP] 20-sudo-safety"* ]] \
    && ok "doctor row: dry-run context -> SKIP (policy)" || bad "doctor row dry-run SKIP (got: $line)"
rm -f "$WORK/docstate/sudo.state" "$WORK/docstate/sudo-loop.pid"

printf '\nkox-sudo fixtures: %s passed, %s failed\n' "$PASS" "$FAIL"
(( FAIL == 0 ))
