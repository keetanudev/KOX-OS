#!/usr/bin/env bash
# tests/check.sh — K.OX v2 repo-side check runner (Phase 0 skeleton).
#
# Authority: docs/v2-blueprint.md (the 18-row health list in §4.1, the
# installer contract in §5, the migration phases in §7) + the human's
# Phase 0 implementation prompt (rulings Q1-Q7), recorded in
# docs/v2-contracts.md and docs/v2-ownership.md. This runner is REPO-SIDE
# ONLY: it lives under tests/, is never deployed, and must never be copied
# into ~/.local/bin (ownership row O-6, docs/v2-ownership.md).
#
# Phase 0 scope: context parsing, the per-context severity/depth policy
# table shape, and stubs for the regen check and contract greps. NO health
# rows are implemented yet (Phase 2). Exit codes follow the shared
# taxonomy (contract C1): 0 ok incl. WARN, 1 operational, 2 refused-unsafe,
# 3 health FAIL.
#
# Usage: tests/check.sh <doctor|update|installer|rollback|dry-run> [extra...]
# Runnable without root, network, or a live session.
set -u

CONTEXT="${1:-}"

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

main() {
    case "$CONTEXT" in
        doctor|update|installer|rollback|dry-run) ;;
        *)
            printf 'check.sh: usage: tests/check.sh <doctor|update|installer|rollback|dry-run>\n' >&2
            exit 2
            ;;
    esac

    printf 'check.sh: context=%s\n' "$CONTEXT"
    printf 'check.sh: Phase 0 skeleton — no checks implemented yet\n'

    local row
    for row in "${ROWS[@]}"; do
        printf '  row %-24s policy=%s not-implemented (Phase 2)\n' \
            "$row" "$(policy_for "$row")"
    done

    review_stub "regen-check" "1"
    review_stub "contract-greps" "1"
    review_stub "sandbox-manifest-identical" "6"

    exit 0
}

main "$@"
