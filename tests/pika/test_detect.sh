#!/usr/bin/env bash
# tests/pika/test_detect.sh — lib/distro.sh detection + cache fixtures.
#
# Runs with a controlled PATH (coreutils symlinks +/- fixture pikman only, via
# env -i) so a pikman installed on the test host can never leak into the
# "no pikman" cases. No sudo, no network, no real package manager. HOME and
# XDG_CACHE_HOME always point into the mktemp sandbox.
set -u

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
LIB="$ROOT/lib/distro.sh"
FIX="$ROOT/tests/pika/fixtures"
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

# Controlled PATH: exactly the externals lib/distro.sh needs, nothing else.
CTRL="$WORK/ctrl"; mkdir -p "$CTRL" "$WORK/home"
for tool in tr sed stat mkdir mktemp mv dirname rm touch cat; do
    ln -s "$(command -v "$tool")" "$CTRL/$tool"
done
NO_ARTIX="$FIX/no-such-artix-release"

detect_with() { # <os-fixture> <pikman-fixture-dir|\"\"> <expected> <label> [artix-file]
    local osf=$1 pik=$2 expected=$3 label=$4 artix=${5:-$NO_ARTIX}
    local cache="$WORK/cache-$label"; mkdir -p "$cache"
    local path="$CTRL"
    [[ -n "$pik" ]] && path="$CTRL:$FIX/$pik"
    local got rc
    got=$(env -i PATH="$path" HOME="$WORK/home" XDG_CACHE_HOME="$cache" \
        KOX_OS_RELEASE="$FIX/os-release/$osf" KOX_ARTIX_RELEASE="$artix" \
        "$BASH_BIN" -c 'source "$1"; kox_detect_distro' _ "$LIB" 2>"$WORK/$label.err")
    rc=$?
    if [[ $rc -eq 0 && "$got" == "$expected" ]]; then
        ok "$label -> $expected"
    else
        bad "$label: got '$got' rc=$rc expected '$expected' err=$(cat "$WORK/$label.err")"
    fi
}

printf '%s\n' 'test_detect: distro fixtures'
detect_with pikaos "" pika pikaos-by-id
detect_with pika "" pika pika-by-id
detect_with debian bin-pikman-yes pika debian-plus-pikman
detect_with debian "" unsupported debian-without-pikman
detect_with arch "" arch arch
detect_with cachyos "" arch cachyos-id-like-arch
detect_with ubuntu "" unsupported ubuntu-plain
detect_with ubuntu bin-pikman-yes pika ubuntu-plus-pikman
detect_with artix "" artix artix-os-release
detect_with arch "" artix artix-marker-wins "$FIX/artix-release"

printf '%s\n' 'test_detect: KOX_DISTRO_OVERRIDE bypasses markers + cache'
override_got() { # <override> <os-fixture>
    env -i PATH="$CTRL" HOME="$WORK/home" XDG_CACHE_HOME="$WORK/cache-ov-$1" \
        KOX_OS_RELEASE="$FIX/os-release/$2" KOX_ARTIX_RELEASE="$NO_ARTIX" \
        KOX_DISTRO_OVERRIDE="$1" \
        "$BASH_BIN" -c 'source "$1"; kox_detect_distro' _ "$LIB" 2>/dev/null
}
[[ "$(override_got unsupported pika)" == "unsupported" ]] \
    && ok "override unsupported beats pika fixture" \
    || bad "override unsupported beats pika fixture"
[[ "$(override_got arch pikaos)" == "arch" ]] \
    && ok "override arch beats pikaos fixture" \
    || bad "override arch beats pikaos fixture"

printf '%s\n' 'test_detect: branch mapping'
branch_out=$(env -i PATH="$CTRL" HOME="$WORK/home" "$BASH_BIN" -c '
    source "$1"
    printf "%s %s %s\n" "$(kox_update_branch pika)" "$(kox_update_branch arch)" "$(kox_update_branch artix)"
    if kox_update_branch bogus >/dev/null 2>&1; then printf "bogus=accepted\n"; else printf "bogus=rejected\n"; fi
' _ "$LIB" 2>/dev/null)
[[ "$branch_out" == "pika-port arch-port main"$'\n'"bogus=rejected" ]] \
    && ok "kox_update_branch: pika->pika-port arch->arch-port artix->main bogus rejected" \
    || bad "kox_update_branch mapping (got: $branch_out)"

printf '%s\n' 'test_detect: sourcing has no side effects'
src_out=$(env -i PATH="$CTRL" HOME="$WORK/home" XDG_CACHE_HOME="$WORK/cache-src" \
    "$BASH_BIN" -c 'source "$1"' _ "$LIB" 2>&1)
if [[ -z "$src_out" && ! -e "$WORK/cache-src/kox/distro" ]]; then
    ok "sourcing lib/distro.sh prints nothing and writes no cache"
else
    bad "sourcing side effect (out='$src_out' cache exists: $(test -e "$WORK/cache-src/kox/distro" && echo yes || echo no))"
fi

printf '%s\n' 'test_detect: cache hit / mtime invalidation / garbage rejection'
cp "$FIX/os-release/arch" "$WORK/live-os"
cache_out=$(env -i PATH="$CTRL" HOME="$WORK/home" \
    XDG_CACHE_HOME="$WORK/cache-live" \
    KOX_OS_RELEASE="$WORK/live-os" KOX_ARTIX_RELEASE="$NO_ARTIX" \
    "$BASH_BIN" -c '
        # Call the detector WITHOUT $(...): command substitution would run it
        # in a subshell and lose the KOX_DISTRO_CACHE_HIT side channel.
        source "$1"; osf="$2"; trace="$3"
        kox_detect_distro > "$trace.1"; d1=$(cat "$trace.1"); h1=$KOX_DISTRO_CACHE_HIT
        kox_detect_distro > "$trace.2"; d2=$(cat "$trace.2"); h2=$KOX_DISTRO_CACHE_HIT
        mt=$(stat -c %Y "$osf")
        cache_line=$(cat "$XDG_CACHE_HOME/kox/distro")
        printf "ID=pika\n" > "$osf"; touch -d "@$mt" "$osf"
        kox_detect_distro > "$trace.2b"; d2b=$(cat "$trace.2b"); h2b=$KOX_DISTRO_CACHE_HIT
        touch -d "@$((mt + 10))" "$osf"
        kox_detect_distro > "$trace.3"; d3=$(cat "$trace.3"); h3=$KOX_DISTRO_CACHE_HIT
        cache_line3=$(cat "$XDG_CACHE_HOME/kox/distro")
        printf "d1=%s h1=%s cache1=%s d2=%s h2=%s d2same=%s h2same=%s d3=%s h3=%s cache3=%s\n" \
            "$d1" "$h1" "$cache_line" "$d2" "$h2" "$d2b" "$h2b" "$d3" "$h3" "$cache_line3"
    ' _ "$LIB" "$WORK/live-os" "$WORK/trace" 2>"$WORK/cache.err")
cache_rc=$?
printf '  cache trace: %s\n' "$cache_out"
[[ $cache_rc -eq 0 ]] \
    && printf '%s' "$cache_out" | grep -qF 'd1=arch h1=0' \
    && printf '%s' "$cache_out" | grep -qF 'd2=arch h2=1' \
    && printf '%s' "$cache_out" | grep -qF 'd2same=arch h2same=1' \
    && printf '%s' "$cache_out" | grep -qF 'd3=pika h3=0' \
    && printf '%s' "$cache_out" | grep -qE 'cache1=arch [0-9]+ 0' \
    && ok "cache: miss->write (3 fields incl. pikman-present), same-mtime hit, new-mtime re-detect" \
    || bad "cache lifecycle (rc=$cache_rc err=$(cat "$WORK/cache.err"))"

cp "$FIX/os-release/arch" "$WORK/live-os2"
mkdir -p "$WORK/cache-garbage/kox"
printf 'bogusdistro %s\n' "$(stat -c %Y "$WORK/live-os2")" > "$WORK/cache-garbage/kox/distro"
garbage_got=$(env -i PATH="$CTRL" HOME="$WORK/home" \
    XDG_CACHE_HOME="$WORK/cache-garbage" \
    KOX_OS_RELEASE="$WORK/live-os2" KOX_ARTIX_RELEASE="$NO_ARTIX" \
    "$BASH_BIN" -c 'source "$1"; kox_detect_distro; printf " hit=%s\n" "$KOX_DISTRO_CACHE_HIT"' _ "$LIB" 2>/dev/null)
[[ "$garbage_got" == $'arch\n hit=0' ]] \
    && ok "cache: unknown cached distro token is rejected and re-detected" \
    || bad "cache garbage rejection (got: $garbage_got)"

printf '%s\n' 'test_detect: old two-field cache format is rejected (F3)'
cp "$FIX/os-release/arch" "$WORK/live-os3"
mkdir -p "$WORK/cache-old/kox"
printf 'arch %s\n' "$(stat -c %Y "$WORK/live-os3")" > "$WORK/cache-old/kox/distro"
old_got=$(env -i PATH="$CTRL" HOME="$WORK/home" \
    XDG_CACHE_HOME="$WORK/cache-old" \
    KOX_OS_RELEASE="$WORK/live-os3" KOX_ARTIX_RELEASE="$NO_ARTIX" \
    "$BASH_BIN" -c 'source "$1"; kox_detect_distro; printf " hit=%s\n" "$KOX_DISTRO_CACHE_HIT"' _ "$LIB" 2>/dev/null)
old_fields=$(awk '{ print NF }' "$WORK/cache-old/kox/distro")
if [[ "$old_got" == $'arch\n hit=0' && "$old_fields" == "3" ]]; then
    ok "cache: old 2-field format re-detects and is rewritten as 3 fields"
else
    bad "cache: old-format rejection (got: $old_got fields=$old_fields)"
fi

printf '%s\n' 'test_detect: pikman appears/disappears with unchanged mtime re-detects (F3)'
toggle_out=$(env -i PATH="$CTRL" HOME="$WORK/home" \
    XDG_CACHE_HOME="$WORK/cache-toggle" \
    KOX_OS_RELEASE="$FIX/os-release/debian" KOX_ARTIX_RELEASE="$NO_ARTIX" \
    "$BASH_BIN" -c '
        source "$1"; trace="$2"; ctrl="$3"; pikdir="$4"
        kox_detect_distro > "$trace.1"; d1=$(cat "$trace.1"); h1=$KOX_DISTRO_CACHE_HIT
        export PATH="$ctrl:$pikdir"; hash -r
        kox_detect_distro > "$trace.2"; d2=$(cat "$trace.2"); h2=$KOX_DISTRO_CACHE_HIT
        kox_detect_distro > "$trace.3"; d3=$(cat "$trace.3"); h3=$KOX_DISTRO_CACHE_HIT
        export PATH="$ctrl"; hash -r
        kox_detect_distro > "$trace.4"; d4=$(cat "$trace.4"); h4=$KOX_DISTRO_CACHE_HIT
        cline=$(cat "$XDG_CACHE_HOME/kox/distro")
        printf "d1=%s h1=%s d2=%s h2=%s d3=%s h3=%s d4=%s h4=%s cache=%s\n" \
            "$d1" "$h1" "$d2" "$h2" "$d3" "$h3" "$d4" "$h4" "$cline"
    ' _ "$LIB" "$WORK/toggle" "$CTRL" "$FIX/bin-pikman-yes" 2>"$WORK/toggle.err")
toggle_rc=$?
printf '  toggle trace: %s\n' "$toggle_out"
if [[ $toggle_rc -eq 0 ]] \
    && printf '%s' "$toggle_out" | grep -qF 'd1=unsupported h1=0' \
    && printf '%s' "$toggle_out" | grep -qF 'd2=pika h2=0' \
    && printf '%s' "$toggle_out" | grep -qF 'd3=pika h3=1' \
    && printf '%s' "$toggle_out" | grep -qF 'd4=unsupported h4=0' \
    && printf '%s' "$toggle_out" | grep -qE 'cache=unsupported [0-9]+ 0'; then
    ok "cache: pikman toggle invalidates (same mtime), then caches/hits per component"
else
    bad "cache: pikman toggle (rc=$toggle_rc err=$(cat "$WORK/toggle.err"))"
fi

printf 'test_detect: pass=%s fail=%s\n' "$PASS" "$FAIL"
exit $(( FAIL > 0 ))
