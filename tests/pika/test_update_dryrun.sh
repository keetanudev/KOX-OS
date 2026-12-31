#!/usr/bin/env bash
# tests/pika/test_update_dryrun.sh — `kox update --dry-run` plan fixtures.
#
# Controlled PATH (coreutils + real git for the presence check + fixture
# pikman) under env -i: no real sudo/pacman/pikman/apt can execute. The fake
# repo's .git is an empty directory (NOT a valid repo) and its install.sh
# would create a marker file if run, so a passing run also proves the dry-run
# executed nothing. The arch plan is diffed byte-for-byte (after [dry-run]
# prefix stripping and repo-path normalization) against the Phase 0 golden
# trace in docs/audit/golden-arch-update.commands.txt.
set -u

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
KOX="$ROOT/.local/bin/kox"
FIX="$ROOT/tests/pika/fixtures"
GOLDEN="$ROOT/docs/audit/golden-arch-update.commands.txt"
GOLDEN_PIKA="$ROOT/docs/audit/golden-pika-update.commands.txt"
BASH_BIN="$(command -v bash)"

WORK="$(mktemp -d)"
cleanup() {
    if [[ "${KEEP_FIXTURES:-0}" == "1" ]]; then
        printf 'fixtures kept at %s\n' "$WORK"
    else
        rm -rf -- "$WORK"
    fi
}
trap cleanup EXIT

PASS=0; FAIL=0
ok()  { PASS=$((PASS + 1)); printf '  [ok] %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf '  [FAIL] %s\n' "$1"; }
contains() { # contains <file> <needle> <label>
    if grep -Fq "$2" "$1"; then ok "$3"; else bad "$3 (missing: $2)"; fi
}
not_contains() { # not_contains <file> <needle> <label>
    if grep -Fq "$2" "$1"; then bad "$3 (unexpected: $2)"; else ok "$3"; fi
}

CTRL="$WORK/ctrl"; mkdir -p "$CTRL" "$WORK/home" "$WORK/repo/.git"
for tool in tr sed stat mkdir mktemp mv dirname rm grep git; do
    ln -s "$(command -v "$tool")" "$CTRL/$tool"
done
cat > "$WORK/repo/install.sh" <<'STUB'
#!/bin/sh
touch "$KOX_REPO/.install-ran"
STUB
chmod +x "$WORK/repo/install.sh"

LAST_RC=1
run_update() { # <name> <override> <pikman-fixture-dir|\"\"> [extra-env assignments...]
    local name=$1 ov=$2 pik=$3; shift 3
    local path="$CTRL"
    [[ -n "$pik" ]] && path="$CTRL:$FIX/$pik"
    : > "$WORK/mock-$name.log"
    env -i PATH="$path" HOME="$WORK/home" \
        XDG_CACHE_HOME="$WORK/cache-$name" \
        KOX_REPO="$WORK/repo" KOX_COLOR=never \
        KOX_DISTRO_OVERRIDE="$ov" KOX_MOCK_LOG="$WORK/mock-$name.log" \
        "$@" "$BASH_BIN" "$KOX" update --dry-run \
        > "$WORK/$name.out" 2>&1
    LAST_RC=$?
}

plan_lines() { # <out-file> -> normalized planned commands, one per line
    grep -F '[dry-run]' "$1" \
        | sed -E 's/^.*\[dry-run\][[:space:]]*//' \
        | sed "s#$WORK/repo#\$KOX_REPO#g" || true
}

printf '%s\n' 'test_update_dryrun: arch plan == Phase 0 golden'
run_update arch arch ""
plan_lines "$WORK/arch.out" > "$WORK/arch.plan"
if [[ $LAST_RC -eq 0 ]] && diff -q "$GOLDEN" "$WORK/arch.plan" >/dev/null; then
    ok "arch --dry-run exits 0 and plan is byte-identical to the pre-refactor golden"
else
    bad "arch golden mismatch (rc=$LAST_RC)"
    diff -u "$GOLDEN" "$WORK/arch.plan" | head -30 || true
fi

printf '%s\n' 'test_update_dryrun: artix keeps pacman + main'
run_update artix artix ""
plan_lines "$WORK/artix.out" > "$WORK/artix.plan"
contains "$WORK/artix.plan" "sudo pacman -Syu --noconfirm" "artix plan keeps exact pacman argv"
contains "$WORK/artix.plan" "pull --ff-only origin main" "artix plan pulls origin main"

printf '%s\n' 'test_update_dryrun: pika with -y-capable pikman'
run_update pika-yes pika bin-pikman-yes
plan_lines "$WORK/pika-yes.out" > "$WORK/pika-yes.plan"
[[ $LAST_RC -eq 0 ]] && ok "pika-yes exits 0" || bad "pika-yes exits $LAST_RC (want 0)"
contains "$WORK/pika-yes.plan" "pikman upgrade -y" "pika-yes plan uses probed -y flag"
contains "$WORK/pika-yes.plan" "pikman --flatpak update -y" "pika-yes plan runs flatpak update with probed -y (F6)"
not_contains "$WORK/pika-yes.plan" "sudo pikman" "pika-yes never invokes pikman via sudo (F1)"
if diff -q "$GOLDEN_PIKA" "$WORK/pika-yes.plan" >/dev/null; then
    ok "pika-yes plan is byte-identical to the pika golden (docs/audit)"
else
    bad "pika golden mismatch"
    diff -u "$GOLDEN_PIKA" "$WORK/pika-yes.plan" | head -30 || true
fi
contains "$WORK/pika-yes.plan" "git -C \$KOX_REPO pull --ff-only origin pika-port" "pika-yes plan pulls origin pika-port"
contains "$WORK/pika-yes.plan" "bash \$KOX_REPO/install.sh" "pika-yes plan runs install.sh"
not_contains "$WORK/pika-yes.plan" "pacman" "pika-yes plan contains NO pacman"
contains "$WORK/mock-pika-yes.log" "pikman upgrade --help" "pika-yes only probed pikman --help (read-only)"
not_contains "$WORK/mock-pika-yes.log" "pikman upgrade -y" "pika-yes did NOT execute pikman upgrade"
contains "$WORK/mock-pika-yes.log" "pikman --flatpak update --help" "pika-yes only probed flatpak --help (read-only)"
not_contains "$WORK/mock-pika-yes.log" "pikman --flatpak update -y" "pika-yes did NOT execute flatpak update"

printf '%s\n' 'test_update_dryrun: pika with flag-less pikman warns + prompts path'
run_update pika-noflag pika bin-pikman-no
plan_lines "$WORK/pika-noflag.out" > "$WORK/pika-noflag.plan"
[[ $LAST_RC -eq 0 ]] && ok "pika-noflag exits 0" || bad "pika-noflag exits $LAST_RC (want 0)"
if grep -Fxq "pikman upgrade" "$WORK/pika-noflag.plan"; then
    ok "pika-noflag plan runs bare 'pikman upgrade'"
else
    bad "pika-noflag plan lacks bare pikman upgrade line"
fi
not_contains "$WORK/pika-noflag.plan" "sudo pikman" "pika-noflag never invokes pikman via sudo (F1)"
not_contains "$WORK/pika-noflag.plan" "pikman upgrade -" "pika-noflag plan invents no flag"
if grep -Fxq "pikman --flatpak update" "$WORK/pika-noflag.plan"; then
    ok "pika-noflag plan runs bare 'pikman --flatpak update' (F6)"
else
    bad "pika-noflag plan lacks bare flatpak update line"
fi
not_contains "$WORK/pika-noflag.plan" "pikman --flatpak update -" "pika-noflag flatpak plan invents no flag"
contains "$WORK/mock-pika-noflag.log" "pikman upgrade --help" "pika-noflag probed pikman --help (read-only)"
contains "$WORK/mock-pika-noflag.log" "pikman --flatpak update --help" "pika-noflag probed flatpak --help (read-only)"
contains "$WORK/pika-noflag.out" "may prompt interactively" "pika-noflag prints interactive-prompt notice"
contains "$WORK/pika-noflag.out" "UNVERIFIED" "pika-noflag notice labels flag support UNVERIFIED"

printf '%s\n' 'test_update_dryrun: pika without pikman falls back to apt-get'
run_update pika-no-pikman pika ""
plan_lines "$WORK/pika-no-pikman.out" > "$WORK/pika-no-pikman.plan"
[[ $LAST_RC -eq 0 ]] && ok "pika-no-pikman exits 0" || bad "pika-no-pikman exits $LAST_RC (want 0)"
contains "$WORK/pika-no-pikman.plan" "sudo apt-get update" "fallback plan runs apt-get update"
contains "$WORK/pika-no-pikman.plan" "sudo apt-get full-upgrade -y" "fallback plan runs apt-get full-upgrade -y"
contains "$WORK/pika-no-pikman.out" "pikman not found" "fallback prints its notice"
contains "$WORK/pika-no-pikman.out" "skipping Flatpak update" "fallback loudly skips the flatpak step (no pikman)"
not_contains "$WORK/pika-no-pikman.plan" "flatpak" "fallback plan has no flatpak command"
not_contains "$WORK/pika-no-pikman.plan" "pikman upgrade" "fallback never calls pikman"
not_contains "$WORK/pika-no-pikman.plan" "pacman" "fallback contains NO pacman"

printf '%s\n' 'test_update_dryrun: unsupported exits 1 and plans nothing'
run_update unsupported unsupported ""
plan_lines "$WORK/unsupported.out" > "$WORK/unsupported.plan"
[[ $LAST_RC -eq 1 ]] && ok "unsupported exits 1" || bad "unsupported exits $LAST_RC (want 1)"
contains "$WORK/unsupported.out" "unsupported distribution" "unsupported prints a clear error"
if [[ ! -s "$WORK/unsupported.plan" ]]; then
    ok "unsupported plans zero commands (no apt fall-through)"
else
    bad "unsupported produced a plan: $(cat "$WORK/unsupported.plan")"
fi

printf '%s\n' 'test_update_dryrun: KOX_UPDATE_DRY_RUN=1 env trigger (no flag equivalent)'
# Same as --dry-run but triggered purely by env: reuse run_update's env by
# calling kox directly without the flag.
env -i PATH="$CTRL" HOME="$WORK/home" XDG_CACHE_HOME="$WORK/cache-envdr" \
    KOX_REPO="$WORK/repo" KOX_COLOR=never KOX_DISTRO_OVERRIDE=arch \
    KOX_UPDATE_DRY_RUN=1 \
    "$BASH_BIN" "$KOX" update > "$WORK/envdr.out" 2>&1
env_rc=$?
env_lines=$(plan_lines "$WORK/envdr.out" | wc -l)
if [[ $env_rc -eq 0 && "$env_lines" -eq 6 ]]; then
    ok "KOX_UPDATE_DRY_RUN=1 alone yields the 6-command arch plan, exit 0"
else
    bad "env dry-run (rc=$env_rc plan lines=$env_lines want rc=0 lines=6)"
fi

printf '%s\n' 'test_update_dryrun: nothing executed in any dry-run'
if [[ ! -e "$WORK/repo/.install-ran" ]]; then
    ok "install.sh stub never ran (marker absent)"
else
    bad "install.sh stub ran during dry-run"
fi

printf 'test_update_dryrun: pass=%s fail=%s\n' "$PASS" "$FAIL"
exit $(( FAIL > 0 ))
