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
# Phase 1 scope (this file): the motion contract greps and the regen
# check (contracts C2/C3/C4/C8), implemented for real. The 18 health
# rows below remain Phase 2 stubs (policy table shape only). Exit codes
# follow the shared taxonomy (contract C1): 0 ok incl. WARN, 1
# operational, 2 refused-unsafe, 3 health FAIL. Per C4, a Phase 1
# contract/regen failure exits 3 in doctor|update|installer|rollback
# contexts and is report-only WARN in dry-run.
#
# Usage: tests/check.sh <doctor|update|installer|rollback|dry-run> [extra...]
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

# --- per-context policy table (shape fixed Phase 0; cells filled Phase 2) --
# Columns: row | doctor | update | installer | rollback | dry-run
# Cell vocabulary: enforce (FAIL -> exit 3) | warn (WARN, exit stays 0) |
# skip (SKIP-with-reason, no policy effect) | report (printed, no effect).
# Phase 2 fills every cell; Phase 0 records the intended depth per row so
# the table itself is reviewable now. "Depth" notes live in the comment
# column of docs/v2-phase-plan.md Phase 2.
policy_for() { # policy_for <row> -> cell for $CONTEXT
    local row="$1"
    case "$CONTEXT:$row" in
        doctor:01-config-errors)        printf 'enforce\n' ;;
        doctor:02-animation-runtime)    printf 'enforce\n' ;;
        doctor:03-mako-slide-rule)      printf 'enforce\n' ;;
        doctor:04-binds)                printf 'enforce\n' ;;
        doctor:05-one-waybar)           printf 'enforce\n' ;;
        doctor:06-panel-daemon)         printf 'enforce\n' ;;
        doctor:07-mako-alive)           printf 'enforce\n' ;;
        doctor:08-bluetooth)            printf 'enforce\n' ;;
        doctor:09-scale-consistency)    printf 'enforce\n' ;;
        doctor:10-theme-consistency)    printf 'enforce\n' ;;
        doctor:11-wallpaper)            printf 'enforce\n' ;;
        doctor:12-bar)                  printf 'enforce\n' ;;
        doctor:13-cursor)               printf 'enforce\n' ;;
        doctor:14-services-enabled)     printf 'enforce\n' ;;
        doctor:15-bluez-polkit)         printf 'enforce\n' ;;
        doctor:16-kitty-guard)          printf 'enforce\n' ;;
        doctor:17-lock)                 printf 'enforce\n' ;;
        doctor:18-pipewire-privileges)  printf 'enforce\n' ;;
        update:*)    printf 'enforce\n' ;;  # D7: post-update FAIL -> exit 3
        installer:*) printf 'report\n'  ;;  # §5.2 report; exit policy Phase 2
        rollback:*)  printf 'enforce\n' ;;  # pre/post gates, Phase 5
        dry-run:*)   printf 'report\n'  ;;  # preview only, never mutates
        *)           printf 'skip\n'    ;;
    esac
}

ROWS=(
    01-config-errors 02-animation-runtime 03-mako-slide-rule 04-binds
    05-one-waybar 06-panel-daemon 07-mako-alive 08-bluetooth
    09-scale-consistency 10-theme-consistency 11-wallpaper 12-bar
    13-cursor 14-services-enabled 15-bluez-polkit 16-kitty-guard
    17-lock 18-pipewire-privileges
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
    local sanctioned="lock-flash lock-shake osd-chase recording-pulse"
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

main() {
    case "$CONTEXT" in
        doctor|update|installer|rollback|dry-run) ;;
        *)
            printf 'check.sh: usage: tests/check.sh <doctor|update|installer|rollback|dry-run>\n' >&2
            exit 2
            ;;
    esac

    printf 'check.sh: context=%s\n' "$CONTEXT"
    printf 'check.sh: Phase 1 motion checks implemented; health rows Phase 2 (stub)\n'

    local row
    for row in "${ROWS[@]}"; do
        printf '  row %-24s policy=%s not-implemented (Phase 2)\n' \
            "$row" "$(policy_for "$row")"
    done

    phase1_checks

    review_stub "sandbox-manifest-identical" "6"

    if (( CHECK_FAIL )); then
        if [[ "$CONTEXT" == "dry-run" ]]; then
            printf 'check.sh: WARN — Phase 1 contract failure (report-only in dry-run, C4)\n'
            exit 0
        fi
        printf 'check.sh: FAIL — Phase 1 contract checks failed (exit 3, C1/C4)\n'
        exit 3
    fi
    printf 'check.sh: OK — Phase 1 contract checks passed\n'
    exit 0
}

main "$@"
