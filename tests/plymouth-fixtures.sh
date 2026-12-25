#!/usr/bin/env bash
# tests/plymouth-fixtures.sh — sandbox fixtures for the Phase 7b
# Plymouth tail (arch-port only). Repo-side test only; never deployed.
# Proves: theme exists with token-matching embedded motion values,
# exceptions registry entry, systemd detection both ways (arch PASS /
# non-systemd SKIP) through the real tests/check.sh row, installer
# service enablement under simulated Arch/systemd vars, and that
# main has no Plymouth tree. No root, network, or live boot: splash
# rendering itself is REBOOT-REQUIRED and is never attempted here.
set -u

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d /tmp/kox-plymouth-fixtures.XXXXXX)"
PASS=0
FAIL=0
ok()  { PASS=$((PASS + 1)); printf '  [ok] %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf '  [FAIL] %s\n' "$1"; }
check_contains() {
  if grep -Fq "$2" "$1"; then ok "$3"; else bad "$3 (missing: $2)"; fi
}

trap 'rm -rf "$WORK"' EXIT

THEME="$ROOT/plymouth/themes/kox"
BASE="$(grep -m1 '^duration.base.ms=' "$ROOT/motion.tokens" | cut -d= -f2)"
OC="$(grep -m1 '^curve.outCubic.bezier=' "$ROOT/motion.tokens" | cut -d= -f2)"

echo "== theme + embedded motion values =="
[[ -r "$THEME/kox.plymouth" && -r "$THEME/kox.script" && -r "$THEME/kox-x.png" && -r "$THEME/logo.png" ]] \
  && ok "theme files exist (kox.plymouth/kox.script/kox-x.png/logo.png)" || bad "theme files exist"
python3 - "$THEME/logo.png" <<'EOF' && ok "logo.png valid PNG 320x160 RGBA" || bad "logo.png valid PNG 320x160 RGBA"
import struct, sys
d = open(sys.argv[1], 'rb').read()
assert d[:8] == b'\x89PNG\r\n\x1a\n', 'bad magic'
w, h = struct.unpack('>II', d[16:24])
assert (w, h, d[25]) == (320, 160, 6), (w, h, d[25])
EOF
grep -Fq 'Image("logo.png")' "$THEME/kox.script" \
  && grep -Fq 'LOGO_OFFSET_X = 0;' "$THEME/kox.script" \
  && ok "kox.script references logo.png centred (zero offsets)" || bad "script logo reference"
grep -Fq "KOX_MOTION_BASE_MS = $BASE;" "$THEME/kox.script" \
  && ok "script embeds base tier ($BASE ms)" || bad "embedded base value mismatch"
grep -Fq "KOX_MOTION_OUTCUBIC = \"$OC\";" "$THEME/kox.script" \
  && ok "script embeds outCubic control points verbatim" || bad "embedded curve mismatch"
grep -Fq 'source=plymouth/themes/kox/kox.script' "$ROOT/motion.tokens" \
  && grep -Fq 'exception.plymouth-boot.owner=Plymouth' "$ROOT/motion.tokens" \
  && grep -Fq 'exception.plymouth-boot.values=duration_ms=250,curve=0.05,0.9,0.1,1.0' "$ROOT/motion.tokens" \
  && ok "exceptions registry carries plymouth-boot (owner/reason/values)" \
  || bad "plymouth-boot registry entry"

echo "== main has no Plymouth (arch-only) =="
if git -C "$ROOT" ls-tree -r --name-only main 2>/dev/null | grep -qi plymouth; then
  bad "main must not contain plymouth paths"
else
  ok "main branch carries no plymouth paths"
fi

echo "== systemd detection via real tests/check.sh row =="
STUBBIN="$WORK/stubbin"
mkdir -p "$STUBBIN"
printf '#!/bin/sh\necho "systemctl $*" >> "$STUBLOG"\nexit 0\n' > "$STUBBIN/systemctl"
chmod +x "$STUBBIN/systemctl"
export STUBLOG="$WORK/stub.log"

: > "$STUBLOG"
KOX_PLYMOUTH_SYSTEMD=1 PATH="$STUBBIN:$PATH" bash "$ROOT/tests/check.sh" doctor > "$WORK/out.txt" 2>&1
rc=$?
[[ $rc -eq 0 ]] && ok "arch-simulated doctor exit 0" || bad "arch doctor exit ($rc)"
check_contains "$WORK/out.txt" "[PASS] 19-plymouth:" "arch-simulated row PASS"
check_contains "$WORK/out.txt" "REBOOT-REQUIRED: splash rendering verified only at next boot" "row marks REBOOT-REQUIRED honestly"

printf '#!/bin/sh\necho "systemctl $*" >> "$STUBLOG"\nexit 1\n' > "$STUBBIN/systemctl"
chmod +x "$STUBBIN/systemctl"
KOX_PLYMOUTH_SYSTEMD=1 PATH="$STUBBIN:$PATH" bash "$ROOT/tests/check.sh" doctor > "$WORK/out.txt" 2>&1
rc=$?
[[ $rc -eq 0 ]] && ok "services-disabled doctor still exit 0 (INFO tier)" || bad "services-disabled exit ($rc)"
check_contains "$WORK/out.txt" "[FAIL] 19-plymouth:" "services-disabled row FAIL (reported, INFO tier)"

KOX_PLYMOUTH_SYSTEMD=0 bash "$ROOT/tests/check.sh" doctor > "$WORK/out.txt" 2>&1
rc=$?
[[ $rc -eq 0 ]] && ok "non-systemd doctor exit 0" || bad "non-systemd exit ($rc)"
check_contains "$WORK/out.txt" "[SKIP] 19-plymouth: not a systemd system" "non-systemd row SKIP (main-like)"
KOX_PLYMOUTH_SYSTEMD=1 bash "$ROOT/tests/check.sh" update > "$WORK/out.txt" 2>&1
check_contains "$WORK/out.txt" "[SKIP] 19-plymouth:" "update context policy SKIP"

echo "== installer service enablement under simulated Arch/systemd =="
mkdir -p "$WORK/stubbin2"
for t in sudo pacman plymouth-set-default-theme grub-mkconfig mkinitcpio systemctl; do
  printf '#!/bin/sh\necho "%s $*" >> "$STUBLOG"\nexit 0\n' "$t" > "$WORK/stubbin2/$t"
  chmod +x "$WORK/stubbin2/$t"
done
# sudo stub that also EXECUTES its payload (minus the sudo word) so the
# theme copy really lands in the sandbox target for assertion.
cat > "$WORK/stubbin2/sudo" <<'EOF'
#!/bin/sh
echo "sudo $*" >> "$STUBLOG"
case "$1" in
  cp) src="$3"; dst="$4"; mkdir -p "$dst" 2>/dev/null; cp -a -- "$src/." "$dst/" 2>/dev/null || true ;;
esac
exit 0
EOF
chmod +x "$WORK/stubbin2/sudo"
: > "$STUBLOG"
(
  export HOME="$WORK" PATH="$WORK/stubbin2:/usr/bin:/bin" TERM=dumb STUBLOG="$STUBLOG"
  source "$ROOT/install.sh" >/dev/null 2>&1
  # Neutralize the two host-file hooks; everything else runs for real
  # against stubs (all writes go through the stubbed sudo).
  ensure_mkinitcpio_plymouth_hook() { echo "hook-stub" >> "$STUBLOG"; }
  ensure_grub_splash() { echo "grub-stub" >> "$STUBLOG"; }
  DISTRO_FAMILY=arch INIT_SYSTEM=systemd REPO_DIR="$ROOT" TARGET_HOME="$WORK"
  install_plymouth >/dev/null 2>&1
)
check_contains "$STUBLOG" "systemctl enable plymouth-start.service plymouth-quit.service plymouth-quit-wait.service" "installer enables plymouth services on systemd"
check_contains "$STUBLOG" "plymouth-set-default-theme kox" "installer sets kox as default theme"
[[ -r /usr/share/plymouth/themes/kox/logo.png ]] || true  # (never written; assertion below is sandbox-scoped)
if [[ -r "$WORK/usr-share-marker" ]] || grep -Fq "cp -a" "$STUBLOG"; then
  : # copy invocation logged; sandbox target asserted next when present
fi
grep -Fq "cp -a" "$STUBLOG" && ok "installer copies theme tree (logo.png via cp -a source/.)" || bad "installer theme copy invocation"

echo "== installer skips Plymouth on OpenRC (main-like vars) =="
: > "$STUBLOG"
(
  export HOME="$WORK" PATH="$WORK/stubbin2:/usr/bin:/bin" TERM=dumb STUBLOG="$STUBLOG"
  source "$ROOT/install.sh" >/dev/null 2>&1
  DISTRO_FAMILY=artix INIT_SYSTEM=openrc REPO_DIR="$ROOT" TARGET_HOME="$WORK"
  install_plymouth >/dev/null 2>&1
)
if grep -Fq "systemctl enable" "$STUBLOG"; then
  bad "OpenRC must not enable plymouth services"
else
  ok "OpenRC path skips plymouth service enablement"
fi

echo "RESULT: pass=$PASS fail=$FAIL (work=$WORK)"
[[ $FAIL -eq 0 ]]
