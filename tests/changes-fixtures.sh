#!/usr/bin/env bash
# tests/changes-fixtures.sh — sandbox fixtures for the Phase 4 change
# summary module (.local/share/kox/lib/changes.sh). Repo-side test only;
# never deployed. Builds a throwaway git repo + package snapshots +
# stubbed vercmp/pacman/hyprctl/check-script under mktemp, runs the
# module against them, and asserts the contract behaviors:
#   git leg on two refs, package added/removed/upgraded/DOWNGRADED,
#   appearance-preserved, missing-baseline UNVERIFIED (exit 0),
#   zero-write (tree hash identical, no pacman/hyprctl reached),
#   runtime-leg delegation to tests/check.sh (no row reimplementation).
# No root, network, live session, or package mutation of any kind.
set -u

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
MODULE="$ROOT/.local/share/kox/lib/changes.sh"
WORK="$(mktemp -d /tmp/kox-changes-fixtures.XXXXXX)"
PASS=0
FAIL=0
ok()  { PASS=$((PASS + 1)); printf '  [ok] %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf '  [FAIL] %s\n' "$1"; }
check_contains() { # $1=file $2=needle $3=label
  if grep -Fq "$2" "$1"; then ok "$3"; else bad "$3 (missing: $2)"; fi
}
check_not_contains() { # $1=file $2=needle $3=label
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

# ---- git fixture repo: A -> B (appearance paths) -> C (docs only) ----
FIX="$WORK/repo"
mkdir -p "$FIX/.config/waybar" "$FIX/.config/hypr" "$FIX/themes" "$FIX/docs"
git init -q -b main "$FIX"
printf 'waybar v1\n' > "$FIX/.config/waybar/style.css"
printf 'blue v1\n' > "$FIX/themes/blue.css"
printf 'tokens v1\n' > "$FIX/motion.tokens"
printf 'readme v1\n' > "$FIX/docs/readme.md"
git -C "$FIX" add -A && git -C "$FIX" commit -qm "base appearance"
SHA_A="$(git -C "$FIX" rev-parse HEAD)"

printf 'waybar v2\n' > "$FIX/.config/waybar/style.css"
printf 'blue v2\n' > "$FIX/themes/blue.css"
printf 'tokens v2\n' > "$FIX/motion.tokens"
printf 'artifact v1\n' > "$FIX/.config/waybar/theme-motion.css"
git -C "$FIX" add -A && git -C "$FIX" commit -qm "change appearance paths"
SHA_B="$(git -C "$FIX" rev-parse HEAD)"

printf 'readme v2\n' > "$FIX/docs/readme.md"
git -C "$FIX" add -A && git -C "$FIX" commit -qm "docs wording"
SHA_C="$(git -C "$FIX" rev-parse HEAD)"

# ---- package fixtures + stubs -----------------------------------------
printf 'alpha 1.0\nbeta 2.0\ngamma 1.5\ndelta 3.0\n' > "$WORK/pkgs-from.txt"
printf 'alpha 1.1\nbeta 2.0\ngamma 1.4\nepsilon 0.9\n' > "$WORK/pkgs-to.txt"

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

cat > "$WORK/stub-check.sh" <<'EOF'
#!/bin/sh
echo "STUBCHECK $*" >> "$STUBLOG"
echo "3 passed, 0 warned, 1 failed, 14 skipped"
exit 3
EOF
chmod +x "$WORK/stub-check.sh"
export STUBLOG="$WORK/stub.log"

run_module() { # rest args -> stdout captured in $WORK/out.txt; rc in $RC
  PATH="$STUBBIN:$PATH" bash "$MODULE" "$@" > "$WORK/out.txt" 2> "$WORK/err.txt"
  RC=$?
}

echo "== T1/T2 git + package + appearance-changed =="
run_module --repo "$FIX" --from "$SHA_A" --to "$SHA_B" \
  --pkgs-from "$WORK/pkgs-from.txt" --pkgs-to "$WORK/pkgs-to.txt" \
  --check-script "$WORK/stub-check.sh" --porcelain
[[ $RC -eq 0 ]] && ok "T1 module exit 0" || bad "T1 module exit 0 (got $RC)"
check_contains "$WORK/out.txt" "git.from=$SHA_A" "T1 from sha"
check_contains "$WORK/out.txt" "git.commits=1" "T1 commit count"
check_contains "$WORK/out.txt" "package.added=epsilon" "T2 added epsilon"
check_contains "$WORK/out.txt" "package.removed=delta" "T2 removed delta"
check_contains "$WORK/out.txt" "package.upgraded=alpha 1.0 -> 1.1" "T2 upgraded alpha"
check_contains "$WORK/out.txt" "package.downgraded=gamma" "T2 downgraded gamma flagged"
check_contains "$WORK/out.txt" "appearance.preserved=false" "T1 appearance changed"
run_module --repo "$FIX" --from "$SHA_A" --to "$SHA_B" \
  --pkgs-from "$WORK/pkgs-from.txt" --pkgs-to "$WORK/pkgs-to.txt" \
  --check-script "$WORK/stub-check.sh"
check_contains "$WORK/out.txt" "change appearance paths" "T1 commit subject listed"
check_contains "$WORK/out.txt" "motion.tokens" "T1 changed path listed"
check_contains "$WORK/out.txt" "DOWNGRADED (flagged): gamma 1.5 -> 1.4" "T2 human downgrade flag"

echo "== T3 appearance preserved (docs-only delta) =="
run_module --repo "$FIX" --from "$SHA_B" --to "$SHA_C" \
  --pkgs-from "$WORK/pkgs-from.txt" --pkgs-to "$WORK/pkgs-from.txt" \
  --check-script "$WORK/stub-check.sh"
[[ $RC -eq 0 ]] && ok "T3 exit 0" || bad "T3 exit 0"
grep -Fxq "appearance preserved" "$WORK/out.txt" && ok "T3 exact 'appearance preserved' line" || bad "T3 exact line"

echo "== T4 missing baseline -> UNVERIFIED, exit 0 =="
run_module --repo "$FIX" --from "1111111111111111111111111111111111111111" --to "$SHA_B" \
  --pkgs-from "$WORK/pkgs-from.txt" --pkgs-to "$WORK/pkgs-to.txt" \
  --check-script "$WORK/stub-check.sh" --porcelain
[[ $RC -eq 0 ]] && ok "T4 exit 0" || bad "T4 exit 0 (got $RC)"
check_contains "$WORK/out.txt" "git.from=unverified" "T4 git unverified (not fabricated)"
check_contains "$WORK/out.txt" "package.added=epsilon" "T4 package leg still verdicts"
check_contains "$WORK/out.txt" "appearance.preserved=unverified" "T4 appearance unverified"

echo "== T5 zero-write + stub logs clean =="
printf 'alpha 1.0\n' > "$WORK/pkgs-small.txt"
tree_hash() { (cd "$FIX" && find . -path ./.git -prune -o -type f -print | LC_ALL=C sort | xargs sha256sum); }
before="$(tree_hash)"
: > "$STUBLOG"
run_module --repo "$FIX" --from "$SHA_A" --to "$SHA_C" \
  --pkgs-from "$WORK/pkgs-from.txt" --pkgs-to "$WORK/pkgs-to.txt" \
  --check-script "$WORK/stub-check.sh" >/dev/null
after="$(tree_hash)"
[[ "$before" == "$after" ]] && ok "T5 fixture tree identical before/after" || bad "T5 zero-write"
check_contains "$STUBLOG" "STUBCHECK update" "T5 stub check invoked with update context"
check_not_contains "$STUBLOG" "pacman" "T5 pacman never called"
check_not_contains "$STUBLOG" "hyprctl" "T5 hyprctl never called"

echo "== T6 runtime delegation (no row reimplementation) =="
run_module --repo "$FIX" --from "$SHA_B" --to "$SHA_C" \
  --pkgs-from "$WORK/pkgs-from.txt" --pkgs-to "$WORK/pkgs-to.txt" \
  --check-script "$WORK/stub-check.sh" --porcelain
[[ $RC -eq 0 ]] && ok "T6 module exit 0 despite check exit 3" || bad "T6 exit0"
check_contains "$WORK/out.txt" "runtime.check_exit=3" "T6 reports runner exit code"
check_contains "$WORK/out.txt" "runtime.summary=3 passed, 0 warned, 1 failed, 14 skipped" "T6 reports runner summary"
grep -Fq '"$check_script" update' "$MODULE" && ok "T6 module invokes check script update" || bad "T6 invocation"
for rowname in 01-config-errors 04-binds 17-lock; do
  check_not_contains "$MODULE" "$rowname" "T6 no row logic: $rowname"
done
# Real runner integration (delegates to the repo's tests/check.sh update;
# run without stub PATH so the real read-only hyprctl binds query is used):
HEAD_SHA="$(git -C "$ROOT" rev-parse HEAD)"
bash "$MODULE" --repo "$ROOT" --from "$HEAD_SHA" --to "$HEAD_SHA" \
  --pkgs-from "$WORK/pkgs-from.txt" --pkgs-to "$WORK/pkgs-to.txt" \
  --porcelain > "$WORK/out.txt" 2>/dev/null
[[ $? -eq 0 ]] && ok "T6 real-run module exit 0" || bad "T6 real-run exit"
check_contains "$WORK/out.txt" "runtime.check_exit=0" "T6 real check.sh update delegation exit 0"

echo "== T7 deterministic + already-current + sourced entry =="
run_module --repo "$FIX" --from "$SHA_A" --to "$SHA_B" \
  --pkgs-from "$WORK/pkgs-from.txt" --pkgs-to "$WORK/pkgs-to.txt" \
  --check-script "$WORK/stub-check.sh" --porcelain
cp "$WORK/out.txt" "$WORK/out1.txt"
run_module --repo "$FIX" --from "$SHA_A" --to "$SHA_B" \
  --pkgs-from "$WORK/pkgs-from.txt" --pkgs-to "$WORK/pkgs-to.txt" \
  --check-script "$WORK/stub-check.sh" --porcelain
cmp -s "$WORK/out1.txt" "$WORK/out.txt" && ok "T7 porcelain byte-identical across runs (no timestamps)" || bad "T7 determinism"
run_module --repo "$FIX" --from "$SHA_B" --to "$SHA_B" \
  --pkgs-from "$WORK/pkgs-from.txt" --pkgs-to "$WORK/pkgs-from.txt" \
  --check-script "$WORK/stub-check.sh"
check_contains "$WORK/out.txt" "already current (0 commits)" "T7 already-current"
bash -c 'source "$1"; shift; kox_changes_summary "$@"' _ "$MODULE" \
  --repo "$FIX" --from "$SHA_A" --to "$SHA_A" \
  --pkgs-from "$WORK/pkgs-from.txt" --pkgs-to "$WORK/pkgs-from.txt" \
  --check-script "$WORK/stub-check.sh" --porcelain > "$WORK/out.txt" 2>/dev/null
[[ $? -eq 0 ]] && ok "T7 sourced entry point works" || bad "T7 sourced entry"

echo "== T8 live-state appearance dirs =="
mkdir -p "$WORK/state-before/.config/kox/pickers" "$WORK/state-after/.config/kox/pickers"
printf 'tokyonight\n' > "$WORK/state-before/.config/kox/pickers/theme"
printf 'dracula\n' > "$WORK/state-after/.config/kox/pickers/theme"
printf '7aa2f7ee\n' > "$WORK/state-before/.config/kox/pickers/theme-border"
cp "$WORK/state-before/.config/kox/pickers/theme-border" "$WORK/state-after/.config/kox/pickers/theme-border"
run_module --repo "$FIX" --from "$SHA_B" --to "$SHA_C" \
  --pkgs-from "$WORK/pkgs-from.txt" --pkgs-to "$WORK/pkgs-to.txt" \
  --state-before "$WORK/state-before" --state-after "$WORK/state-after" \
  --check-script "$WORK/stub-check.sh"
check_contains "$WORK/out.txt" "CHANGED: theme tokyonight -> dracula" "T8 state change reported"
check_contains "$WORK/out.txt" "preserved: theme-border=7aa2f7ee" "T8 state preserved reported"

echo "== T9 operational errors =="
run_module --repo "$FIX" --from "$SHA_A" --to "$SHA_B" --pkgs-from "$WORK/does-not-exist.txt" --check-script "$WORK/stub-check.sh"
[[ $RC -eq 1 ]] && ok "T9 unreadable pkgs file exit 1" || bad "T9 pkgs exit (got $RC)"
run_module --repo "$FIX" --from "$SHA_A" --bogus
[[ $RC -eq 1 ]] && ok "T9 unknown arg exit 1" || bad "T9 unknown arg (got $RC)"
run_module --repo "$FIX" --from "$SHA_A"
[[ $RC -eq 1 ]] && ok "T9 missing --to exit 1" || bad "T9 missing --to (got $RC)"

echo "RESULT: pass=$PASS fail=$FAIL (work=$WORK)"
[[ $FAIL -eq 0 ]]
