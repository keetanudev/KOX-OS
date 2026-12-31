#!/usr/bin/env bash
# tests/pika/test_package_sets_guard.sh — Phase 8 F5/Q4 guard.
#
# kox-install-set stays pacman-only this phase; on Pika it must exit 1 with a
# clear "not ported to Pika yet" message BEFORE any pacman call. Arch must
# still pass through to pacman -Si + kox-run-visible. Controlled PATH with
# stubbed pacman/kox-run-visible; no real package manager or terminal.
set -u

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
TOOL="$ROOT/.local/bin/kox-install-set"
FIX="$ROOT/tests/pika/fixtures"
BASH_BIN="$(command -v bash)"

WORK="$(mktemp -d)"
trap 'rm -rf -- "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS + 1)); printf '  [ok] %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf '  [FAIL] %s\n' "$1"; }

CTRL="$WORK/ctrl"; mkdir -p "$CTRL" "$WORK/home" "$WORK/rt"
for tool in tr grep cut head cat id dirname mkdir; do
    ln -s "$(command -v "$tool")" "$CTRL/$tool" 2>/dev/null || true
done
: > "$WORK/pacman.log"
cat > "$CTRL/pacman" <<'EOF'
#!/bin/sh
printf 'pacman %s\n' "$*" >> "$KOX_PACMAN_LOG"
exit 0
EOF
cat > "$CTRL/kox-run-visible" <<'EOF'
#!/bin/sh
printf 'kox-run-visible %s\n' "$*" >> "$KOX_PACMAN_LOG"
exit 0
EOF
chmod +x "$CTRL/pacman" "$CTRL/kox-run-visible"

run_tool() { # <out-file> <env assignments...> -- args...
    local out=$1; shift
    env -i PATH="$CTRL" HOME="$WORK/home" XDG_RUNTIME_DIR="$WORK/rt" \
        KOX_RUNTIME_DIR="$WORK/rt/kox" KOX_PACMAN_LOG="$WORK/pacman.log" \
        KOX_PACKAGE_SETS_DIR="$ROOT/.local/share/kox/package-sets" \
        "$@" "$BASH_BIN" "$TOOL" install media > "$out" 2>&1
}

printf '%s\n' 'test_package_sets_guard: Pika refuses before pacman'

: > "$WORK/pacman.log"
run_tool "$WORK/override.out" KOX_DISTRO_OVERRIDE=pika
rc=$?
if [[ $rc -eq 1 ]] && grep -q "not ported to Pika yet" "$WORK/override.out" && [[ ! -s "$WORK/pacman.log" ]]; then
    ok "KOX_DISTRO_OVERRIDE=pika -> rc=1, clear message, zero pacman calls"
else
    bad "override guard (rc=$rc out=$(cat "$WORK/override.out") pacman=$(cat "$WORK/pacman.log"))"
fi

: > "$WORK/pacman.log"
run_tool "$WORK/pikaos.out" KOX_OS_RELEASE="$FIX/os-release/pikaos" KOX_ARTIX_RELEASE="$WORK/no-artix"
rc=$?
if [[ $rc -eq 1 ]] && grep -q "not ported to Pika yet" "$WORK/pikaos.out" && [[ ! -s "$WORK/pacman.log" ]]; then
    ok "ID=pikaos fixture -> rc=1, zero pacman calls"
else
    bad "pikaos guard (rc=$rc)"
fi

: > "$WORK/pacman.log"
mkdir -p "$WORK/pikbin"
printf '#!/bin/sh\nexit 0\n' > "$WORK/pikbin/pikman"; chmod +x "$WORK/pikbin/pikman"
# Add the pikman stub dir to PATH for this one case via an extra PATH assignment
# after the base env: env applies the last PATH value, so rebuild through a
# wrapper assignment is awkward; instead copy pikman into CTRL for this case.
cp "$WORK/pikbin/pikman" "$CTRL/pikman"
run_tool "$WORK/debian.out" KOX_OS_RELEASE="$FIX/os-release/debian" KOX_ARTIX_RELEASE="$WORK/no-artix"
rc=$?
if [[ $rc -eq 1 ]] && grep -q "not ported to Pika yet" "$WORK/debian.out" && [[ ! -s "$WORK/pacman.log" ]]; then
    ok "ID=debian + pikman on PATH -> pika heuristic -> rc=1, zero pacman calls"
else
    bad "debian+pikman guard (rc=$rc out=$(cat "$WORK/debian.out"))"
fi
rm -f "$CTRL/pikman"

printf '%s\n' 'test_package_sets_guard: Arch still passes through'
: > "$WORK/pacman.log"
run_tool "$WORK/arch.out" KOX_OS_RELEASE="$FIX/os-release/arch" KOX_ARTIX_RELEASE="$WORK/no-artix"
rc=$?
if [[ $rc -eq 0 ]] && grep -q '^pacman -Si' "$WORK/pacman.log" && grep -q 'kox-run-visible.*sudo pacman -S' "$WORK/pacman.log"; then
    ok "arch fixture -> pacman -Si probes + visible sudo pacman -S install, rc=0"
else
    bad "arch pass-through (rc=$rc log=$(cat "$WORK/pacman.log") out=$(cat "$WORK/arch.out"))"
fi

printf 'test_package_sets_guard: pass=%s fail=%s\n' "$PASS" "$FAIL"
exit $(( FAIL > 0 ))
