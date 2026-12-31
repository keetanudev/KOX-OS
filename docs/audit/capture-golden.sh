#!/usr/bin/env bash
# Phase 0 audit: capture the EXACT ordered external-command sequence the
# PRE-REFACTOR `.local/bin/kox update` runs on an Arch/systemd host, using a
# sandbox PATH that shadows sudo/pacman/git and a throwaway git repo whose
# install.sh is a logging stub. No real sudo/pacman runs; the fixture repo is
# entirely under $GOLD. Read-only with respect to the real KOX-OS checkout.
set -u

REAL_KOX="${1:-/home/ved/KOX-OS/.local/bin/kox}"
GOLD="${GOLD:-/tmp/opencode/kox-golden}"
rm -rf "$GOLD"
mkdir -p "$GOLD/bin" "$GOLD/fakehome" "$GOLD/repo" "$GOLD/remote.git"

export CMDLOG="$GOLD/commands.raw.log"
: > "$CMDLOG"

# ---- bare remote + working repo on arch-port -----------------------------
git init -q --bare "$GOLD/remote.git"
git init -q -b arch-port "$GOLD/repo"
git -C "$GOLD/repo" config user.name "Fixture"
git -C "$GOLD/repo" config user.email "fixture@example.invalid"
cat > "$GOLD/repo/install.sh" <<'STUB'
#!/usr/bin/env bash
# Logging stand-in for the real installer during the golden trace.
printf 'bash %s\n' "${BASH_SOURCE[0]}" >> "$CMDLOG"
exit 0
STUB
chmod +x "$GOLD/repo/install.sh"
git -C "$GOLD/repo" add install.sh
git -C "$GOLD/repo" commit -qm "fixture installer"
git -C "$GOLD/repo" remote add origin "$GOLD/remote.git"
git -C "$GOLD/repo" push -q origin arch-port

# ---- sandbox binaries -----------------------------------------------------
# sudo: log the full command line, never exec anything (so pacman is never
# really invoked even though the original runs `sudo pacman ...`).
cat > "$GOLD/bin/sudo" <<'MOCK'
#!/usr/bin/env bash
printf 'sudo %s\n' "$*" >> "$CMDLOG"
exit 0
MOCK

# pacman: present so `command -v pacman` succeeds; log if ever called
# directly (the original only calls it through sudo).
cat > "$GOLD/bin/pacman" <<'MOCK'
#!/usr/bin/env bash
printf 'pacman %s\n' "$*" >> "$CMDLOG"
exit 0
MOCK

# git: log then delegate to the real git so repo operations genuinely work.
REAL_GIT="$(command -v git)"
cat > "$GOLD/bin/git" <<MOCK
#!/usr/bin/env bash
printf 'git %s\n' "\$*" >> "\$CMDLOG"
exec "$REAL_GIT" "\$@"
MOCK
chmod +x "$GOLD/bin/sudo" "$GOLD/bin/pacman" "$GOLD/bin/git"

# ---- run the ORIGINAL kox update -----------------------------------------
set +e
PATH="$GOLD/bin:$PATH" \
HOME="$GOLD/fakehome" \
KOX_REPO="$GOLD/repo" \
CMDLOG="$CMDLOG" \
KOX_COLOR=never \
env -u HYPRLAND_INSTANCE_SIGNATURE \
bash "$REAL_KOX" update >"$GOLD/stdout.txt" 2>"$GOLD/stderr.txt"
rc=$?
set -e
printf '%s\n' "$rc" > "$GOLD/rc.txt"

# ---- normalize sandbox paths to stable placeholders -----------------------
sed -e "s#$GOLD/repo#\$KOX_REPO#g" \
    -e "s#$GOLD#\$SANDBOX#g" \
    "$CMDLOG" > "$GOLD/commands.golden.txt"

echo "=== exit code: $rc ==="
echo "=== raw command log ==="
cat "$CMDLOG"
echo "=== normalized golden ==="
cat "$GOLD/commands.golden.txt"
echo "=== stdout (tail) ==="
tail -25 "$GOLD/stdout.txt"
echo "=== stderr (tail) ==="
tail -25 "$GOLD/stderr.txt"
