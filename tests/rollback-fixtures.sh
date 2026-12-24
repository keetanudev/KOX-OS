#!/usr/bin/env bash
# tests/rollback-fixtures.sh — sandbox fixtures for the Phase 5 rollback
# journal/executor module (.local/share/kox/lib/rollback.sh). Repo-side
# test only; never deployed. Builds a throwaway git repo + stubbed
# vercmp/pacman/hyprctl/check-script under mktemp and asserts:
#   journal write/read (fields, atomicity, single-generation overwrite),
#   simulated rollback + re-journaling swap + rollback-of-rollback,
#   package guidance printed but NEVER executed, all refusal rules
#   (dirty / missing SHA / branch mismatch / preview marker / corrupt
#   or missing journal) exiting 2, health-FAIL leaving the journal
#   unswapped, and zero-write of the fixture tree.
# No root, network, live session, checkout of the real repo, or
# package mutation of any kind. The executor runs in --simulate mode.
set -u

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
MODULE="$ROOT/.local/share/kox/lib/rollback.sh"
WORK="$(mktemp -d /tmp/kox-rollback-fixtures.XXXXXX)"
PASS=0
FAIL=0
ok()  { PASS=$((PASS + 1)); printf '  [ok] %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf '  [FAIL] %s\n' "$1"; }
check_contains() {
  if grep -Fq "$2" "$1"; then ok "$3"; else bad "$3 (missing: $2)"; fi
}
check_not_contains() {
  if grep -Fq "$2" "$1"; then bad "$3 (unexpected: $2)"; else ok "$3"; fi
}

cleanup() {
  if [[ "${KEEP_FIXTURES:-0}" == "1" ]]; then
    printf 'fixtures kept at %s\n' "$WORK"
  else
    rm -rf "$WORK"
  fi
}
trap cleanup EXIT

export GIT_AUTHOR_NAME="Fixture" GIT_AUTHOR_EMAIL="fixture@example.invalid"
export GIT_COMMITTER_NAME="Fixture" GIT_COMMITTER_EMAIL="fixture@example.invalid"
export GIT_AUTHOR_DATE="2026-01-01T00:00:00Z" GIT_COMMITTER_DATE="2026-01-01T00:00:00Z"

# ---- fixture git repo: A -> B on branch main ---------------------------
FIX="$WORK/repo"
mkdir -p "$FIX/sub"
git init -q -b main "$FIX"
printf 'v1\n' > "$FIX/sub/file.txt"
git -C "$FIX" add -A && git -C "$FIX" commit -qm "base"
SHA_A="$(git -C "$FIX" rev-parse HEAD)"
printf 'v2\n' > "$FIX/sub/file.txt"
git -C "$FIX" add -A && git -C "$FIX" commit -qm "second"
SHA_B="$(git -C "$FIX" rev-parse HEAD)"

# ---- stubs --------------------------------------------------------------
STUBBIN="$WORK/stubbin"
mkdir -p "$STUBBIN"
cat > "$STUBBIN/vercmp" <<'EOF'
#!/bin/sh
[ "$1" = "$2" ] && exit 0
first="$(printf '%s\n%s\n' "$1" "$2" | sort -V | head -n 1)"
[ "$first" = "$1" ] && exit 255
exit 1
EOF
for tool in pacman hyprctl; do
  printf '#!/bin/sh\necho "%s $*" >> "$STUBLOG"\nexit 99\n' "$tool" > "$STUBBIN/$tool"
done
chmod +x "$STUBBIN/vercmp" "$STUBBIN/pacman" "$STUBBIN/hyprctl"
export STUBLOG="$WORK/stub.log"

cat > "$WORK/stub-check-ok.sh" <<'EOF'
#!/bin/sh
echo "STUBCHECK $*" >> "$STUBLOG"
echo "1 passed, 1 warned, 0 failed, 16 skipped"
echo "stub-check-ok-marker"
exit 0
EOF
cat > "$WORK/stub-check-fail.sh" <<'EOF'
#!/bin/sh
echo "STUBCHECK $*" >> "$STUBLOG"
echo "0 passed, 0 warned, 1 failed, 17 skipped"
exit 3
EOF
chmod +x "$WORK/stub-check-ok.sh" "$WORK/stub-check-fail.sh"

printf 'alpha 1.0\nbeta 2.0\ngamma 1.5\ndelta 3.0\n' > "$WORK/pkgs-from.txt"
printf 'alpha 1.1\nbeta 2.0\ngamma 1.4\nepsilon 0.9\n' > "$WORK/pkgs-to.txt"
printf 'bind_count=118\n' > "$WORK/manifest"
MANIFEST_HASH="$(sha256sum -- "$WORK/manifest" | awk '{print $1}')"

STATE="$WORK/state"
JOURNAL="$STATE/kox/rollback.json"
MARKER="$STATE/kox/preview.json"

run_mod() { # args... ; stdout->$WORK/out.txt stderr->$WORK/err.txt rc->$RC
  XDG_STATE_HOME="$STATE" PATH="$STUBBIN:$PATH" STUBLOG="$STUBLOG" \
    bash "$MODULE" "$@" > "$WORK/out.txt" 2> "$WORK/err.txt"
  RC=$?
}

write_journal_ab() { # $1=timestamp
  run_mod journal-write --prev "$SHA_A" --current "$SHA_B" --branch main \
    --pkgs-from "$WORK/pkgs-from.txt" --pkgs-to "$WORK/pkgs-to.txt" \
    --manifest "$WORK/manifest" --timestamp "${1:-1700000000}"
}

echo "== J1 journal write: fields, hash, atomicity =="
write_journal_ab
[[ $RC -eq 0 ]] && ok "J1 write exit 0" || bad "J1 write exit ($RC)"
[[ -f "$JOURNAL" ]] && ok "J1 journal at default state path" || bad "J1 journal path"
check_contains "$JOURNAL" "\"prev_head\": \"$SHA_A\"" "J1 prev_head"
check_contains "$JOURNAL" "\"current_head\": \"$SHA_B\"" "J1 current_head"
check_contains "$JOURNAL" "\"branch\": \"main\"" "J1 branch"
check_contains "$JOURNAL" "\"timestamp\": 1700000000" "J1 timestamp"
check_contains "$JOURNAL" "\"manifest_hash\": \"$MANIFEST_HASH\"" "J1 manifest_hash"
check_contains "$JOURNAL" '"epsilon"' "J1 diff added epsilon"
check_contains "$JOURNAL" '"delta"' "J1 diff removed delta"
check_contains "$JOURNAL" '"alpha 1.0 -> 1.1"' "J1 diff upgraded alpha"
check_contains "$JOURNAL" '"gamma 1.5 -> 1.4"' "J1 diff downgraded gamma"
left_tmp="$(find "$(dirname "$JOURNAL")" -name '.rollback.*' 2>/dev/null | wc -l)"
[[ "$left_tmp" -eq 0 ]] && ok "J1 atomic write leaves no temp files" || bad "J1 temp leftovers"

echo "== J2 journal read + missing =="
run_mod journal-read --porcelain
[[ $RC -eq 0 ]] && ok "J2 read exit 0" || bad "J2 read exit"
check_contains "$WORK/out.txt" "journal.prev_head=$SHA_A" "J2 prev_head key"
check_contains "$WORK/out.txt" "journal.package_diff.downgraded=gamma 1.5 -> 1.4" "J2 downgraded key"
: > "$STUBLOG"
run_mod journal-read --journal "$WORK/nope.json" --porcelain
[[ $RC -eq 1 ]] && ok "J2 missing read exit 1" || bad "J2 missing exit ($RC)"
check_contains "$WORK/out.txt" "status=missing" "J2 missing status"

echo "== J3 single-generation overwrite =="
run_mod journal-write --prev "$SHA_B" --current "$SHA_A" --branch main --timestamp 1700000001
[[ $RC -eq 0 ]] && ok "J3 overwrite exit 0" || bad "J3 overwrite"
[[ "$(grep -c '"prev_head"' "$JOURNAL")" -eq 1 ]] && ok "J3 exactly one entry" || bad "J3 single generation"
check_contains "$JOURNAL" "\"timestamp\": 1700000001" "J3 replaced timestamp"
check_contains "$JOURNAL" '"added": []' "J3 empty lists without pkgs files"

echo "== R1 rollback success (simulate) + swap + guidance =="
write_journal_ab 1700000000
: > "$STUBLOG"
run_mod rollback --repo "$FIX" --simulate --check-script "$WORK/stub-check-ok.sh" --timestamp 1700000002
[[ $RC -eq 0 ]] && ok "R1 exit 0" || bad "R1 exit ($RC)"
check_contains "$WORK/out.txt" "simulate: would git checkout --detach $SHA_A" "R1 simulate checkout line"
check_contains "$WORK/out.txt" "stub-check-ok-marker" "R1 health output delegated"
check_contains "$STUBLOG" "STUBCHECK rollback" "R1 check called with rollback context"
check_contains "$JOURNAL" "\"prev_head\": \"$SHA_B\"" "R1 swapped prev"
check_contains "$JOURNAL" "\"current_head\": \"$SHA_A\"" "R1 swapped current"
check_contains "$JOURNAL" '"gamma 1.4 -> 1.5"' "R1 inverted upgraded (was downgraded)"
check_contains "$JOURNAL" '"alpha 1.1 -> 1.0"' "R1 inverted downgraded (was upgraded)"
check_contains "$WORK/out.txt" "added by the update (remove manually if undesired): epsilon" "R1 guidance added"
check_contains "$WORK/out.txt" "removed by the update (restore manually from pacman cache/ALA): delta" "R1 guidance removed"
check_contains "$WORK/out.txt" "downgraded by the update (flagged" "R1 guidance downgraded flagged"
[[ "$(git -C "$FIX" rev-parse HEAD)" == "$SHA_B" ]] && ok "R1 HEAD untouched in simulate" || bad "R1 HEAD moved"
has_pacman=0; grep -q '^pacman' "$STUBLOG" 2>/dev/null && has_pacman=1
[[ $has_pacman -eq 0 ]] && ok "R1 pacman never executed" || bad "R1 pacman executed"

echo "== R2 rollback-of-rollback (swap back) =="
run_mod rollback --repo "$FIX" --simulate --check-script "$WORK/stub-check-ok.sh" --timestamp 1700000003
[[ $RC -eq 0 ]] && ok "R2 exit 0" || bad "R2 exit ($RC)"
check_contains "$JOURNAL" "\"prev_head\": \"$SHA_A\"" "R2 swapped back prev"
check_contains "$JOURNAL" "\"current_head\": \"$SHA_B\"" "R2 swapped back current"
check_contains "$JOURNAL" '"alpha 1.0 -> 1.1"' "R2 orientation restored"

echo "== R3 refusal: dirty worktree =="
printf 'dirty\n' >> "$FIX/sub/file.txt"
write_journal_ab 1700000000
run_mod rollback --repo "$FIX" --simulate --check-script "$WORK/stub-check-ok.sh"
[[ $RC -eq 2 ]] && ok "R3 dirty exit 2" || bad "R3 exit ($RC)"
check_contains "$WORK/err.txt" "refused: dirty worktree" "R3 message"
check_contains "$JOURNAL" "\"prev_head\": \"$SHA_A\"" "R3 journal unchanged"
git -C "$FIX" checkout -- sub/file.txt

echo "== R4 refusal: missing/gc'd SHA =="
run_mod journal-write --prev "deadbeefdeadbeefdeadbeefdeadbeefdeadbeef" --current "$SHA_B" --branch main --timestamp 1700000000
run_mod rollback --repo "$FIX" --simulate --check-script "$WORK/stub-check-ok.sh"
[[ $RC -eq 2 ]] && ok "R4 missing-sha exit 2" || bad "R4 exit ($RC)"
check_contains "$WORK/err.txt" "missing or not a commit" "R4 message"

echo "== R5 refusal: branch mismatch =="
run_mod journal-write --prev "$SHA_A" --current "$SHA_B" --branch arch-port --timestamp 1700000000
run_mod rollback --repo "$FIX" --simulate --check-script "$WORK/stub-check-ok.sh"
[[ $RC -eq 2 ]] && ok "R5 branch exit 2" || bad "R5 exit ($RC)"
check_contains "$WORK/err.txt" "branch mismatch" "R5 message"

echo "== R6 refusal: active preview marker =="
write_journal_ab 1700000000
mkdir -p "$(dirname "$MARKER")" && printf '{}' > "$MARKER"
run_mod rollback --repo "$FIX" --simulate --check-script "$WORK/stub-check-ok.sh"
[[ $RC -eq 2 ]] && ok "R6 marker exit 2" || bad "R6 exit ($RC)"
check_contains "$WORK/err.txt" "active theme preview" "R6 message"
rm -f "$MARKER"

echo "== R7 refusal: missing/corrupt journal =="
rm -f "$JOURNAL"
run_mod rollback --repo "$FIX" --simulate --check-script "$WORK/stub-check-ok.sh"
[[ $RC -eq 2 ]] && ok "R7 missing journal exit 2" || bad "R7 exit ($RC)"
check_contains "$WORK/err.txt" "journal missing" "R7 missing message"
printf 'not json\n' > "$JOURNAL"
run_mod rollback --repo "$FIX" --simulate --check-script "$WORK/stub-check-ok.sh"
[[ $RC -eq 2 ]] && ok "R7 corrupt journal exit 2" || bad "R7 corrupt exit ($RC)"
check_contains "$WORK/err.txt" "journal corrupt" "R7 corrupt message"

echo "== R8 health FAIL: exit 3, journal not swapped =="
write_journal_ab 1700000000
run_mod rollback --repo "$FIX" --simulate --check-script "$WORK/stub-check-fail.sh"
[[ $RC -eq 3 ]] && ok "R8 health-fail exit 3" || bad "R8 exit ($RC)"
check_contains "$JOURNAL" "\"prev_head\": \"$SHA_A\"" "R8 journal unswapped"

echo "== R9 zero-write fixture tree (except journal outside repo) =="
write_journal_ab 1700000000
tree_hash() { (cd "$FIX" && find . -path ./.git -prune -o -type f -print | LC_ALL=C sort | xargs sha256sum); }
before="$(tree_hash)"
: > "$STUBLOG"
run_mod rollback --repo "$FIX" --simulate --check-script "$WORK/stub-check-ok.sh" --timestamp 1700000009 >/dev/null
after="$(tree_hash)"
[[ "$before" == "$after" ]] && ok "R9 fixture tree identical" || bad "R9 zero-write"
check_contains "$STUBLOG" "STUBCHECK rollback" "R9 stub check invoked"
has_pacman=0; grep -q '^pacman' "$STUBLOG" 2>/dev/null && has_pacman=1
[[ $has_pacman -eq 0 ]] && ok "R9 pacman stub clean" || bad "R9 pacman called"
has_hypr=0; grep -q '^hyprctl' "$STUBLOG" 2>/dev/null && has_hypr=1
[[ $has_hypr -eq 0 ]] && ok "R9 hyprctl stub clean (no reload/session calls)" || bad "R9 hyprctl called"

echo "== R10 target == current refusal + operational =="
run_mod journal-write --prev "$SHA_B" --current "$SHA_B" --branch main --timestamp 1700000000
run_mod rollback --repo "$FIX" --simulate --check-script "$WORK/stub-check-ok.sh"
[[ $RC -eq 2 ]] && ok "R10 same-target exit 2" || bad "R10 exit ($RC)"
run_mod journal-write --prev "nothex!" --current "$SHA_B" --branch main
[[ $RC -eq 1 ]] && ok "R10 bad sha write exit 1" || bad "R10 bad sha ($RC)"
run_mod bogus-subcommand
[[ $RC -eq 1 ]] && ok "R10 unknown subcommand exit 1" || bad "R10 unknown ($RC)"

echo "== R11 real-mode gate (Phase 6b): refuses exit 2, simulate unaffected =="
write_journal_ab 1700000000
: > "$STUBLOG"
run_mod rollback --repo "$FIX" --check-script "$WORK/stub-check-ok.sh"
[[ $RC -eq 2 ]] && ok "R11 real-mode exit 2" || bad "R11 real-mode exit ($RC)"
check_contains "$WORK/err.txt" "real-mode rollback is not enabled in v2" "R11 gate message"
check_contains "$WORK/err.txt" "P5-1" "R11 gate points at P5-1"
check_contains "$JOURNAL" "\"prev_head\": \"$SHA_A\"" "R11 journal unchanged by gated refusal"
check_not_contains "$STUBLOG" "STUBCHECK" "R11 health check not invoked in gated real mode"
run_mod rollback --repo "$FIX" --simulate --check-script "$WORK/stub-check-ok.sh" --timestamp 1700000011
[[ $RC -eq 0 ]] && ok "R11 simulate still passes after gate" || bad "R11 simulate ($RC)"
check_contains "$JOURNAL" "\"prev_head\": \"$SHA_B\"" "R11 simulate swaps as before"

echo "RESULT: pass=$PASS fail=$FAIL (work=$WORK)"
[[ $FAIL -eq 0 ]]
