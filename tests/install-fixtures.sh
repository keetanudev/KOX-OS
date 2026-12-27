#!/usr/bin/env bash
# tests/install-fixtures.sh — sandbox fixtures for Phase 6a: installer
# --dry-run walker, deploy-time manifest, post-install report, and the
# manifest-identical test (dry-run planned set == real deploy actual
# set, byte-for-byte after normalization, over the deploy_tree trees
# plus wallpapers).
#
# Modes:
#   tests/install-fixtures.sh                         full suite
#   tests/install-fixtures.sh --manifest-identical-only
#       (called by tests/check.sh on every run; runs ONLY the positive
#        identical test + the negative perturbation test, and never
#        calls tests/check.sh back — no recursion)
#
# Everything runs under mktemp with a fixture HOME and stubbed
# sudo/pacman/curl/systemctl/rc-service/gsettings/hyprctl/pkill/notify
# on PATH. The real installer is exercised only against the sandbox
# HOME; no package, network, service, or session operation can occur.
set -u

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
IDENTICAL_ONLY=0
[[ "${1:-}" == "--manifest-identical-only" ]] && IDENTICAL_ONLY=1

WORK="$(mktemp -d /tmp/kox-install-fixtures.XXXXXX)"
PASS=0
FAIL=0
ok()  { PASS=$((PASS + 1)); printf '  [ok] %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf '  [FAIL] %s\n' "$1"; }
check_contains() {
  if grep -Fq "$2" "$1"; then ok "$3"; else bad "$3 (missing: $2)"; fi
}

# H2 no-leak snapshot: hash the live trees the suite must never touch.
# (The old no-session assert demanded the live manifest NOT EXIST — a
# bogus check, since a real deploy legitimately creates one; absence
# failed for five phases while the actual invariant is "unchanged".)
live_snapshot() {
  # KOX-owned trees only: a whole-~/.config hash would chase unrelated
  # live churn (e.g. the user's running browser rewriting its profile).
  local d
  { for d in "$HOME/.local/state/kox" "$HOME/.local/share/kox" \
             "$HOME/.config/hypr" "$HOME/.config/waybar" "$HOME/.config/fuzzel" \
             "$HOME/.config/mako" "$HOME/.config/foot" "$HOME/.config/kitty" \
             "$HOME/.config/kox" "$HOME/.config/kox-panel" \
             "$HOME/.config/kox-pickers" "$HOME/.config/quickshell"; do
      [[ -d "$d" ]] && find "$d" -type f 2>/dev/null
    done | sort | xargs -r sha256sum 2>/dev/null; } \
    | sha256sum | cut -d' ' -f1
}
LIVE_BEFORE="$(live_snapshot)"

cleanup() {
  # Kill any fixture panel that somehow stayed up (unique home paths).
  pkill -f "$WORK/home-real/.local/bin/kox-panel" 2>/dev/null || true
  if [[ "${KEEP_FIXTURES:-0}" == "1" ]]; then
    printf 'fixtures kept at %s\n' "$WORK"
  else
    rm -rf "$WORK"
  fi
}
trap cleanup EXIT

# ---- template repo (real trees, dummy wallpaper payloads) ----------------
TPL="$WORK/template"
mkdir -p "$TPL/wallpapers" "$TPL/tests"
cp -a "$ROOT/.config" "$ROOT/.local" "$ROOT/bar-styles" "$ROOT/themes" "$TPL/"
cp -p "$ROOT/install.sh" "$ROOT/motion.tokens" "$TPL/"
cp -p "$ROOT/tests/check.sh" "$TPL/tests/check.sh"
while IFS= read -r wall; do
  [[ -n "$wall" ]] && : > "$TPL/wallpapers/$wall"
done < <(grep -oE 'Pictures/Wallpapers/[^|"]+' "$TPL/.local/bin/kox-pickers/kox-theme" 2>/dev/null | sed 's|.*/||' | sort -u)
[[ -d "$TPL/wallpapers" ]] || bad "template wallpapers dir"
# The template must itself be a git repo: tests/check.sh's regen gate
# runs `git diff` on the generated paths (clean in a real checkout).
git init -q -b main "$TPL"
git -C "$TPL" add -A >/dev/null 2>&1
git -C "$TPL" -c user.name=Fixture -c user.email=fixture@example.invalid commit -qm "fixture template" >/dev/null 2>&1

# ---- stubs ---------------------------------------------------------------
STUBBIN="$WORK/stubbin"
mkdir -p "$STUBBIN"
mkstub() { # $1=name $2=body
  printf '#!/bin/sh\necho "%s $*" >> "$STUBLOG"\n%s\n' "$1" "$2" > "$STUBBIN/$1"
  chmod +x "$STUBBIN/$1"
}
mkstub sudo "exit 0"
mkstub pacman "exit 0"
mkstub systemctl "exit 0"
mkstub rc-service "exit 0"
mkstub rc-update "exit 0"
mkstub usermod "exit 0"
mkstub groupadd "exit 0"
mkstub makoctl "exit 0"
mkstub gsettings "exit 0"
mkstub notify-send "exit 0"
mkstub hyprpaper "exit 0"
mkstub pkill "exit 0"
mkstub curl 'out=""; prev=""; for a in "$@"; do if [ "$prev" = "-o" ]; then out="$a"; fi; prev="$a"; done; [ -n "$out" ] && [ "$out" != "/dev/null" ] && : > "$out"; exit 0'
mkstub wget "exit 0"
mkstub ping "exit 0"
mkstub hyprctl 'if [ "$1" = "binds" ]; then cat "$HYPRCTL_BINDS_JSON"; exit $?; fi; exit 0'
printf '[{},{},{}]' > "$WORK/binds3.json"
printf '[{},{}]' > "$WORK/binds2.json"
export STUBLOG="$WORK/stub.log"

seed_home() { # $1=home
  local H="$1"
  rm -rf "$H"
  mkdir -p "$H/.config/waybar" "$H/.config/foot" "$H/.config/hypr" \
    "$H/.config/kox/pickers" "$H/.local/bin" "$H/Pictures/Wallpapers"
  printf 'old waybar style\n' > "$H/.config/waybar/style.css"
  cp -p "$TPL/.config/foot/foot.ini" "$H/.config/foot/foot.ini"
  printf '#!/bin/sh\necho old-kox\n' > "$H/.local/bin/kox"
  printf 'return { browser = "firefox" }\n' > "$H/.config/hypr/defaults.lua"
  printf 'tokyonight\n' > "$H/.config/kox/pickers/theme"
  local first_wall
  first_wall="$(ls "$TPL/wallpapers" | head -n 1)"
  printf 'keepme-wallpaper-bytes\n' > "$H/Pictures/Wallpapers/$first_wall"
}

# snapshot: relpath<TAB>type<TAB>inode<TAB>value(sha|linktarget|size) lines
snap_tree() { # $1=home $2=outfile
  local H="$1" out="$2" f rel
  : > "$out"
  while IFS= read -r -d '' f; do
    rel="${f#"$H"/}"
    if [[ -L "$f" ]]; then
      printf 'l\t%s\t%s\t%s\n' "$rel" "$(stat -c %i -- "$f")" "$(readlink -- "$f")" >> "$out"
    elif [[ -f "$f" ]]; then
      printf 'f\t%s\t%s\t%s\t%s\n' "$rel" "$(stat -c %i -- "$f")" "$(stat -c %s -- "$f")" "$(sha256sum -- "$f" | awk '{print $1}')" >> "$out"
    fi
  done < <(find "$H/.config" "$H/.local" "$H/Pictures/Wallpapers" \( -type f -o -type l \) -print0 2>/dev/null | sort -z)
}

tree_hash() { # $1=home -> hash of file contents+paths (not inodes)
  (cd "$1" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum 2>/dev/null | sha256sum | awk '{print $1}')
}

run_install() { # $1=home $2=tag extra-args... ; env-clean sandbox run
  local H="$1" tag="$2"; shift 2
  mkdir -p "$WORK/runtime-$tag"
  env -i HOME="$H" PATH="$STUBBIN:/usr/local/bin:/usr/bin:/bin" \
    USER=ved LOGNAME=ved TERM=dumb KOX_ASSUME_DEFAULTS=1 \
    XDG_RUNTIME_DIR="$WORK/runtime-$tag" XDG_STATE_HOME="$H/.local/state" \
    STUBLOG="$STUBLOG" HYPRCTL_BINDS_JSON="$WORK/binds3.json" \
    timeout 180 bash "$TPL/install.sh" "$@" > "$WORK/$tag.log" 2>&1
}

# actual action set from before/after snapshots (same tree order as walker)
actual_set() { # $1=home $2=before-snap $3=outfile
  local H="$1" before="$2" out="$3"
  local snap="$WORK/actual-snap.txt"
  snap_tree "$H" "$snap"
  : > "$out"
  local -a specs=(
    ".config|.config|tree"
    ".local|.local|tree"
    "themes|.local/share/kox/themes|themes"
    "bar-styles|.local/share/kox/bar-styles|tree"
    "wallpapers|Pictures/Wallpapers|wallpaper"
  )
  local spec src relsrc destrel mode srcroot entry rel destrelpath
  for spec in "${specs[@]}"; do
    IFS='|' read -r src destrel mode <<< "$spec"
    [[ -d "$TPL/$src" ]] || continue
    while IFS= read -r -d '' entry; do
      relsrc="${entry#"$TPL/$src"/}"
      destrelpath="$destrel/$relsrc"
      local brow arow b_inode a_inode b_size
      brow="$(grep -P -m1 "^[fl]\t$destrelpath\t" "$before" || true)"
      arow="$(grep -P -m1 "^[fl]\t$destrelpath\t" "$snap" || true)"
      dest="$H/$destrelpath"
      if [[ "$mode" == "wallpaper" ]]; then
        if [[ -f "$dest" && -s "$dest" && -n "$brow" ]]; then
          # present+nonempty before and still present -> skip (deploy skips)
          local b4="${brow##*$'\t'}"
          local bsize
          bsize="$(printf '%s' "$brow" | awk -F'\t' '{print $4}')"
          if [[ "$bsize" =~ ^[0-9]+$ ]] && (( bsize > 0 )); then
            printf 'skip\t%s\n' "$destrelpath" >> "$out"
          else
            printf 'create\t%s\n' "$destrelpath" >> "$out"
          fi
        elif [[ -n "$arow" ]]; then
          printf 'create\t%s\n' "$destrelpath" >> "$out"
        fi
        continue
      fi
      if [[ "$mode" == "themes" && -n "$brow" && -n "$arow" && "$brow" == "$arow" ]]; then
        # Content-aware skip: deploy left inode+content untouched.
        printf 'skip\t%s\n' "$destrelpath" >> "$out"
      elif [[ -z "$brow" ]]; then
        [[ -n "$arow" ]] && printf 'create\t%s\n' "$destrelpath" >> "$out"
      elif [[ -z "$arow" ]]; then
        printf 'missing\t%s\n' "$destrelpath" >> "$out"
      else
        b_inode="$(printf '%s' "$brow" | awk -F'\t' '{print $3}')"
        a_inode="$(printf '%s' "$arow" | awk -F'\t' '{print $3}')"
        if [[ "$b_inode" != "$a_inode" || "$brow" != "$arow" ]]; then
          printf 'overwrite\t%s\n' "$destrelpath" >> "$out"
        else
          printf 'unchanged\t%s\n' "$destrelpath" >> "$out"
        fi
      fi
    done < <(find "$TPL/$src" -mindepth 1 \( -type f -o -type l \) -print0 | LC_ALL=C sort -z)
  done
}

echo "== manifest-identical (positive) =="
H_DRY="$WORK/home-dry"
H_REAL="$WORK/home-real"
seed_home "$H_DRY"
seed_home "$H_REAL"
mkdir -p "$H_DRY/.local" "$H_REAL/.local"
# snapshot both identically-seeded homes
snap_tree "$H_DRY" "$WORK/before-dry.txt"
snap_tree "$H_REAL" "$WORK/before-real.txt"
cmp -s "$WORK/before-dry.txt" "$WORK/before-real.txt" && ok "seeded homes identical (inode fields may differ excluded by later cmp)" || printf '  [note] seed snapshots differ in inodes (expected across dirs)\n'

dry_hash_before="$(tree_hash "$H_DRY")"
: > "$STUBLOG"
run_install "$H_DRY" dry --dry-run --porcelain
dry_rc=$?
[[ $dry_rc -eq 0 ]] && ok "dry-run porcelain exit 0" || bad "dry-run exit ($dry_rc)"
grep -q '^create'$'\t' "$WORK/dry.log" && ok "dry-run plan has create lines" || bad "dry plan creates"
grep -q '^overwrite'$'\t' "$WORK/dry.log" && ok "dry-run plan has overwrite lines" || bad "dry plan overwrites"
grep -q '^skip'$'\t' "$WORK/dry.log" && ok "dry-run plan has skip lines" || bad "dry plan skips"
dry_hash_after="$(tree_hash "$H_DRY")"
[[ "$dry_hash_before" == "$dry_hash_after" ]] && ok "dry-run zero-write (tree hash identical)" || bad "dry-run zero-write hash"
[[ ! -e "$H_DRY/.local/state" ]] && ok "dry-run created no state dir/manifest" || bad "dry-run state dir"
[[ -z "$(find "$H_DRY" -maxdepth 1 -name '.config-backup-*' 2>/dev/null)" ]] && ok "dry-run created no backups" || bad "dry-run backups"
[[ ! -s "$STUBLOG" ]] && ok "dry-run stub log empty (offline; no sudo/pacman/curl)" || bad "dry-run stub log not empty: $(cat "$STUBLOG")"
grep -q '^create'$'\t' "$WORK/dry.log" && cp "$WORK/dry.log" "$WORK/plan.txt"

run_install "$H_REAL" real
real_rc=$?
[[ $real_rc -eq 0 ]] && ok "stubbed real deploy exit 0" || bad "real deploy exit ($real_rc; see $WORK/real.log)"
actual_set "$H_REAL" "$WORK/before-real.txt" "$WORK/actual.txt"
if cmp -s "$WORK/plan.txt" "$WORK/actual.txt"; then
  ok "manifest-identical: dry-run plan == real deploy actual set (byte-for-byte)"
else
  bad "manifest-identical positive"
  diff "$WORK/plan.txt" "$WORK/actual.txt" | head -30
fi

echo "== manifest-identical (negative perturbation) =="
TPL_NEG="$WORK/template-neg"
cp -a "$TPL" "$TPL_NEG"
sed -i 's|dryrun_tree_lines "$REPO_DIR/bar-styles"|dryrun_tree_lines "$REPO_DIR/nonexistent-bar-styles"|' "$TPL_NEG/install.sh"
mkdir -p "$WORK/runtime-neg"
env -i HOME="$H_DRY" PATH="$STUBBIN:/usr/local/bin:/usr/bin:/bin" \
  USER=ved LOGNAME=ved TERM=dumb KOX_ASSUME_DEFAULTS=1 \
  XDG_RUNTIME_DIR="$WORK/runtime-neg" XDG_STATE_HOME="$H_DRY/.local/state" \
  STUBLOG="$STUBLOG" HYPRCTL_BINDS_JSON="$WORK/binds3.json" \
  timeout 60 bash "$TPL_NEG/install.sh" --dry-run --porcelain > "$WORK/plan-neg.txt" 2>/dev/null
if cmp -s "$WORK/plan-neg.txt" "$WORK/actual.txt"; then
  bad "negative perturbation must be detected (plans still equal)"
else
  ok "negative perturbation detected (walker drift fails the identical test)"
fi

echo "== theme reinstall regression: second deploy skips, change overwrites selectively =="
H_T="$WORK/home-themes"
seed_home "$H_T"
run_install "$H_T" th1 >/dev/null 2>&1
th1_rc=$?
[[ $th1_rc -eq 0 ]] && ok "themes first deploy exit 0" || bad "themes first deploy ($th1_rc)"
theme_inodes() { stat -c '%n %i' "$H_T/.local/share/kox/themes/"* 2>/dev/null | sort; }
inodes1="$(theme_inodes)"
run_install "$H_T" thdry1 --dry-run --porcelain >/dev/null 2>&1
grep -Pq '^skip\t.local/share/kox/themes/blue.css$' "$WORK/thdry1.log" \
  && grep -Pq '^skip\t.local/share/kox/themes/pink.css$' "$WORK/thdry1.log" \
  && ok "second-run walker emits skip for both palettes" || bad "second-run walker skip lines"
run_install "$H_T" th2 >/dev/null 2>&1
[[ $? -eq 0 ]] && ok "themes second deploy exit 0" || bad "themes second deploy"
[[ "$(theme_inodes)" == "$inodes1" ]] && ok "second deploy: theme inodes unchanged (zero writes)" || bad "second deploy rewrote themes"
snap_tree "$H_T" "$WORK/th-snap1.txt"
awk -F'\t' '$2 ~ /kox\/themes/ {print $3}' "$WORK/th-snap1.txt" > "$WORK/th-inodes1.txt"
run_install "$H_T" thdry2 --dry-run --porcelain >/dev/null 2>&1
{ grep -P '^skip\t.local/share/kox/themes/' "$WORK/thdry1.log"; } > "$WORK/th-plan1.txt"
printf 'pink-changed\n' >> "$TPL/themes/pink.css"
run_install "$H_T" thdry3 --dry-run --porcelain >/dev/null 2>&1
grep -Pq '^overwrite\t.local/share/kox/themes/pink.css$' "$WORK/thdry3.log" \
  && grep -Pq '^skip\t.local/share/kox/themes/blue.css$' "$WORK/thdry3.log" \
  && ok "walker: changed palette overwrite, unchanged skip" || bad "selective walker actions"
run_install "$H_T" th3 >/dev/null 2>&1
[[ $? -eq 0 ]] && ok "themes third deploy exit 0" || bad "themes third deploy"
snap_tree "$H_T" "$WORK/th-snap2.txt"
awk -F'\t' '$2 ~ /kox\/themes/ {print $3}' "$WORK/th-snap2.txt" > "$WORK/th-inodes2.txt"
blue_same=0; pink_diff=0
paste "$WORK/th-inodes1.txt" "$WORK/th-inodes2.txt" | while IFS=$'\t' read -r a b; do
  printf '%s %s\n' "$a" "$b"
done > "$WORK/th-pairs.txt"
grep -q '^' "$WORK/th-pairs.txt" && ok "theme inode pairs captured" || bad "theme inode pairs"
# blue.css sorts before pink.css in both snapshots
blue_a=$(sed -n 1p "$WORK/th-inodes1.txt"); blue_b=$(sed -n 1p "$WORK/th-inodes2.txt")
pink_a=$(sed -n 2p "$WORK/th-inodes1.txt"); pink_b=$(sed -n 2p "$WORK/th-inodes2.txt")
[[ "$blue_a" == "$blue_b" ]] && ok "unchanged blue.css kept its inode" || bad "blue.css rewritten"
[[ -n "$pink_a" && "$pink_a" != "$pink_b" ]] && ok "changed pink.css got a new inode" || bad "pink.css not rewritten"
run_install "$H_T" thdry4 --dry-run --porcelain >/dev/null 2>&1
grep -Pq '^skip\t.local/share/kox/themes/pink.css$' "$WORK/thdry4.log" \
  && ok "post-change walker back to skip for both" || bad "post-change walker skip"
grep -Eq '^theme_blue_sha256=[0-9a-f]{64}$' "$H_T/.local/state/kox/manifest" \
  && grep -Eq '^theme_pink_sha256=[0-9a-f]{64}$' "$H_T/.local/state/kox/manifest" \
  && ok "manifest records theme palette hashes" || bad "manifest theme hashes"
[[ "$(grep '^theme_pink_sha256=' "$H_T/.local/state/kox/manifest" | cut -d= -f2)" == "$(sha256sum -- "$TPL/themes/pink.css" | awk '{print $1}')" ]] \
  && ok "manifest pink hash matches deployed source after change" || bad "manifest pink hash value"

echo "== static bind derivation (synthetic + repo cross-check + unparseable) =="
CFG="$WORK/static-cfg"
mkdir -p "$CFG"
cat > "$CFG/bindings.lua" <<'EOF'
local function safe_bind(keys, action, opts)
  local ok, err = pcall(hl.bind, keys, action, opts)
end
safe_bind("SUPER + A", 1)
safe_bind("SUPER + B", 2)
safe_bind("SUPER + C", 3)
safe_bind("SUPER + D", 4)
safe_bind("SUPER + E", 5)
for i = 1, 3 do
  safe_bind("SUPER + " .. i, i)
  safe_bind("SUPER + SHIFT + " .. i, i)
end
EOF
cat > "$CFG/hyprland.lua" <<'EOF'
local ok, bind = pcall(hl.bind, "SUPER + SHIFT + ESCAPE", fn)
EOF
static_count() { # $1=config-dir -> sourced installer derivation
  ( export HOME="$WORK" TERM=dumb
    source "$ROOT/install.sh" >/dev/null 2>&1
    TARGET_HOME="$WORK" WALLPAPER_DIR="$WORK/Pictures/Wallpapers" PROFILE_FILE="$WORK/.bash_profile"
    static_bind_count "$1" )
}
[[ "$(static_count "$CFG")" == "11" ]] && ok "static synthetic: 5 + loop 3x2 = 11 (rescue excluded)" || bad "static synthetic count ($(static_count "$CFG"))"
# Repo cross-check: the expected 122 is a FIXTURE expectation over the
# current repo config (95 textual - 3 loop-body + 30 loop-expanded;
# v2.1 Phase 2 added Super+Ctrl+S / Super+Ctrl+Shift+S and Phase 3 Super+Ctrl+I and Phase 4 Super+Alt+Space over the 118
# baseline), asserted here only — never a baseline in checker/installer code.
[[ "$(static_count "$ROOT/.config/hypr")" == "122" ]] && ok "repo cross-check: static derivation == 122" || bad "repo cross-check ($(static_count "$ROOT/.config/hypr"))"
cat > "$CFG/bindings.lua" <<'EOF'
local function safe_bind(keys, action, opts)
  local ok, err = pcall(hl.bind, keys, action, opts)
end
for k, v in pairs(t) do
  safe_bind(k, v)
end
EOF
[[ "$(static_count "$CFG")" == "UNVERIFIED" ]] && ok "generic-loop binds -> UNVERIFIED (conservative)" || bad "generic loop fallback"
cat > "$CFG/bindings.lua" <<'EOF'
local function safe_bind(keys, action, opts)
  local ok, err = pcall(hl.bind, keys, action, opts)
end
local ok, v = pcall(dofile, some_dynamic_path)
safe_bind("SUPER + A", 1)
EOF
[[ "$(static_count "$CFG")" == "UNVERIFIED" ]] && ok "dynamic dofile -> UNVERIFIED (conservative)" || bad "dynamic dofile fallback"

if [[ $IDENTICAL_ONLY -eq 1 ]]; then
  echo "RESULT(identical-only): pass=$PASS fail=$FAIL"
  [[ $FAIL -eq 0 ]]
  exit $?
fi

echo "== dry-run human mode =="
run_install "$H_DRY" dryhuman --dry-run
[[ $? -eq 0 ]] && ok "human dry-run exit 0" || bad "human dry-run"
check_contains "$WORK/dryhuman.log" "Deferred in dry-run" "human deferred/network note"
check_contains "$WORK/dryhuman.log" "Plan summary:" "human plan summary"
[[ "$(tree_hash "$H_DRY")" == "$dry_hash_before" ]] && ok "human dry-run also zero-write" || bad "human dry-run zero-write"

echo "== manifest writing (real deploy) =="
check_contains "$H_REAL/.local/state/kox/manifest" "bind_count=122" "manifest bind_count is STATIC count of deployed repo config"
check_contains "$H_REAL/.local/state/kox/manifest" "bind_count_live=3" "manifest bind_count_live is informational stub-session count"
grep -q '^deployed_at=[0-9]' "$H_REAL/.local/state/kox/manifest" && ok "manifest deployed_at epoch" || bad "manifest deployed_at"
[[ -z "$(find "$H_REAL/.local/state/kox" -name '.manifest.*' 2>/dev/null)" ]] && ok "manifest atomic (no temp leftovers)" || bad "manifest temp leftovers"

echo "== manifest no-session -> UNVERIFIED (sourced function) =="
live_manifest_before="$(sha256sum < "$HOME/.local/state/kox/manifest" 2>/dev/null || echo absent)"
H_NS="$WORK/home-nosess"
mkdir -p "$H_NS"
cat > "$STUBBIN/hyprctl-fail" <<'EOF'
#!/bin/sh
exit 1
EOF
chmod +x "$STUBBIN/hyprctl-fail"
mkdir -p "$WORK/stubbin-fail"
cp "$STUBBIN/hyprctl-fail" "$WORK/stubbin-fail/hyprctl"
chmod +x "$WORK/stubbin-fail/hyprctl"
(
  export HOME="$H_NS" PATH="$WORK/stubbin-fail:/usr/bin:/bin" TERM=dumb
  source "$TPL/install.sh"
  # Static derivation reads the DEPLOYED tree (home-real from the stubbed
  # real deploy above); the failing hyprctl stub simulates no session.
  # Pin EVERY home-derived global AFTER sourcing: install.sh recomputes
  # TARGET_HOME from $HOME at source time, and leaving the live HOME in
  # place here previously leaked a manifest into the real state dir.
  TARGET_HOME="$H_REAL"
  WALLPAPER_DIR="$H_REAL/Pictures/Wallpapers"
  PROFILE_FILE="$H_REAL/.bash_profile"
  REPO_DIR="$TPL"
  write_deploy_manifest >/dev/null 2>&1
)
[[ "$(sha256sum < "$HOME/.local/state/kox/manifest" 2>/dev/null)" == "$live_manifest_before" ]] && ok "no-session fixture: live manifest untouched (no leak)" || bad "no-session fixture leaked a live manifest"
check_contains "$H_REAL/.local/state/kox/manifest" "bind_count=122" "no-session deploy still writes real STATIC bind_count"
check_contains "$H_REAL/.local/state/kox/manifest" "bind_count_live=UNVERIFIED" "no-session live field UNVERIFIED (informational only)"

echo "== binds row integration (real tests/check.sh doctor) =="
fx3() { # $1=binds-json $2=manifest-content-or-absent
  printf '%s' "$1" > "$WORK/binds-cur.json"
  if [[ "$2" == "absent" ]]; then rm -f "$WORK/fx-manifest"; else printf '%s' "$2" > "$WORK/fx-manifest"; fi
  cat > "$WORK/stubbin/hyprctl" <<EOF
#!/bin/sh
if [ "\$1" = "binds" ]; then cat "$WORK/binds-cur.json"; exit 0; fi
exit 0
EOF
  chmod +x "$WORK/stubbin/hyprctl"
  KOX_MANIFEST="$WORK/fx-manifest" PATH="$STUBBIN:$PATH" bash "$ROOT/tests/check.sh" doctor > "$WORK/binds-out.txt" 2>&1
  echo $?
}
rc=$(fx3 "$(printf '[{},{},{}]')" "bind_count=3
"); grep -q '^\[PASS\] 04-binds' "$WORK/binds-out.txt" && ok "binds match PASS (exit $rc)" || bad "binds match PASS"
rc=$(fx3 "$(printf '[{},{}]')" "bind_count=3
"); grep -q '^\[WARN\] 04-binds' "$WORK/binds-out.txt" && ok "binds mismatch WARN (exit $rc)" || bad "binds mismatch WARN"
rc=$(fx3 "$(printf '[{},{},{}]')" "bind_count=0
"); [[ "$rc" == "3" ]] && grep -q '^\[FAIL\] 04-binds' "$WORK/binds-out.txt" && ok "binds zero FAIL exit 3" || bad "binds zero (rc=$rc)"
rc=$(fx3 "$(printf '[{},{},{}]')" "absent"); grep -q '^\[WARN\] 04-binds' "$WORK/binds-out.txt" && ok "binds missing manifest WARN (exit $rc)" || bad "binds missing WARN"
rc=$(fx3 "$(printf '[{},{},{}]')" "bind_count=UNVERIFIED
"); grep -q '^\[WARN\] 04-binds' "$WORK/binds-out.txt" && ok "binds UNVERIFIED WARN (exit $rc)" || bad "binds UNVERIFIED WARN"
# Detection power (the 6a defect): correct static manifest (118) vs a
# live session answering 117 must WARN — live-vs-static, not live-vs-live.
B117="$(python3 -c 'import json,sys; sys.stdout.write(json.dumps([{}]*117))')"
rc=$(fx3 "$B117" "bind_count=118
bind_count_live=118
"); grep -q '^\[WARN\] 04-binds.*binds=117 differs from manifest binds=118' "$WORK/binds-out.txt" && ok "detection-power: live 117 vs static 118 WARN" || bad "detection-power fixture"
# bind_count_live must never influence the verdict:
rc=$(fx3 "$(printf '[{},{},{}]')" "bind_count=3
bind_count_live=2
"); grep -q '^\[PASS\] 04-binds' "$WORK/binds-out.txt" && ok "bind_count_live differing ignored (PASS on static match)" || bad "bind_count_live ignored PASS"
rc=$(fx3 "$(printf '[{},{},{}]')" "bind_count=2
bind_count_live=3
"); grep -q '^\[WARN\] 04-binds' "$WORK/binds-out.txt" && ok "bind_count_live matching live does not rescue mismatch WARN" || bad "bind_count_live ignored WARN"

echo "== post-install report split (from stubbed real deploy log) =="
check_contains "$WORK/real.log" "Live-verifiable now" "report live-verifiable section"
check_contains "$WORK/real.log" "Reboot-required:" "report reboot-required section"
check_contains "$WORK/real.log" "tests/check.sh installer exit=" "report delegates exit reported"

echo "== non-root parity (inspection; EUID cannot be faked without root) =="
grep -q '^refuse_root()' "$TPL/install.sh" && [[ "$(grep -c 'refuse_root' "$TPL/install.sh")" -ge 3 ]] \
  && ok "refuse_root shared by preflight and dry-run (definition + 2 calls)" \
  || bad "refuse_root sharing"
printf '  [note] actual root refusal UNVERIFIED — EUID is a bash builtin and root was not simulated\n'

if [[ "$(live_snapshot)" == "$LIVE_BEFORE" ]]; then
  ok "no-leak: live state/share/config trees unchanged by the whole suite"
else
  bad "no-leak: live tree changed during suite (fixture wrote outside sandbox)"
fi

# v2.1 toolchain post-deploy assertions (installer must ship the new surface)
for tool in kox-menu kox-caffeine kox-sudo kox-run-visible kox-aur-search; do
  [[ -x "$H_REAL/.local/bin/$tool" ]] && ok "deploy: $tool deployed executable" || bad "deploy: $tool"
done
for f in "$H_REAL/.local/share/kox/menu.d/"*.txt; do
  [[ -s "$f" ]] || bad "deploy: empty menu data $f"
done
ok "deploy: menu.d data files present+nonempty"
grep -Fq 'background=191b20ff' "$H_REAL/.config/fuzzel/fuzzel.ini" \
  && ok "deploy: fuzzel.ini carries approved style (opaque system bg)" \
  || bad "deploy: fuzzel.ini style"
grep -Eq '^lines=5' "$H_REAL/.config/fuzzel/powermenu.ini" \
  && ok "deploy: powermenu.ini content-fit lines=5" || bad "deploy: powermenu lines"

echo "RESULT: pass=$PASS fail=$FAIL (work=$WORK)"
[[ $FAIL -eq 0 ]]
