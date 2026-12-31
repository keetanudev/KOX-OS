#!/usr/bin/env bash
# tests/pika/test_evidence.sh — Phase 8 F8 read-only evidence collector.
#
# Runs scripts/pika-evidence.sh under a controlled PATH with stubbed
# apt-cache/systemctl/fc-list/pikman and a cat stub serving the pika fixture
# os-release. Asserts the report contains every required section/package/unit,
# that no sudo appears, and that the tool also succeeds when every optional
# tool is absent (safe on a non-Debian distro). No real package manager runs.
set -u

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPT="$ROOT/scripts/pika-evidence.sh"
FIX="$ROOT/tests/pika/fixtures"
BASH_BIN="$(command -v bash)"

WORK="$(mktemp -d)"
trap 'rm -rf -- "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS + 1)); printf '  [ok] %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf '  [FAIL] %s\n' "$1"; }

CORE="$WORK/core"; STUBS="$WORK/stubs"; EMPTY="$WORK/empty"
mkdir -p "$CORE" "$STUBS" "$EMPTY" "$WORK/home"
for tool in date uname awk grep wc tr dirname mkdir; do
    ln -s "$(command -v "$tool")" "$CORE/$tool" 2>/dev/null || true
done
# cat stub: serve the pika os-release fixture for /etc/os-release.
cat > "$CORE/cat" <<EOF
#!/bin/sh
for a in "\$@"; do
  case "\$a" in
    /etc/os-release) exec /usr/bin/cat "$FIX/os-release/pika" ;;
    /etc/artix-release) echo "Artix" ;;
    *) exec /usr/bin/cat "\$@" ;;
  esac
done
EOF
chmod +x "$CORE/cat"

cat > "$STUBS/apt-cache" <<'EOF'
#!/bin/sh
# The collector always invokes: apt-cache policy <pkg>
pkg="$2"
echo "$pkg:"
if [ "$pkg" = "adw-gtk3-theme" ] || [ "$pkg" = "adw-gtk-theme" ]; then
  echo "  Candidate: (none)"
else
  echo "  Candidate: 1.2.3-test"
fi
EOF
cat > "$STUBS/systemctl" <<'EOF'
#!/bin/sh
u=""
for a in "$@"; do case "$a" in *.service) u="$a";; esac; done
echo "${u:-unit}.service enabled enabled"
EOF
cat > "$STUBS/fc-list" <<'EOF'
#!/bin/sh
echo "JetBrainsMono Nerd Font:style=Regular"
echo "Symbols Nerd Font Mono:style=2048-em"
EOF
cat > "$STUBS/pikman" <<'EOF'
#!/bin/sh
echo "pikman 4.0-test"
case "${1:-}" in
  upgrade) echo "Usage: pikman upgrade"; echo "  -y, --yes, --assume-yes" ;;
  --flatpak) echo "Usage: pikman --flatpak update"; echo "  -y, --yes" ;;
esac
EOF
chmod +x "$STUBS"/*

OUT="$WORK/evidence.txt"
printf '%s\n' 'test_evidence: full stubbed collection'
env -i PATH="$STUBS:$CORE" HOME="$WORK/home" KOX_PIKA_EVIDENCE_OUT="$OUT" \
    "$BASH_BIN" "$SCRIPT" > "$WORK/summary.txt" 2>&1
rc=$?
if [[ $rc -eq 0 && -s "$OUT" ]]; then ok "script exits 0 and writes a report"; else bad "run rc=$rc"; cat "$WORK/summary.txt"; fi

for needle in \
    'ID=pika' 'VERSION_CODENAME' \
    '==================== pikman' 'pikman 4.0-test' 'pikman upgrade --help' 'pikman --flatpak update --help' \
    '==================== apt-cache policy' \
    '### quickshell' '### hyprland' '### hyprlock' '### hypridle' '### hyprpaper' \
    '### xdg-desktop-portal-hyprland' '### cliphist' '### adw-gtk3-theme' '### adw-gtk-theme' \
    '### firefox' '### fastfetch' '### wf-recorder' '### wireplumber' '### sddm' \
    '### papirus-icon-theme' '### gir1.2-gtklayershell-0.1' \
    '==================== systemd system units' \
    'NetworkManager.service' 'bluetooth.service' 'pipewire.service' 'pipewire-pulse.service' 'wireplumber.service' \
    '==================== systemd USER units' \
    '==================== fonts' 'JetBrainsMono Nerd Font' 'Symbols Nerd Font'; do
    if grep -qF "$needle" "$OUT"; then ok "report contains: $needle"; else bad "report missing: $needle"; fi
done

if grep -qi 'sudo' "$OUT"; then bad "report must not contain sudo"; else ok "report contains no sudo invocation"; fi
if grep -q 'Candidate: (none)' "$OUT" && grep -q 'Candidate: 1.2.3-test' "$OUT"; then
    ok "apt policy captured both available and none candidates"
else
    bad "apt candidate output missing"
fi
if grep -q 'apt candidates: 14 available, 2 missing/none (of 16 queried)' "$WORK/summary.txt"; then
    ok "stdout summary reports 14 available / 2 missing of 16"
else
    bad "stdout candidate summary wrong: $(grep 'apt candidates' "$WORK/summary.txt")"
fi
grep -q 'evidence written to' "$WORK/summary.txt" && ok "stdout prints report path" || bad "stdout summary missing path"

printf '%s\n' 'test_evidence: succeeds with all optional tools absent'
OUT2="$WORK/evidence-bare.txt"
env -i PATH="$CORE" HOME="$WORK/home" KOX_PIKA_EVIDENCE_OUT="$OUT2" \
    "$BASH_BIN" "$SCRIPT" > "$WORK/summary2.txt" 2>&1
rc2=$?
if [[ $rc2 -eq 0 && -s "$OUT2" ]] \
    && grep -q 'pikman not found' "$OUT2" \
    && grep -q 'apt-cache not found' "$OUT2" \
    && grep -q 'systemctl not found' "$OUT2" \
    && grep -q 'fc-list not found' "$OUT2"; then
    ok "bare PATH: rc=0 and every missing tool recorded"
else
    bad "bare PATH run rc=$rc2"; cat "$WORK/summary2.txt"
fi

printf 'test_evidence: pass=%s fail=%s\n' "$PASS" "$FAIL"
exit $(( FAIL > 0 ))
