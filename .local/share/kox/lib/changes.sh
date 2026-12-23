#!/usr/bin/env bash
# kox/lib/changes.sh — K.OX "what changed" summary module (v2 Phase 4).
#
# OWNER: `kox update` (implementation detail of an existing owner — not
# a new component, creates no state files, writes nothing). This file
# lives in the sacred-file workaround shape: kox update itself is in
# ~/.local/bin/kox, which Phase 4 may not edit; the deferred one-line
# wiring (capture OLD_HEAD + snapshots, call this module after deploy)
# is task P4-1 (post-v2). Until then this module is exercised only by
# tests/changes-fixtures.sh. Phase 5's rollback journal can supply the
# --from baseline later WITHOUT changing this API: the journal records
# the pre-update HEAD; the module only ever receives explicit refs.
#
# Entry point (stable):
#   kox_changes_summary --from <sha> --to <sha> [options]
#     --repo DIR             git repo for the git/appearance legs
#                            (default $KOX_REPO, else $PWD)
#     --pkgs-from FILE       package snapshot "name version" lines
#     --pkgs-to FILE         (both required for a package verdict;
#                            neither sent by Phase 4 fixtures is
#                            UNVERIFIED, one alone is UNVERIFIED too)
#     --state-before DIR     HOME-like root with .config/kox/pickers/*
#     --state-after DIR      and .config/kox/ui-scale (appearance leg;
#                            both or neither, else that subsection is
#                            UNVERIFIED)
#     --check-script PATH    health runner for the runtime leg
#                            (default $KOX_CHANGES_CHECK_SCRIPT, else
#                            <repo>/tests/check.sh)
#     --no-runtime           skip the runtime leg (report UNVERIFIED)
#     --porcelain            machine-readable key=value output
#     --with-timestamp       opt-in timestamp line (default: none, so
#                            fixture output is byte-comparable)
#   Executed directly, the file forwards to kox_changes_summary.
#
# Legs (each degrades to UNVERIFIED, never fabricated, never blocking):
#   git       --from/--to commits + changed paths + branch context.
#             Missing/unknown refs -> UNVERIFIED (exit stays 0).
#   package   added/removed/version-changed + downgrades FLAGGED.
#             Read-only by construction: diffs two snapshot FILES;
#             never invokes pacman. vercmp(1) (read-only) classifies
#             upgrades vs downgrades when present.
#   appearance committed appearance paths (motion.tokens, motion
#             artifacts, themes/, bar-styles/, waybar theme CSS,
#             looknfeel.lua) diffed between the refs, plus optional
#             live-state comparison (pickers/* + ui-scale) between
#             --state-before/--state-after roots. No deltas prints
#             exactly "appearance preserved".
#   runtime   calls `tests/check.sh update` and reports its exit code
#             + summary line. It reimplements NO health row (X2) and
#             does not adopt the runner's exit code: report-only.
#
# Exit codes: 0 ok (incl. UNVERIFIED legs), 1 operational error
# (bad usage, unreadable explicitly-supplied file, git/vercmp hard
# failure), 2 refused-unsafe (reserved: no Phase 4 path returns it;
# Phase 5 journal refusals will). NEVER 3 — this summary is not a
# health verdict (C1).

_kox_changes_join_csv() { local IFS=,; printf '%s' "$*"; }

kox_changes_summary() {
    local from_ref="" to_ref="" repo="${KOX_REPO:-$PWD}"
    local pkgs_from="" pkgs_to="" state_before="" state_after=""
    local check_script="" no_runtime=0 porcelain=0 with_ts=0

    while (( $# > 0 )); do
        case "$1" in
            --from)          (( $# >= 2 )) || return 1; from_ref="$2"; shift 2 ;;
            --to)            (( $# >= 2 )) || return 1; to_ref="$2"; shift 2 ;;
            --repo)          (( $# >= 2 )) || return 1; repo="$2"; shift 2 ;;
            --pkgs-from)     (( $# >= 2 )) || return 1; pkgs_from="$2"; shift 2 ;;
            --pkgs-to)       (( $# >= 2 )) || return 1; pkgs_to="$2"; shift 2 ;;
            --state-before)  (( $# >= 2 )) || return 1; state_before="$2"; shift 2 ;;
            --state-after)   (( $# >= 2 )) || return 1; state_after="$2"; shift 2 ;;
            --check-script)  (( $# >= 2 )) || return 1; check_script="$2"; shift 2 ;;
            --no-runtime)    no_runtime=1; shift ;;
            --porcelain)     porcelain=1; shift ;;
            --with-timestamp) with_ts=1; shift ;;
            *)
                printf 'kox-changes: unknown argument: %s\n' "$1" >&2
                return 1
                ;;
        esac
    done
    if [[ -z "$from_ref" || -z "$to_ref" ]]; then
        printf 'kox-changes: --from and --to are required\n' >&2
        return 1
    fi
    if [[ -n "$pkgs_from" && ! -r "$pkgs_from" ]]; then
        printf 'kox-changes: cannot read --pkgs-from: %s\n' "$pkgs_from" >&2
        return 1
    fi
    if [[ -n "$pkgs_to" && ! -r "$pkgs_to" ]]; then
        printf 'kox-changes: cannot read --pkgs-to: %s\n' "$pkgs_to" >&2
        return 1
    fi
    if [[ -z "$check_script" && -n "${KOX_CHANGES_CHECK_SCRIPT:-}" ]]; then
        check_script="$KOX_CHANGES_CHECK_SCRIPT"
    fi
    [[ -n "$check_script" ]] || check_script="$repo/tests/check.sh"

    # Output accumulators (human lines + porcelain keys stay in sync).
    local -a human=()
    local p_git_from="unverified" p_git_to="unverified" p_git_commits="unverified"
    local p_git_paths="unverified" p_git_branch="unverified"
    local p_pkg_status="unverified" p_pkg_added="-" p_pkg_removed="-"
    local p_pkg_upgraded="-" p_pkg_downgraded="-" p_pkg_changed="-"
    local p_app_status="unverified" p_app_preserved="unverified"
    local p_run_status="unverified" p_run_exit="unverified" p_run_summary="-"
    (( with_ts )) && human+=("timestamp: $(date +%s)")

    # ---- git leg ------------------------------------------------------
    local from_sha="" to_sha=""
    if [[ -d "$repo/.git" || -f "$repo/.git" ]]; then
        from_sha="$(git -C "$repo" rev-parse --verify --quiet "${from_ref}^{commit}" 2>/dev/null || true)"
        to_sha="$(git -C "$repo" rev-parse --verify --quiet "${to_ref}^{commit}" 2>/dev/null || true)"
    fi
    local app_paths=(
        "motion.tokens"
        ".config/hypr/motion.lua"
        ".config/waybar/theme-motion.css"
        ".config/kox-panel/motion.css"
        ".config/waybar/theme-accent.css"
        ".config/waybar/theme-scale.css"
        ".config/hypr/looknfeel.lua"
        "themes"
        "bar-styles"
    )
    local -a app_changed=()
    if [[ -n "$from_sha" && -n "$to_sha" ]]; then
        p_git_from="$from_sha"
        p_git_to="$to_sha"
        local cur_branch to_branch
        cur_branch="$(git -C "$repo" symbolic-ref --short -q HEAD 2>/dev/null || true)"
        to_branch="$(git -C "$repo" branch --contains "$to_sha" 2>/dev/null | head -n 1 | sed 's/^[*+ ]*//' || true)"
        p_git_branch="${cur_branch:-detached}"
        [[ -n "$to_branch" ]] || to_branch="none"
        local n_commits all_commits shown_commits
        n_commits="$(git -C "$repo" rev-list --count "${from_sha}..${to_sha}" 2>/dev/null || true)"
        if [[ ! "$n_commits" =~ ^[0-9]+$ ]]; then
            printf 'kox-changes: git rev-list failed\n' >&2
            return 1
        fi
        p_git_commits="$n_commits"
        all_commits="$(git -C "$repo" log --format='%h %s' "${from_sha}..${to_sha}" 2>/dev/null || true)"
        local -a changed_paths=()
        local line
        while IFS= read -r line; do
            [[ -n "$line" ]] && changed_paths+=("$line")
        done < <(git -C "$repo" diff --name-status "${from_sha}" "${to_sha}" 2>/dev/null || true)
        p_git_paths="${#changed_paths[@]}"

        human+=("== git ==")
        human+=("from: $from_sha")
        human+=("to: $to_sha")
        human+=("branch: $p_git_branch (to: $to_branch)")
        if [[ "$from_sha" == "$to_sha" ]]; then
            human+=("already current (0 commits)")
        else
            human+=("commits: $n_commits")
            shown_commits="$(printf '%s\n' "$all_commits" | grep -v '^$' | head -n 50 || true)"
            [[ -n "$shown_commits" ]] && while IFS= read -r line; do human+=("  $line"); done <<< "$shown_commits"
            (( n_commits > 50 )) && human+=("  ... and $((n_commits - 50)) more commits")
            human+=("paths: ${#changed_paths[@]} changed")
            local i=0
            for line in "${changed_paths[@]}"; do
                (( i >= 50 )) && break
                human+=("  $line")
                i=$((i + 1))
            done
            (( ${#changed_paths[@]} > 50 )) && human+=("  ... and $(( ${#changed_paths[@]} - 50 )) more paths")
        fi

        # Appearance (committed paths) between the same refs.
        while IFS= read -r line; do
            [[ -n "$line" ]] && app_changed+=("$line")
        done < <(git -C "$repo" diff --name-status "${from_sha}" "${to_sha}" -- "${app_paths[@]}" 2>/dev/null || true)
    else
        human+=("== git ==")
        human+=("UNVERIFIED: baseline ref(s) unresolvable (from=$from_ref to=$to_ref)")
    fi

    # ---- package leg ----------------------------------------------------
    human+=("== package ==")
    if [[ -n "$pkgs_from" && -n "$pkgs_to" ]]; then
        local -A from_v=() to_v=()
        local name ver rest
        while IFS= read -r line; do
            [[ "$line" =~ ^[[:space:]]*(#|$) ]] && continue
            name="${line%%[[:space:]]*}"
            rest="${line#"$name"}"
            ver="$(printf '%s' "$rest" | awk '{print $1}')"
            [[ -n "$name" && -n "$ver" ]] && from_v["$name"]="$ver"
        done < "$pkgs_from"
        while IFS= read -r line; do
            [[ "$line" =~ ^[[:space:]]*(#|$) ]] && continue
            name="${line%%[[:space:]]*}"
            rest="${line#"$name"}"
            ver="$(printf '%s' "$rest" | awk '{print $1}')"
            [[ -n "$name" && -n "$ver" ]] && to_v["$name"]="$ver"
        done < "$pkgs_to"

        local -a added=() removed=() upgraded=() downgraded=() changed=()
        local k sorted_from sorted_to
        sorted_from="$(printf '%s\n' "${!from_v[@]}" | sort)"
        sorted_to="$(printf '%s\n' "${!to_v[@]}" | sort)"
        while IFS= read -r k; do
            [[ -n "$k" ]] || continue
            if [[ -z "${to_v[$k]:-}" ]]; then
                removed+=("$k")
            elif [[ "${from_v[$k]}" != "${to_v[$k]}" ]]; then
                if command -v vercmp >/dev/null 2>&1; then
                    vercmp "${from_v[$k]}" "${to_v[$k]}" >/dev/null 2>&1
                    # vercmp exit: 0 equal, 1 = first greater (downgrade
                    # here), 255 = first smaller (upgrade here).
                    case $? in
                        0) ;;
                        255) upgraded+=("$k ${from_v[$k]} -> ${to_v[$k]}") ;;
                        1) downgraded+=("$k ${from_v[$k]} -> ${to_v[$k]}") ;;
                        *) changed+=("$k ${from_v[$k]} -> ${to_v[$k]}") ;;
                    esac
                else
                    changed+=("$k ${from_v[$k]} -> ${to_v[$k]}")
                fi
            fi
        done <<< "$sorted_from"
        while IFS= read -r k; do
            [[ -n "$k" ]] || continue
            [[ -z "${from_v[$k]:-}" ]] && added+=("$k")
        done <<< "$sorted_to"

        p_pkg_status="ok"
        p_pkg_added="$(_kox_changes_join_csv "${added[@]:-}")"; [[ -n "${added[*]:-}" ]] || p_pkg_added="-"
        p_pkg_removed="$(_kox_changes_join_csv "${removed[@]:-}")"; [[ -n "${removed[*]:-}" ]] || p_pkg_removed="-"
        p_pkg_upgraded="$(_kox_changes_join_csv "${upgraded[@]:-}")"; [[ -n "${upgraded[*]:-}" ]] || p_pkg_upgraded="-"
        # Porcelain downgrade list carries bare names; human keeps versions.
        local -a down_names=()
        for k in "${downgraded[@]:-}"; do [[ -n "$k" ]] && down_names+=("${k%% *}"); done
        p_pkg_downgraded="$(_kox_changes_join_csv "${down_names[@]:-}")"; [[ -n "${down_names[*]:-}" ]] || p_pkg_downgraded="-"
        p_pkg_changed="$(_kox_changes_join_csv "${changed[@]:-}")"; [[ -n "${changed[*]:-}" ]] || p_pkg_changed="-"

        human+=("added: ${p_pkg_added}")
        human+=("removed: ${p_pkg_removed}")
        if [[ -n "${upgraded[*]:-}" ]]; then
            human+=("version-changed:")
            for k in "${upgraded[@]}"; do human+=("  upgraded: $k"); done
        fi
        if [[ -n "${downgraded[*]:-}" ]]; then
            [[ -z "${upgraded[*]:-}" ]] && human+=("version-changed:")
            for k in "${downgraded[@]}"; do human+=("  DOWNGRADED (flagged): $k"); done
        fi
        if [[ -n "${changed[*]:-}" ]]; then
            [[ -z "${upgraded[*]:-}" && -z "${downgraded[*]:-}" ]] && human+=("version-changed:")
            for k in "${changed[@]}"; do human+=("  changed: $k"); done
        fi
        if [[ -z "${added[*]:-}${removed[*]:-}${upgraded[*]:-}${downgraded[*]:-}${changed[*]:-}" ]]; then
            human+=("no package changes")
        fi
    else
        human+=("UNVERIFIED: package snapshots not supplied (--pkgs-from/--pkgs-to)")
    fi

    # ---- appearance leg -------------------------------------------------
    human+=("== appearance ==")
    local app_preserved=1 app_unverified=0
    if [[ -n "$from_sha" && -n "$to_sha" ]]; then
        if (( ${#app_changed[@]} > 0 )); then
            app_preserved=0
            human+=("appearance changed:")
            for line in "${app_changed[@]}"; do human+=("  $line"); done
        fi
    else
        app_unverified=1
        human+=("UNVERIFIED: appearance refs unresolvable")
    fi
    if [[ -n "$state_before" || -n "$state_after" ]]; then
        if [[ -z "$state_before" || -z "$state_after" ]]; then
            app_unverified=1
            human+=("UNVERIFIED: state comparison needs both --state-before and --state-after")
        else
            local -a state_files=(
                ".config/kox/pickers/theme"
                ".config/kox/pickers/accent"
                ".config/kox/pickers/theme-border"
                ".config/kox/pickers/wallpaper"
                ".config/kox/pickers/cursor"
                ".config/kox/pickers/bar"
                ".config/kox/ui-scale"
            )
            local sf before_v after_v label
            for sf in "${state_files[@]}"; do
                label="${sf##*/}"
                before_v="$(head -n 1 "$state_before/$sf" 2>/dev/null || true)"
                after_v="$(head -n 1 "$state_after/$sf" 2>/dev/null || true)"
                if [[ "$before_v" == "$after_v" ]]; then
                    human+=("preserved: $label=${before_v:-<absent>}")
                else
                    app_preserved=0
                    human+=("CHANGED: $label ${before_v:-<absent>} -> ${after_v:-<absent>}")
                fi
            done
        fi
    fi
    if (( app_unverified )); then
        p_app_status="unverified"
        p_app_preserved="unverified"
    elif (( app_preserved )); then
        p_app_status="ok"
        p_app_preserved="true"
        human+=("appearance preserved")
    else
        p_app_status="changed"
        p_app_preserved="false"
    fi

    # ---- runtime leg (delegates to tests/check.sh; no row logic here) ---
    human+=("== runtime ==")
    if (( no_runtime )); then
        human+=("UNVERIFIED: runtime check skipped (--no-runtime)")
    elif [[ ! -r "$check_script" ]]; then
        human+=("UNVERIFIED: health runner not found at $check_script")
    else
        local run_out run_rc run_summary
        run_out="$(bash "$check_script" update 2>&1)"
        run_rc=$?
        run_summary="$(printf '%s\n' "$run_out" | grep -E '^[0-9]+ passed,' | tail -n 1 || true)"
        p_run_status="ok"
        p_run_exit="$run_rc"
        p_run_summary="${run_summary:--}"
        human+=("check: $check_script update exit=$run_rc")
        [[ -n "$run_summary" ]] && human+=("  $run_summary")
        human+=("  reboot-required rows: see check.sh update output (not reimplemented here)")
    fi

    # ---- emit -------------------------------------------------------------
    if (( porcelain )); then
        (( with_ts )) && printf 'timestamp=%s\n' "$(date +%s)"
        printf 'git.from=%s\n' "$p_git_from"
        printf 'git.to=%s\n' "$p_git_to"
        printf 'git.commits=%s\n' "$p_git_commits"
        printf 'git.paths=%s\n' "$p_git_paths"
        printf 'git.branch=%s\n' "$p_git_branch"
        printf 'package.status=%s\n' "$p_pkg_status"
        printf 'package.added=%s\n' "$p_pkg_added"
        printf 'package.removed=%s\n' "$p_pkg_removed"
        printf 'package.upgraded=%s\n' "$p_pkg_upgraded"
        printf 'package.downgraded=%s\n' "$p_pkg_downgraded"
        printf 'package.changed=%s\n' "$p_pkg_changed"
        printf 'appearance.status=%s\n' "$p_app_status"
        printf 'appearance.preserved=%s\n' "$p_app_preserved"
        printf 'runtime.status=%s\n' "$p_run_status"
        printf 'runtime.check_exit=%s\n' "$p_run_exit"
        printf 'runtime.summary=%s\n' "$p_run_summary"
        printf 'status=ok\n'
    else
        printf '%s\n' "${human[@]}"
        printf 'status: ok\n'
    fi
    return 0
}

# Executed directly (fixtures, future kox wiring): forward all args.
if [[ "${BASH_SOURCE[0]:-$0}" == "$0" ]]; then
    kox_changes_summary "$@"
    exit $?
fi
