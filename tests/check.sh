#!/usr/bin/env bash
# tests/check.sh — K.OX v2 repo-side check runner.
#
# Authority: docs/v2-blueprint.md (the 18-row health list in §4.1, the
# installer contract in §5, the migration phases in §7) + the human's
# Phase 0 implementation prompt (rulings Q1-Q7), recorded in
# docs/v2-contracts.md and docs/v2-ownership.md. This runner is REPO-SIDE
# ONLY: it lives under tests/, is never deployed, and must never be copied
# into ~/.local/bin (ownership row O-6, docs/v2-ownership.md).
#
# Phase 1 scope (preserved verbatim below): the motion contract greps
# and the regen check (contracts C2/C3/C4/C8).
# Phase 6 scope (this file): the manifest-identical test — the dry-run
# walker's planned action set must equal the stubbed real deploy's
# actual action set every run (tests/install-fixtures.sh).
# Phase 2 scope (this file): the unified 18-row health runner — context
# enum, per-context severity policy table, exit-taxonomy aggregation
# (C1/D7), the manifest-aware binds row (C9), and the lock row with
# presence default + gated --lock-probe (C6). The other 16 rows are
# structurally complete stubs ([SKIP] not implemented in Phase 2) for
# later phases to fill without restructuring. Exit codes follow the
# shared taxonomy (contract C1): 0 ok incl. WARN, 1 operational, 2
# refused-unsafe (bad context), 3 health FAIL. Per C4, a Phase 1
# contract/regen failure exits 3 in doctor|update|installer|rollback
# contexts and is report-only WARN in dry-run. The runner never
# auto-fixes or auto-rollbacks; it only reports (D7).
#
# Usage: tests/check.sh <doctor|update|installer|rollback|dry-run>
#        [--lock-probe|--no-lock-probe]
# Environment: KOX_MANIFEST overrides the deploy-manifest path
# (default ${XDG_STATE_HOME:-~/.local/state}/kox/manifest) — sandbox
# fixtures only; the runner itself writes nothing.
# Runnable without root, network, or a live session. Read-only against
# the repo except for sandbox temp dirs; never touches live state.
set -u

CONTEXT="${1:-}"
REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TOKENS="$REPO_ROOT/motion.tokens"
GENERATED_PATHS=(
    ".config/hypr/motion.lua"
    ".config/waybar/theme-motion.css"
    ".config/kox-panel/motion.css"
)

# --- per-context severity policy table (X2; filled in Phase 2) ----------
# Format: policy_for <row> prints ONE severity cell for $CONTEXT.
#   row:      one of the 18 names in ROWS below (blueprint §4.1 order)
#   severity: FAIL | WARN | INFO | SKIP — what a row FAIL means here:
#     FAIL  a FAIL result prints [FAIL], counts failed, exits 3 (D7/C1)
#     WARN  a FAIL result is downgraded to [WARN], exit stays 0
#     INFO  a FAIL result prints [FAIL] and counts failed for the
#           summary, but never sets exit 3 (report-only contexts)
#     SKIP  the row is not run; prints [SKIP] policy-skip, counts skipped
# Columns: row | doctor | update | installer | rollback | dry-run
#   doctor    FAIL     all rows except 19-plymouth INFO (arch-only row;
#                      report-only, REBOOT-REQUIRED rendering)
#   update    FAIL     all rows (post-deploy health; D7 FAIL -> exit 3);
#                      19-plymouth SKIP
#   installer INFO     all rows (§5.2 post-install report; Phase 1 C4
#                      regen/grep failures still exit 3 per C4 — that
#                      gate is repo-side, not a health row)
#   rollback  FAIL     all rows (pre/post gates; Phase 5 fills the rows);
#                      19-plymouth SKIP
#   dry-run   INFO     all rows (preview/report only, never mutates);
#                      19-plymouth SKIP
# No WARN-tier cells are assigned in Phase 2 deliberately: enforce
# contexts must not silently downgrade a health FAIL (D7), and report
# contexts must not affect the exit code. WARN exists as a tier (and as
# a row RESULT, e.g. binds-manifest WARN per C9) for later phases to
# assign deliberately when a row is implemented. Unknown row -> SKIP.
policy_for() { # policy_for <row> -> severity cell for $CONTEXT
    local row="$1"
    case "$CONTEXT:$row" in
        doctor:01-config-errors)        printf 'FAIL\n' ;;
        doctor:02-animation-runtime)    printf 'FAIL\n' ;;
        doctor:03-mako-slide-rule)      printf 'FAIL\n' ;;
        doctor:04-binds)                printf 'FAIL\n' ;;
        doctor:05-one-waybar)           printf 'FAIL\n' ;;
        doctor:06-panel-daemon)         printf 'FAIL\n' ;;
        doctor:07-mako-alive)           printf 'FAIL\n' ;;
        doctor:08-bluetooth)            printf 'FAIL\n' ;;
        doctor:09-scale-consistency)    printf 'FAIL\n' ;;
        doctor:10-theme-consistency)    printf 'FAIL\n' ;;
        doctor:11-wallpaper)            printf 'FAIL\n' ;;
        doctor:12-bar)                  printf 'FAIL\n' ;;
        doctor:13-cursor)               printf 'FAIL\n' ;;
        doctor:14-services-enabled)     printf 'FAIL\n' ;;
        doctor:15-bluez-polkit)         printf 'FAIL\n' ;;
        doctor:16-kitty-guard)          printf 'FAIL\n' ;;
        doctor:17-lock)                 printf 'FAIL\n' ;;
        doctor:18-pipewire-privileges)  printf 'FAIL\n' ;;
        doctor:19-plymouth)             printf 'INFO\n' ;;  # arch-only, report-only
        doctor:20-sudo-safety)          printf 'FAIL\n' ;;  # v2.1 Phase 2 (C13)
        update:20-sudo-safety)   printf 'INFO\n' ;;  # v2.1 Phase 2 policy
        installer:20-sudo-safety) printf 'INFO\n' ;;
        rollback:20-sudo-safety)  printf 'INFO\n' ;;
        dry-run:20-sudo-safety)   printf 'SKIP\n' ;;
        update:19-plymouth)    printf 'SKIP\n' ;;
        installer:19-plymouth) printf 'INFO\n' ;;
        rollback:19-plymouth)  printf 'SKIP\n' ;;
        dry-run:19-plymouth)   printf 'SKIP\n' ;;
        update:*)    printf 'FAIL\n' ;;  # D7: post-update FAIL -> exit 3
        installer:*) printf 'INFO\n' ;;  # §5.2 report-only for health rows
        rollback:*)  printf 'FAIL\n' ;;  # pre/post gates, Phase 5
        dry-run:*)   printf 'INFO\n' ;;  # preview only, never mutates
        *)           printf 'SKIP\n' ;;
    esac
}

ROWS=(
    01-config-errors 02-animation-runtime 03-mako-slide-rule 04-binds
    05-one-waybar 06-panel-daemon 07-mako-alive 08-bluetooth
    09-scale-consistency 10-theme-consistency 11-wallpaper 12-bar
    13-cursor 14-services-enabled 15-bluez-polkit 16-kitty-guard
    17-lock 18-pipewire-privileges 19-plymouth 20-sudo-safety
)

review_stub() { # Phase 0 stubs: named now, implemented in their phases.
    printf '  [stub] %s — wired in Phase %s\n' "$1" "$2"
}

# --- Phase 1: motion contract greps + regen check (C2/C3/C4/C8) ----------
# Patterns are documented inline at each check. Values are always derived
# from motion.tokens at runtime — this file contains no motion value of
# its own (the tiers/curves/exceptions live only in the token file).
# The dirty worktree files are only ever READ here (grep), never written.

CHECK_FAIL=0
p1_pass() { printf '  [PASS] %s\n' "$1"; }
p1_fail() { printf '  [FAIL] %s\n' "$1"; CHECK_FAIL=1; }

token_value() { # token_value <key> -> value (first match) or empty
    grep -m1 -F "$1=" "$TOKENS" 2>/dev/null | cut -d= -f2- || true
}

deci_of() { # ms -> Hyprland deciseconds, v1 formatting (mirrors generator)
    local ms=$1
    local whole=$((ms / 100))
    local rem=$((ms % 100))
    if (( rem == 0 )); then
        printf '%s' "$whole"
    elif (( rem % 10 == 0 )); then
        printf '%s.%s' "$whole" "$((rem / 10))"
    else
        printf '%s.%02d' "$whole" "$rem"
    fi
}

css_dur_to_ms() { # 0.15s / 200ms -> integer ms
    local tok="$1"
    awk -v t="$tok" 'BEGIN {
        if (t ~ /ms$/) { sub(/ms$/, "", t); print t }
        else { sub(/s$/, "", t); printf "%d", t * 1000 + 0.5 }
    }'
}

in_set() { # in_set <needle> <space-separated set>
    case " $2 " in *" $1 "*) return 0 ;; *) return 1 ;; esac
}

phase1_checks() {
    printf 'check.sh: Phase 1 motion contract checks\n'

    if [[ ! -r "$TOKENS" ]]; then
        p1_fail "motion.tokens missing or unreadable ($TOKENS)"
        return 1
    fi

    local micro fast base oc oe micro_curve
    micro="$(token_value duration.micro.ms)"
    fast="$(token_value duration.fast.ms)"
    base="$(token_value duration.base.ms)"
    oc="$(token_value curve.outCubic.bezier)"
    oe="$(token_value curve.outExpo.bezier)"
    micro_curve="$(token_value curve.micro)"

    # G1: tiers + curves are exactly the frozen v1 values (D1/Q7).
    if [[ "$micro" == "150" && "$fast" == "200" && "$base" == "250" ]]; then
        p1_pass "duration tiers are micro=150 fast=200 base=250"
    else
        p1_fail "duration tiers drifted (micro=$micro fast=$fast base=$base, want 150/200/250)"
    fi
    if [[ "$oc" == "0.05,0.9,0.1,1.0" && "$oe" == "0.16,1.0,0.3,1.0" && "$micro_curve" == "ease" ]]; then
        p1_pass "curve families are v1 koxOutCubic/koxOutExpo + micro ease"
    else
        p1_fail "curve tokens drifted (outCubic=$oc outExpo=$oe micro=$micro_curve)"
    fi

    # Bar CSS surfaces (repo style.css + every bar-style template).
    local -a bar_files=("$REPO_ROOT/.config/waybar/style.css")
    local f
    for f in "$REPO_ROOT"/bar-styles/*/style.template.css; do
        bar_files+=("$f")
    done

    # G2: every CSS transition/animation duration in the bar surfaces is
    # a tier value, or the recording-pulse exception duration (1s).
    local allowed_css="$micro $fast $base 1000"
    local tok ms bad=""
    # Scoped to transition:/animation: declaration lines (+1 continuation
    # line for the wrapped workspace transition), so unrelated numbers
    # in the stylesheets are never mistaken for motion durations.
    while IFS= read -r tok; do
        [[ -n "$tok" ]] || continue
        ms="$(css_dur_to_ms "$tok")"
        in_set "$ms" "$allowed_css" || bad="$bad $ms($tok)"
    done < <(grep -hA1 -E 'transition:|animation:' "${bar_files[@]}" 2>/dev/null \
             | grep -oE '[0-9]+(\.[0-9]+)?(ms|s)\b' | sort -u)
    if [[ -z "$bad" ]]; then
        p1_pass "bar CSS transition/animation durations all in tiers + recording exception"
    else
        p1_fail "bar CSS hardcoded duration outside tokens:$bad"
    fi

    # G3: every cubic-bezier() in bar CSS + kox-panel is a token curve.
    local oc_norm="cubic-bezier(${oc//[[:space:]]/})"
    local oe_norm="cubic-bezier(${oe//[[:space:]]/})"
    bad=""
    while IFS= read -r tok; do
        [[ -n "$tok" ]] || continue
        local norm="${tok//[[:space:]]/}"
        if [[ "$norm" != "$oc_norm" && "$norm" != "$oe_norm" ]]; then
            bad="$bad $tok"
        fi
    done < <(grep -rhoE 'cubic-bezier\([^)]*\)' "${bar_files[@]}" "$REPO_ROOT/.local/bin/kox-panel" 2>/dev/null | sort -u)
    if [[ -z "$bad" ]]; then
        p1_pass "all cubic-bezier() literals are token curves (koxOutCubic/koxOutExpo)"
    else
        p1_fail "hardcoded curve outside tokens:$bad"
    fi

    # G4: kox-panel transition constant + CSS legs equal the fast tier.
    local panel_ms
    panel_ms="$(grep -m1 -oE '^PANEL_TRANSITION_MS = [0-9]+' "$REPO_ROOT/.local/bin/kox-panel" | grep -oE '[0-9]+$' || true)"
    if [[ "$panel_ms" == "$fast" ]]; then
        p1_pass "kox-panel PANEL_TRANSITION_MS == fast ($fast)"
    else
        p1_fail "kox-panel PANEL_TRANSITION_MS=$panel_ms (want fast=$fast)"
    fi
    bad=""
    while IFS= read -r tok; do
        [[ -n "$tok" ]] || continue
        ms="$(css_dur_to_ms "$tok")"
        [[ "$ms" == "$fast" ]] || bad="$bad $ms"
    done < <(grep -A2 -E 'transition:' "$REPO_ROOT/.local/bin/kox-panel" 2>/dev/null \
             | grep -oE '[0-9]+(\.[0-9]+)?(ms|s)\b' | sort -u)
    if [[ -z "$bad" ]]; then
        p1_pass "kox-panel CSS transition legs all == fast"
    else
        p1_fail "kox-panel CSS duration outside fast tier:$bad"
    fi

    # G5: Hyprland looknfeel.lua curves + speeds match tokens (deciseconds
    # conversion verified against generator arithmetic), and the kox
    # runtime constants agree (read-only grep of .local/bin/kox).
    local lf="$REPO_ROOT/.config/hypr/looknfeel.lua"
    local -a oc_pts=() oe_pts=()
    IFS=',' read -ra oc_pts <<< "$oc"
    IFS=',' read -ra oe_pts <<< "$oe"
    local oc_lua="{ { ${oc_pts[0]:-}, ${oc_pts[1]:-} }, { ${oc_pts[2]:-}, ${oc_pts[3]:-} } }"
    local oe_lua="{ { ${oe_pts[0]:-}, ${oe_pts[1]:-} }, { ${oe_pts[2]:-}, ${oe_pts[3]:-} } }"
    if grep -Fq "$oc_lua" "$lf" && grep -Fq "$oe_lua" "$lf"; then
        p1_pass "looknfeel.lua bezier points match token curves"
    else
        p1_fail "looknfeel.lua bezier points drifted from token curves"
    fi
    local allowed_deci="$(deci_of "$micro") $(deci_of "$fast") $(deci_of "$base")"
    bad=""
    while IFS= read -r tok; do
        [[ -n "$tok" ]] || continue
        in_set "$tok" "$allowed_deci" || bad="$bad $tok"
    done < <(grep -oE 'speed = [0-9]+\.?[0-9]*' "$lf" | grep -oE '[0-9]+\.?[0-9]*$' | sort -u)
    if [[ -z "$bad" ]] \
        && grep -Fq "speed = $(deci_of "$base")," "$lf" \
        && grep -Fq "speed = $(deci_of "$fast")," "$lf"; then
        p1_pass "looknfeel.lua speeds are tier deciseconds (base + fast present)"
    else
        p1_fail "looknfeel.lua speed drift:$bad (allowed: $allowed_deci)"
    fi
    # Fuzzel's layer-surface namespace is "launcher" (verified live via
    # hyprctl layers). A rule matching "fuzzel" never fires and falls back
    # to the generic layers fade.
    if grep -Fq 'namespace = "launcher"' "$lf" \
        && grep -Fq 'no_anim = true' "$lf"; then
        p1_pass "looknfeel.lua fuzzel layer rule matches launcher + no_anim"
    else
        p1_fail "looknfeel.lua fuzzel layer rule must use namespace launcher + no_anim=true"
    fi
    if grep -Fq "KOX_ANIM_SPEED=\"$(deci_of "$base")\"" "$REPO_ROOT/.local/bin/kox" \
        && grep -Fq "KOX_LAYER_SPEED=\"$(deci_of "$fast")\"" "$REPO_ROOT/.local/bin/kox"; then
        p1_pass "kox verify_animations constants match token deciseconds"
    else
        p1_fail "kox KOX_ANIM_SPEED/KOX_LAYER_SPEED drifted from token deciseconds"
    fi

    # G6: coverflow picker motion property equals fast + OutCubic.
    # (Its other interval: timers are interaction timing, not motion
    # tiers — ground truth §1.3 — and are deliberately out of scope.)
    local cf="$REPO_ROOT/.config/kox-pickers/kox-coverflow.qml"
    if grep -Fq "animDur: $fast" "$cf" && grep -Fq 'animEase: Easing.OutCubic' "$cf"; then
        p1_pass "coverflow animDur/animEase match fast tier + OutCubic"
    else
        p1_fail "coverflow animDur/animEase drifted (want $fast / Easing.OutCubic)"
    fi

    # G7: lockscreen. Easings whitelisted to OutCubic + the lock-shake
    # exception's OutQuad. Every duration:/interval: literal must be a
    # tier, a named lock.* literal, or a shake/flash exception value —
    # and every registry lock value must still occur in lock.qml.
    local lock="$REPO_ROOT/.config/quickshell/lock.qml"
    bad=""
    while IFS= read -r tok; do
        [[ -n "$tok" ]] || continue
        [[ "$tok" == "Easing.OutCubic" || "$tok" == "Easing.OutQuad" ]] || bad="$bad $tok"
    done < <(grep -oE 'Easing\.[A-Za-z]+' "$lock" | sort -u)
    if [[ -z "$bad" ]]; then
        p1_pass "lockscreen easings whitelisted (OutCubic + shake OutQuad exception)"
    else
        p1_fail "lockscreen easing outside whitelist:$bad"
    fi

    local shake_step flash_up flash_down
    shake_step="$(token_value exception.lock-shake.values | grep -oE 'step_ms=[0-9]+' | cut -d= -f2 || true)"
    flash_up="$(token_value exception.lock-flash.values | grep -oE 'up_ms=[0-9]+' | cut -d= -f2 || true)"
    flash_down="$(token_value exception.lock-flash.values | grep -oE 'down_ms=[0-9]+' | cut -d= -f2 || true)"
    local lock_values allowed_lock
    lock_values="$(sed -n 's/^lock\.[^=]*\.ms=\([0-9][0-9]*\)$/\1/p' "$TOKENS" | sort -un)"
    allowed_lock="$(printf '%s\n%s\n%s\n%s\n%s\n%s\n' "$micro" "$fast" "$base" "$shake_step" "$flash_up" "$flash_down" $lock_values | sort -un | tr '\n' ' ')"
    bad=""
    while IFS= read -r tok; do
        [[ -n "$tok" ]] || continue
        in_set "$tok" "$allowed_lock" || bad="$bad $tok"
    done < <(grep -oE '(duration|interval): [0-9]+' "$lock" | grep -oE '[0-9]+$' | sort -un)
    if [[ -z "$bad" ]]; then
        p1_pass "lockscreen duration/interval literals all registered in motion.tokens"
    else
        p1_fail "lockscreen literal not in token registry:$bad"
    fi
    bad=""
    while IFS= read -r tok; do
        [[ -n "$tok" ]] || continue
        grep -qE "(duration|interval): ${tok}([^0-9]|$)" "$lock" || bad="$bad $tok"
    done < <(printf '%s\n' "$lock_values")
    if [[ -z "$bad" ]]; then
        p1_pass "every lock.* registry value still occurs in lock.qml"
    else
        p1_fail "stale lock.* registry value(s) absent from lock.qml:$bad"
    fi

    # G8: OSD exponential-chase constants match the registry (exception,
    # never tier-derived).
    local osd_tok osd_src
    osd_tok="$(token_value exception.osd-chase.values)"
    osd_src="$(grep -oE 'FRAC_TAU_MS = [0-9.]+' "$REPO_ROOT/.local/bin/kox-osd" | awk '{print $3}' || true)"
    if [[ "$osd_tok" == *"tau_frac_ms=${osd_src}"* ]] \
        && [[ "$osd_tok" == *"tau_op_ms=$(grep -oE 'OP_TAU_MS = [0-9.]+' "$REPO_ROOT/.local/bin/kox-osd" | awk '{print $3}')"* ]] \
        && [[ "$osd_tok" == *"hide_ms=$(grep -oE 'HIDE_MS = [0-9]+' "$REPO_ROOT/.local/bin/kox-osd" | awk '{print $3}')"* ]]; then
        p1_pass "kox-osd chase constants match osd-chase exception registry"
    else
        p1_fail "kox-osd constants drifted from osd-chase registry values"
    fi

    # G9: recording pulse identical in every bar surface, matching the
    # registry exception (duration/curve + opacity endpoints).
    local rp_vals rp_dur rp_curve
    rp_vals="$(token_value exception.recording-pulse.values)"
    rp_dur="$(printf '%s' "$rp_vals" | grep -oE 'duration=[^,]+' | cut -d= -f2 || true)"
    rp_curve="$(printf '%s' "$rp_vals" | grep -oE 'curve=[^,]+' | cut -d= -f2 || true)"
    bad=""
    for f in "${bar_files[@]}"; do
        grep -Fq "animation: kox-recording-pulse ${rp_dur} ${rp_curve} infinite alternate" "$f" \
            && grep -q 'opacity: 1;' "$f" && grep -q 'opacity: 0.35;' "$f" \
            || bad="$bad $f"
    done
    if [[ -z "$bad" ]]; then
        p1_pass "recording pulse matches registry in all bar surfaces"
    else
        p1_fail "recording pulse drifted in:$bad"
    fi

    # G10: exceptions registry structure (C8). Exactly the sanctioned
    # names, each with owner + reason + values.
    local sanctioned="lock-flash lock-shake osd-chase plymouth-boot recording-pulse"
    local found
    found="$(sed -n 's/^exception\.\([a-z][a-z-]*\)\.owner=.*/\1/p' "$TOKENS" | sort -u | tr '\n' ' ')"
    found="${found% }"
    local want_sorted
    want_sorted="$(printf '%s\n' $sanctioned | sort -u | tr '\n' ' ')"
    want_sorted="${want_sorted% }"
    if [[ "$found" == "$want_sorted" ]]; then
        p1_pass "exceptions registry names == sanctioned list"
    else
        p1_fail "exceptions registry drift (found: $found; sanctioned: $want_sorted)"
    fi
    bad=""
    local name
    for name in $sanctioned; do
        [[ -n "$(token_value "exception.${name}.owner")" ]] || bad="$bad ${name}.owner"
        [[ -n "$(token_value "exception.${name}.reason")" ]] || bad="$bad ${name}.reason"
        [[ -n "$(token_value "exception.${name}.values")" ]] || bad="$bad ${name}.values"
    done
    if [[ -z "$bad" ]]; then
        p1_pass "every exception has owner + reason + values (C8)"
    else
        p1_fail "exception registry missing fields:$bad"
    fi

    # G11: generated artifact headers (C3) + no timestamps/metadata.
    local header_lua="-- GENERATED — DO NOT EDIT — source: motion.tokens"
    local header_css="/* GENERATED — DO NOT EDIT — source: motion.tokens */"
    bad=""
    for f in "${GENERATED_PATHS[@]}"; do
        if [[ ! -r "$REPO_ROOT/$f" ]]; then
            bad="$bad ${f}(missing)"
            continue
        fi
        local first want="$header_css"
        [[ "$f" == *".lua" ]] && want="$header_lua"
        first="$(head -n 1 "$REPO_ROOT/$f")"
        [[ "$first" == "$want" ]] || bad="$bad ${f}(header)"
        # Metadata scan: the mandated header line is the only permitted
        # match for the date/time/build patterns.
        local hits
        hits="$(grep -inE 'date|time|build|generated.*at' "$REPO_ROOT/$f" 2>/dev/null \
                | grep -vF 'GENERATED — DO NOT EDIT — source: motion.tokens' || true)"
        [[ -z "$hits" ]] || bad="$bad ${f}(metadata)"
    done
    if [[ -z "$bad" ]]; then
        p1_pass "generated artifacts carry exact C3 header, no timestamps/metadata"
    else
        p1_fail "generated artifact header/metadata violations:$bad"
    fi

    # G12: regen check (C4/Q1). Regenerate into a sandbox with the repo
    # kox-scale motion generator; committed artifacts must be
    # byte-identical, and git must show no diff on the generated paths.
    local sandbox
    sandbox="$(mktemp -d)"
    if KOX_MOTION_TOKENS="$TOKENS" KOX_REPO="$REPO_ROOT" \
        bash "$REPO_ROOT/.local/bin/kox-scale" motion "$sandbox" >/dev/null 2>&1; then
        bad=""
        for f in "${GENERATED_PATHS[@]}"; do
            cmp -s "$sandbox/$f" "$REPO_ROOT/$f" || bad="$bad ${f}"
        done
        if [[ -z "$bad" ]]; then
            p1_pass "regen check: sandbox regeneration byte-identical to committed artifacts"
        else
            p1_fail "regen check: stale artifact(s):$bad"
        fi
        if git -C "$REPO_ROOT" diff --exit-code -- "${GENERATED_PATHS[@]}" >/dev/null 2>&1; then
            p1_pass "regen check: git diff clean on generated paths"
        else
            p1_fail "regen check: git diff non-empty on generated paths"
        fi
    else
        p1_fail "regen check: generator failed in sandbox"
    fi
    rm -rf "$sandbox"

    return 0
}

# --- Phase 2: unified 18-row health runner (X2/D5/D6/D7; C1/C6/C9) -------
# One implementation, five contexts, no caller-side row filtering: every
# row runs in every context and policy_for(row) under $CONTEXT decides
# its result means (see the policy table comment above). Results are
# PASS/WARN/FAIL/SKIP; stubs report SKIP with internal success so the
# exit code comes only from real FAIL-tier results. The runner only
# reports — it never fixes, reloads, or rolls back anything (D7).

LOCK_PROBE=0
ROW_RESULT=""
ROW_MSG=""
N_PASS=0
N_WARN=0
N_FAIL=0
N_SKIP=0
ROW_FAIL=0

manifest_path() {
    if [[ -n "${KOX_MANIFEST:-}" ]]; then
        printf '%s\n' "$KOX_MANIFEST"
    else
        printf '%s\n' "${XDG_STATE_HOME:-$HOME/.local/state}/kox/manifest"
    fi
}

live_bind_count() { # echoes live bind count, or nothing when unavailable
    command -v hyprctl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1 || return 0
    local out count
    out="$(hyprctl binds -j 2>/dev/null)" || return 0
    [[ -n "$out" ]] || return 0
    count="$(printf '%s' "$out" | jq length 2>/dev/null)" || return 0
    [[ "$count" =~ ^[0-9]+$ ]] && printf '%s\n' "$count"
    return 0
}

row_binds() { # 04-binds — manifest-aware (C9/D5/Q2), no hardcoded counts
    # Expected value is the STATIC deploy-time derivation recorded as
    # `bind_count=` (Phase 6c): what the deployed config source
    # registers. `bind_count_live=` in the manifest is informational
    # only and is deliberately never read here — comparing live
    # against live could not detect a wrong deploy. Key spellings:
    # canonical `bind_count=` (fallback legacy `binds=` accepted).
    # Values: integer, UNVERIFIED or unknown — the latter are WARN,
    # never FAIL. Missing manifest is WARN (pre-v2 deploy). Live
    # session unavailable is SKIP-with-reason. 0 is the rescue-bind
    # floor and FAILs (C9). Manifest WRITING is deploy-only, never here.
    local manifest expected live
    manifest="$(manifest_path)"
    live="$(live_bind_count)"
    ROW_RESULT=""
    ROW_MSG=""
    if [[ ! -r "$manifest" ]]; then
        ROW_RESULT="WARN"
        ROW_MSG="no manifest at $manifest (pre-v2 deploy); bind count unverified"
        [[ -n "$live" ]] && ROW_MSG="$ROW_MSG; live binds=$live"
        return 0
    fi
    expected="$(grep -m1 '^bind_count=' "$manifest" 2>/dev/null | cut -d= -f2- || true)"
    [[ -n "$expected" ]] || expected="$(grep -m1 '^binds=' "$manifest" 2>/dev/null | cut -d= -f2- || true)"
    expected="$(printf '%s' "$expected" | tr -d ' \r')"
    case "$expected" in
        ""|UNVERIFIED|unknown)
            ROW_RESULT="WARN"
            ROW_MSG="manifest bind_count=${expected:-empty} unverified (deploy-time derivation pending)"
            [[ -n "$live" ]] && ROW_MSG="$ROW_MSG; live binds=$live"
            return 0
            ;;
    esac
    if [[ ! "$expected" =~ ^[0-9]+$ ]]; then
        ROW_RESULT="WARN"
        ROW_MSG="manifest bind_count malformed ('$expected'); treated as unverified"
        return 0
    fi
    if (( 10#$expected == 0 )); then
        ROW_RESULT="FAIL"
        ROW_MSG="manifest bind_count=0 violates the rescue-bind floor (C9)"
        return 0
    fi
    if [[ -z "$live" ]]; then
        ROW_RESULT="SKIP"
        ROW_MSG="live session unavailable (hyprctl binds); manifest binds=$expected not compared"
        return 0
    fi
    if (( 10#$live == 0 )); then
        ROW_RESULT="FAIL"
        ROW_MSG="live bind count 0 violates the rescue-bind floor (manifest binds=$expected)"
        return 0
    fi
    if (( 10#$live == 10#$expected )); then
        ROW_RESULT="PASS"
        ROW_MSG="binds=$live matches manifest"
    else
        ROW_RESULT="WARN"
        ROW_MSG="live binds=$live differs from manifest binds=$expected (drift; WARN per C9)"
    fi
    return 0
}

row_lock() { # 17-lock — presence default; opt-in TTY+doctor probe (C6)
    # NO-GRAB LIMITATION (honest, per C6/D6): lock.qml's KOX_LOCK_DRY
    # mode maps a real Window (WindowStaysOnTopHint + FramelessWindowHint)
    # and runs entrance/focus timers. There is NO headless/offscreen
    # validation mode in the file. The probe is therefore config-load
    # validation only and DOES momentarily surface a window; timeout-
    # bounded (3s, Phase 2 picks the bound per C6) and never a silent
    # PASS. It runs ONLY with --lock-probe, ONLY in doctor context,
    # ONLY when stdout is a TTY. Otherwise: presence-only.
    local qml="$REPO_ROOT/.config/quickshell/lock.qml"
    local pam="$REPO_ROOT/.config/quickshell/pam/lock.conf"
    local missing=""
    [[ -r "$qml" ]] || missing="$missing lock.qml"
    [[ -r "$pam" ]] || missing="$missing pam/lock.conf"
    command -v quickshell >/dev/null 2>&1 || missing="$missing quickshell-binary"
    ROW_RESULT=""
    ROW_MSG=""
    if [[ -n "$missing" ]]; then
        ROW_RESULT="FAIL"
        ROW_MSG="lock surface missing:$missing"
        return 0
    fi
    if (( LOCK_PROBE == 0 )); then
        ROW_RESULT="PASS"
        ROW_MSG="presence-only (lock.qml + pam/lock.conf readable, quickshell on PATH); KOX_LOCK_DRY probe not requested — no-grab limitation applies (C6)"
        return 0
    fi
    if [[ "$CONTEXT" != "doctor" ]]; then
        ROW_RESULT="PASS"
        ROW_MSG="presence-only; probe skipped: doctor context required (C6)"
        return 0
    fi
    if [[ ! -t 1 ]]; then
        ROW_RESULT="PASS"
        ROW_MSG="presence-only; probe skipped: TTY required (C6)"
        return 0
    fi
    if ! command -v timeout >/dev/null 2>&1; then
        ROW_RESULT="WARN"
        ROW_MSG="presence ok; probe unavailable (timeout missing) — no-grab limitation (C6)"
        return 0
    fi
    local rc=0
    KOX_LOCK_DRY=1 timeout -k 2 3 quickshell -p "$qml" >/dev/null 2>&1 || rc=$?
    case "$rc" in
        0)
            ROW_RESULT="PASS"
            ROW_MSG="probe: clean-exit; config-load only — dry run surfaces a window, no headless mode (C6 no-grab limitation)"
            ;;
        124)
            ROW_RESULT="WARN"
            ROW_MSG="probe: surfaced-window (timeout-killed); config-load reached, dry run surfaces a window — no-grab limitation (C6)"
            ;;
        *)
            ROW_RESULT="FAIL"
            ROW_MSG="probe: quickshell exited $rc in dry mode (C6)"
            ;;
    esac
    return 0
}

row_plymouth() { # 19-plymouth — arch-port only (Phase 7b); INFO-tier row
    # Plymouth runs at boot, long before any session: theme presence +
    # embedded motion values are checkable now, splash rendering and
    # service activation are REBOOT-REQUIRED (next boot on the Arch
    # machine). Non-systemd systems SKIP with reason. KOX_PLYMOUTH_SYSTEMD
    # is a fixture seam for the detection branch (tests only).
    local sysd="${KOX_PLYMOUTH_SYSTEMD:-}"
    if [[ -z "$sysd" ]]; then
        [[ -d /run/systemd/system ]] && sysd=1 || sysd=0
    fi
    if [[ "$sysd" != "1" ]]; then
        ROW_RESULT="SKIP"
        ROW_MSG="not a systemd system (Plymouth is arch-port-only)"
        return 0
    fi
    local theme_dir="$REPO_ROOT/plymouth/themes/kox" missing=""
    [[ -r "$theme_dir/kox.plymouth" ]] || missing="$missing kox.plymouth"
    [[ -r "$theme_dir/kox.script" ]] || missing="$missing kox.script"
    [[ -r "$theme_dir/logo.png" ]] || missing="$missing logo.png"
    if [[ -n "$missing" ]]; then
        ROW_RESULT="FAIL"
        ROW_MSG="plymouth theme missing:$missing"
        return 0
    fi
    local base oc
    base="$(token_value duration.base.ms)"
    oc="$(token_value curve.outCubic.bezier)"
    if ! grep -Fq "KOX_MOTION_BASE_MS = $base;" "$theme_dir/kox.script" \
        || ! grep -Fq "KOX_MOTION_OUTCUBIC = \"$oc\";" "$theme_dir/kox.script"; then
        ROW_RESULT="FAIL"
        ROW_MSG="plymouth embedded motion values drifted from motion.tokens (base=$base outCubic=$oc)"
        return 0
    fi
    if ! command -v systemctl >/dev/null 2>&1; then
        ROW_RESULT="SKIP"
        ROW_MSG="systemctl unavailable; service enablement not checkable"
        return 0
    fi
    local unit svc_missing=""
    for unit in plymouth-start plymouth-quit plymouth-quit-wait; do
        systemctl is-enabled --quiet "$unit" 2>/dev/null || svc_missing="$svc_missing $unit"
    done
    if [[ -n "$svc_missing" ]]; then
        ROW_RESULT="FAIL"
        ROW_MSG="plymouth services not enabled:$svc_missing"
        return 0
    fi
    ROW_RESULT="PASS"
    ROW_MSG="theme + embedded motion + services ok; REBOOT-REQUIRED: splash rendering verified only at next boot"
    return 0
}

row_sudo_safety() { # 20-sudo-safety — v2.1 Phase 2 (C12/C13)
    # NEVER invokes sudo in any form (C13). Inspects the kox-sudo state
    # files, the loop PID's liveness, the Wayland socket marker, and
    # the D2 drop-in (visudo -c is a read-only syntax check of one file).
    # FAIL: orphan loop / stale state vs live loop, or invalid drop-in.
    # WARN: drop-in missing (D2 not yet applied by the human).
    # Fixture seams: KOX_SUDO_STATE_DIR, KOX_SUDO_WAYLAND_SOCKET,
    # KOX_SUDO_DROPIN_FILE.
    local dir="${KOX_SUDO_STATE_DIR:-${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/kox}"
    local state="$dir/sudo.state" pidfile="$dir/sudo-loop.pid"
    local dropin="${KOX_SUDO_DROPIN_FILE:-/etc/sudoers.d/kox-timestamp-global}"
    local sock="${KOX_SUDO_WAYLAND_SOCKET:-}"
    if [[ -z "$sock" && -n "${WAYLAND_DISPLAY:-}" ]]; then
        sock="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/$WAYLAND_DISPLAY"
    fi
    ROW_RESULT=""
    ROW_MSG=""
    local fail="" warn=""

    # (c) D2 drop-in presence + validity (read-only).
    if [[ -e "$dropin" ]]; then
        if command -v visudo >/dev/null 2>&1; then
            visudo -cf "$dropin" >/dev/null 2>&1 || fail="$fail dropin-invalid"
        fi
    else
        warn="$warn dropin-missing(D2-not-applied)"
    fi

    # (a)+(b) state/liveness consistency.
    local pid=""
    [[ -r "$pidfile" ]] && pid="$(cat "$pidfile" 2>/dev/null)"
    [[ "$pid" =~ ^[0-9]+$ ]] || pid=""
    local pid_alive=0
    [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null && pid_alive=1
    if [[ -e "$state" && $pid_alive -eq 0 ]]; then
        fail="$fail stale-state-no-live-loop"
    fi
    if [[ ! -e "$state" && $pid_alive -eq 1 ]]; then
        fail="$fail orphan-loop-no-state"
    fi
    if [[ $pid_alive -eq 1 && -n "$sock" && ! -S "$sock" ]]; then
        fail="$fail loop-without-session-marker"
    fi

    if [[ -n "$fail" ]]; then
        ROW_RESULT="FAIL"
        ROW_MSG="sudo-safety:$fail (state=$state pid=${pid:-none} dropin=$dropin; sudo never invoked, C13)"
    elif [[ -n "$warn" ]]; then
        ROW_RESULT="WARN"
        ROW_MSG="sudo-safety:$warn (otherwise consistent; sudo never invoked, C13)"
    else
        ROW_RESULT="PASS"
        ROW_MSG="sudo state/loop consistent; D2 drop-in present+valid (sudo never invoked, C13)"
    fi
    return 0
}

run_row() { # run_row <row-name> — run one row, apply policy, print, count
    local row="$1"
    ROW_RESULT=""
    ROW_MSG=""
    case "$row" in
        04-binds) row_binds ;;
        17-lock)  row_lock ;;
        19-plymouth) row_plymouth ;;
        20-sudo-safety) row_sudo_safety ;;
        *)        ROW_RESULT="SKIP"; ROW_MSG="not implemented in Phase 2" ;;
    esac
    local sev eff="$ROW_RESULT"
    sev="$(policy_for "$row")"
    case "$sev" in
        SKIP)
            eff="SKIP"
            ROW_MSG="policy-skip in $CONTEXT ($ROW_MSG)"
            ;;
        WARN)
            [[ "$ROW_RESULT" == "FAIL" ]] && eff="WARN"
            ;;
        INFO|FAIL)
            : ;; # FAIL result stands; INFO never sets ROW_FAIL below
    esac
    printf '[%s] %s: %s\n' "$eff" "$row" "$ROW_MSG"
    case "$eff" in
        PASS) N_PASS=$((N_PASS + 1)) ;;
        WARN) N_WARN=$((N_WARN + 1)) ;;
        FAIL)
            N_FAIL=$((N_FAIL + 1))
            [[ "$sev" != "INFO" ]] && ROW_FAIL=1
            ;;
        SKIP) N_SKIP=$((N_SKIP + 1)) ;;
    esac
    return 0
}

phase6_manifest_identical() { # dry-run plan == real deploy actual set (Phase 6a)
    local fx="$REPO_ROOT/tests/install-fixtures.sh"
    if [[ ! -r "$fx" ]]; then
        # Fixture trees (e.g. the install fixture's template repo) copy
        # check.sh without the fixture suite; the identical test is
        # covered by the outer run in the real tree.
        p1_pass "manifest-identical skipped (fixture script absent in this tree)"
        return 0
    fi
    local out rc=0
    out="$(mktemp)"
    bash "$fx" --manifest-identical-only >"$out" 2>&1 || rc=$?
    if (( rc == 0 )); then
        p1_pass "manifest-identical: dry-run plan == stubbed real deploy action set (+ negative perturbation detected)"
    else
        p1_fail "manifest-identical test failed (tests/install-fixtures.sh)"
        sed 's/^/    /' "$out"
    fi
    rm -f "$out"
    return 0
}

main() {
    case "$CONTEXT" in
        doctor|update|installer|rollback|dry-run) ;;
        *)
            printf 'check.sh: usage: tests/check.sh <doctor|update|installer|rollback|dry-run> [--lock-probe|--no-lock-probe]\n' >&2
            exit 2
            ;;
    esac

    shift # drop the context; remaining args are flags
    while (( $# > 0 )); do
        case "$1" in
            --lock-probe)    LOCK_PROBE=1 ;;
            --no-lock-probe) LOCK_PROBE=0 ;;
            *)
                printf 'check.sh: unknown argument: %s (operational error, exit 1)\n' "$1" >&2
                exit 1
                ;;
        esac
        shift
    done

    printf 'check.sh: context=%s\n' "$CONTEXT"
    printf 'check.sh: Phase 2 health runner (20 rows incl. 19-plymouth, 20-sudo-safety) + Phase 1 motion contract checks\n'

    local row
    for row in "${ROWS[@]}"; do
        run_row "$row"
    done
    printf '%s passed, %s warned, %s failed, %s skipped\n' \
        "$N_PASS" "$N_WARN" "$N_FAIL" "$N_SKIP"

    phase1_checks
    phase6_manifest_identical

    if (( CHECK_FAIL )) && [[ "$CONTEXT" == "dry-run" ]]; then
        printf 'check.sh: WARN — Phase 1/6 contract failure (report-only in dry-run, C4)\n'
        exit 0
    fi
    if (( ROW_FAIL )); then
        printf 'check.sh: FAIL — health row(s) failed at FAIL tier in %s (exit 3, C1/D7)\n' "$CONTEXT"
        exit 3
    fi
    if (( CHECK_FAIL )); then
        printf 'check.sh: FAIL — Phase 1/6 contract checks failed (exit 3, C1/C4)\n'
        exit 3
    fi
    printf 'check.sh: OK — Phase 2 health rows + Phase 1/6 contract checks passed\n'
    exit 0
}

main "$@"
