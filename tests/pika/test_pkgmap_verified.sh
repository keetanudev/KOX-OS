#!/usr/bin/env bash
# tests/pika/test_pkgmap_verified.sh — Phase 10 H4 regression guard.
#
# H1 slipped through because pkgmap completeness only checked that a row
# existed, not that the Debian name is real. This suite enforces:
#   1. Every CORE deb token in packages/pika.map appears in
#      docs/PIKA_VERIFIED_NAMES.md (name, sid version, date, source URL).
#   2. No core token listed as ABSENT in sid.
#   3. No core token identical to its Arch name unless the doc row for it
#      carries the explicit `verified-same` marker.
#   4. The known-wrong names (libgtk-3-0, xorg-xwayland, mako,
#      polkit-gnome as deb names) never reappear as core tokens.
set -u

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
MAP="$ROOT/packages/pika.map"
DOC="$ROOT/docs/PIKA_VERIFIED_NAMES.md"

WORK="$(mktemp -d)"
trap 'rm -rf -- "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS + 1)); printf '  [ok] %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf '  [FAIL] %s\n' "$1"; }

printf '%s\n' 'test_pkgmap_verified: doc parses'
if [[ -r "$DOC" ]]; then ok "docs/PIKA_VERIFIED_NAMES.md readable"; else bad "docs/PIKA_VERIFIED_NAMES.md missing"; printf 'test_pkgmap_verified: pass=%s fail=%s\n' "$PASS" "$FAIL"; exit 1; fi

# Doc columns: | `name` | `version` | arch | date | source | notes |
awk -F'|' '/^\| `/ { n=$2; gsub(/[` ]/, "", n); print n }' "$DOC" > "$WORK/doc-names.txt"
awk -F'|' '/^\| `/ && $7 ~ /verified-same/ { n=$2; gsub(/[` ]/, "", n); print n }' "$DOC" > "$WORK/doc-same.txt"
awk -F'|' '/^\| `/ && $3 ~ /ABSENT/ { n=$2; gsub(/[` ]/, "", n); print n }' "$DOC" > "$WORK/doc-absent.txt"
doc_rows=$(wc -l < "$WORK/doc-names.txt")
[[ "$doc_rows" -ge 60 ]] && ok "doc lists $doc_rows verified/absent deb names" || bad "doc lists only $doc_rows names (want >=60)"

# Core (arch, token) pairs from the map.
awk -F'|' '$3=="core" { n=split($2,t," "); for(i=1;i<=n;i++) if(t[i]!="-"&&t[i]!="") print t[i] "\t" $1 }' "$MAP" | sort -u > "$WORK/core-pairs.txt"
cut -f1 "$WORK/core-pairs.txt" | sort -u > "$WORK/core-tokens.txt"
core_count=$(wc -l < "$WORK/core-tokens.txt")
printf '  core deb tokens: %s\n' "$core_count"

printf '%s\n' 'test_pkgmap_verified: every core token is doc-verified'
missing=0
while IFS= read -r tok; do
    if ! grep -qxF "$tok" "$WORK/doc-names.txt"; then
        bad "core deb '$tok' missing from PIKA_VERIFIED_NAMES.md"
        missing=$((missing + 1))
    fi
    if grep -qxF "$tok" "$WORK/doc-absent.txt"; then
        bad "core deb '$tok' is documented ABSENT in sid"
        missing=$((missing + 1))
    fi
done < "$WORK/core-tokens.txt"
[[ $missing -eq 0 ]] && ok "all $core_count core deb tokens verified in doc (none absent)" || bad "$missing core verification problem(s)"

printf '%s\n' 'test_pkgmap_verified: same-name core tokens need verified-same'
same_checked=0; same_bad=0
while IFS=$'\t' read -r tok arch; do
    [[ "$tok" == "$arch" ]] || continue
    same_checked=$((same_checked + 1))
    if ! grep -qxF "$tok" "$WORK/doc-same.txt"; then
        bad "core deb '$tok' equals arch name but lacks verified-same marker"
        same_bad=$((same_bad + 1))
    fi
done < "$WORK/core-pairs.txt"
if [[ $same_checked -gt 0 && $same_bad -eq 0 ]]; then
    ok "all $same_checked same-name core mappings carry verified-same"
else
    bad "same-name guard (checked=$same_checked bad=$same_bad)"
fi

printf '%s\n' 'test_pkgmap_verified: known-wrong names never return as core tokens'
wrong=0
for tok in libgtk-3-0 xorg-xwayland mako polkit-gnome; do
    if grep -qxF "$tok" "$WORK/core-tokens.txt"; then
        bad "known-wrong core token present: $tok"
        wrong=$((wrong + 1))
    fi
done
[[ $wrong -eq 0 ]] && ok "libgtk-3-0/xorg-xwayland/mako/polkit-gnome absent from core tokens" || true

printf 'test_pkgmap_verified: pass=%s fail=%s\n' "$PASS" "$FAIL"
exit $(( FAIL > 0 ))
