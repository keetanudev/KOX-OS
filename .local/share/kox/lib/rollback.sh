#!/usr/bin/env bash
# kox/lib/rollback.sh — K.OX rollback journal + executor (v2 Phase 5).
#
# OWNER: `kox rollback` — an implementation detail of that existing
# owner, not a new component. Like Phase 4's changes.sh, this module
# exists because the CLI surface lives in the sacred ~/.local/bin/kox,
# which Phase 5 may not edit; the deferred one-line CLI wiring is task
# P5-1 (post-v2). Until then it is exercised only by
# tests/rollback-fixtures.sh. It creates exactly one state file:
#   ~/.local/state/kox/rollback.json   (ownership O-4)
# XDG_STATE_HOME is honored; KOX_ROLLBACK_JOURNAL overrides the path
# (sandbox fixtures). deploy_tree never touches ~/.local/state, so
# journal preservation across deploys is structural.
#
# Entry points (stable; Phase 5/Post-v2 CLI can call without refactor):
#   kox_rollback_journal_write --prev <sha> --current <sha>
#       --branch <name> [--pkgs-from FILE --pkgs-to FILE]
#       [--manifest FILE] [--journal FILE] [--timestamp EPOCH]
#       [--repo DIR]     # post-deploy journaling; single-generation
#                        # overwrite, atomic temp+rename. Package diff
#                        # is computed read-only from the two snapshot
#                        # files (the Phase 4 changes.sh interface).
#   kox_rollback_journal_read [--journal FILE] [--porcelain]
#       Query journal state. Exit 1 when missing/corrupt.
#   kox_rollback_execute [--repo DIR] [--journal FILE]
#       [--check-script PATH] [--simulate] [--timestamp EPOCH]
#       REAL MODE IS GATED OFF in v2 (Phase 6b): without --simulate this
#       refuses exit 2 pointing at task P5-1 until the §17 checklist in
#       docs/v2-ground-truth.md is verified in the wiring phase.
#       Refusals (exit 2): corrupt/missing journal, active preview
#       marker (C7/D8), dirty worktree, branch mismatch, missing/gc'd
#       target SHA, target == current HEAD. Execution: detached
#       checkout of prev_head (real mode) or simulated, installer
#       (real mode only: KOX_ASSUME_DEFAULTS=1 bash install.sh),
#       then delegates health to `tests/check.sh rollback` (never
#       reimplements a row, X2). On health success the journal is
#       SWAPPED (prev<->current, package lists inverted) so
#       rollback-of-rollback is one safe step (D8); on health FAIL
#       (exit 3) the journal is left pointing at the pre-rollback
#       state and nothing is auto-fixed. Packages are NEVER touched:
#       guidance lists what to restore manually via pacman cache/ALA.
#   Executed directly: rollback.sh <journal-write|journal-read|rollback> ...
#
# Exit codes: 0 ok, 1 operational error, 2 refused-unsafe,
# 3 health FAIL (delegated check.sh rollback verdict only).

_kox_rb_journal_path() {
    if [[ -n "${1:-}" ]]; then
        printf '%s\n' "$1"
    elif [[ -n "${KOX_ROLLBACK_JOURNAL:-}" ]]; then
        printf '%s\n' "$KOX_ROLLBACK_JOURNAL"
    else
        printf '%s\n' "${XDG_STATE_HOME:-$HOME/.local/state}/kox/rollback.json"
    fi
}

_kox_rb_csv() { local IFS=,; printf '%s' "$*"; }

_kox_rb_write_file() { # $1=journal $2=prev $3=current $4=branch $5=ts
                       # $6=added_csv $7=removed_csv $8=upgraded_csv
                       # $9=downgraded_csv ${10}=manifest_hash
    local dest="$1" prev="$2" current="$3" branch="$4" ts="$5"
    local added="$6" removed="$7" upgraded="$8" downgraded="$9" mhash="${10:-}"
    mkdir -p "$(dirname -- "$dest")" || return 1
    local tmp
    tmp="$(mktemp "$(dirname -- "$dest")/.rollback.XXXXXX")" || return 1
    {
        printf '{\n'
        printf '  "prev_head": "%s",\n' "$prev"
        printf '  "current_head": "%s",\n' "$current"
        printf '  "branch": "%s",\n' "$branch"
        printf '  "timestamp": %s,\n' "$ts"
        printf '  "package_diff": {\n'
        printf '    "added": [%s],\n' "$(_kox_rb_json_list "$added")"
        printf '    "removed": [%s],\n' "$(_kox_rb_json_list "$removed")"
        printf '    "upgraded": [%s],\n' "$(_kox_rb_json_list "$upgraded")"
        printf '    "downgraded": [%s]\n' "$(_kox_rb_json_list "$downgraded")"
        printf '  },\n'
        printf '  "manifest_hash": "%s"\n' "$mhash"
        printf '}\n'
    } > "$tmp" || { rm -f "$tmp"; return 1; }
    chmod 644 "$tmp" 2>/dev/null || true
    mv -f "$tmp" "$dest"
}

_kox_rb_json_list() { # csv -> JSON string list fragment (validated input)
    local csv="$1" out="" item first=1
    [[ -n "$csv" ]] || return 0
    local IFS=','
    for item in $csv; do
        [[ $first -eq 1 ]] && first=0 || out+=", "
        out+="\"$item\""
    done
    printf '%s' "$out"
}

_kox_rb_field() { # _kox_rb_field <file> <key> -> string value or empty
    sed -n "s/.*\"$2\": *\"\([^\"]*\)\".*/\1/p" "$1" 2>/dev/null | head -n 1
}

_kox_rb_num_field() { # _kox_rb_num_field <file> <key> -> number or empty
    sed -n "s/.*\"$2\": *\([0-9][0-9]*\).*/\1/p" "$1" 2>/dev/null | head -n 1
}

_kox_rb_list_field() { # _kox_rb_list_field <file> <key> -> csv or empty
    local line inner item first=1 out=""
    line="$(grep -m1 "\"$2\":" "$1" 2>/dev/null || true)"
    [[ -n "$line" ]] || return 0
    inner="$(printf '%s' "$line" | sed 's/.*\[//; s/\].*//')"
    while IFS= read -r item; do
        [[ -n "$item" ]] || continue
        [[ $first -eq 1 ]] && first=0 || out+=","
        out+="$item"
    done < <(printf '%s' "$inner" | grep -oE '"[^"]*"' | tr -d '"' || true)
    printf '%s' "$out"
}

_kox_rb_journal_valid() { # <file> -> 0 if minimal schema present
    local f="$1"
    [[ -r "$f" ]] || return 1
    head -n 1 "$f" 2>/dev/null | grep -q '{' || return 1
    [[ -n "$(_kox_rb_field "$f" prev_head)" ]] || return 1
    [[ -n "$(_kox_rb_field "$f" current_head)" ]] || return 1
    [[ -n "$(_kox_rb_field "$f" branch)" ]] || return 1
    [[ -n "$(_kox_rb_num_field "$f" timestamp)" ]] || return 1
    grep -q '"package_diff"' "$f" || return 1
    grep -q '"manifest_hash"' "$f" || return 1
    return 0
}

kox_rollback_journal_write() { # documented entry point (see header)
    local prev="" current="" branch="" pkgs_from="" pkgs_to=""
    local manifest="" journal_arg="" ts="" repo="${KOX_REPO:-$PWD}"
    while (( $# > 0 )); do
        case "$1" in
            --prev)       (( $# >= 2 )) || return 1; prev="$2"; shift 2 ;;
            --current)    (( $# >= 2 )) || return 1; current="$2"; shift 2 ;;
            --branch)     (( $# >= 2 )) || return 1; branch="$2"; shift 2 ;;
            --pkgs-from)  (( $# >= 2 )) || return 1; pkgs_from="$2"; shift 2 ;;
            --pkgs-to)    (( $# >= 2 )) || return 1; pkgs_to="$2"; shift 2 ;;
            --manifest)   (( $# >= 2 )) || return 1; manifest="$2"; shift 2 ;;
            --journal)    (( $# >= 2 )) || return 1; journal_arg="$2"; shift 2 ;;
            --timestamp)  (( $# >= 2 )) || return 1; ts="$2"; shift 2 ;;
            --repo)       (( $# >= 2 )) || return 1; repo="$2"; shift 2 ;;
            *)
                printf 'kox-rollback: journal-write: unknown argument: %s\n' "$1" >&2
                return 1
                ;;
        esac
    done
    if [[ ! "$prev" =~ ^[0-9a-fA-F]{7,64}$ || ! "$current" =~ ^[0-9a-fA-F]{7,64}$ ]]; then
        printf 'kox-rollback: --prev/--current must be hex SHAs\n' >&2
        return 1
    fi
    if [[ ! "$branch" =~ ^[A-Za-z0-9._/-]+$ ]]; then
        printf 'kox-rollback: invalid --branch: %s\n' "$branch" >&2
        return 1
    fi
    [[ -n "$ts" ]] || ts="$(date +%s)"
    [[ "$ts" =~ ^[0-9]+$ ]] || { printf 'kox-rollback: invalid timestamp\n' >&2; return 1; }

    local -a added=() removed=() upgraded=() downgraded=()
    if [[ -n "$pkgs_from" || -n "$pkgs_to" ]]; then
        if [[ -z "$pkgs_from" || -z "$pkgs_to" ]] \
            || [[ ! -r "$pkgs_from" || ! -r "$pkgs_to" ]]; then
            printf 'kox-rollback: package snapshots unreadable or incomplete\n' >&2
            return 1
        fi
        local -A from_v=() to_v=()
        local line name ver rest k
        while IFS= read -r line; do
            [[ "$line" =~ ^[[:space:]]*(#|$) ]] && continue
            name="${line%%[[:space:]]*}"; rest="${line#"$name"}"
            ver="$(printf '%s' "$rest" | awk '{print $1}')"
            if [[ "$name" =~ ^[A-Za-z0-9@._+-]+$ && "$ver" =~ ^[^\"\\[:space:]]+$ ]]; then
                from_v["$name"]="$ver"
            fi
        done < "$pkgs_from"
        while IFS= read -r line; do
            [[ "$line" =~ ^[[:space:]]*(#|$) ]] && continue
            name="${line%%[[:space:]]*}"; rest="${line#"$name"}"
            ver="$(printf '%s' "$rest" | awk '{print $1}')"
            if [[ "$name" =~ ^[A-Za-z0-9@._+-]+$ && "$ver" =~ ^[^\"\\[:space:]]+$ ]]; then
                to_v["$name"]="$ver"
            fi
        done < "$pkgs_to"
        local sorted_from sorted_to
        sorted_from="$(printf '%s\n' "${!from_v[@]}" | sort)"
        sorted_to="$(printf '%s\n' "${!to_v[@]}" | sort)"
        while IFS= read -r k; do
            [[ -n "$k" ]] || continue
            if [[ -z "${to_v[$k]:-}" ]]; then
                removed+=("$k")
            elif [[ "${from_v[$k]}" != "${to_v[$k]}" ]]; then
                if command -v vercmp >/dev/null 2>&1; then
                    vercmp "${from_v[$k]}" "${to_v[$k]}" >/dev/null 2>&1
                    case $? in
                        255) upgraded+=("$k ${from_v[$k]} -> ${to_v[$k]}") ;;
                        1)   downgraded+=("$k ${from_v[$k]} -> ${to_v[$k]}") ;;
                        0)   ;;
                        *)   upgraded+=("$k ${from_v[$k]} -> ${to_v[$k]}") ;;
                    esac
                else
                    upgraded+=("$k ${from_v[$k]} -> ${to_v[$k]}")
                fi
            fi
        done <<< "$sorted_from"
        while IFS= read -r k; do
            [[ -n "$k" ]] || continue
            [[ -z "${from_v[$k]:-}" ]] && added+=("$k")
        done <<< "$sorted_to"
    fi

    local mhash=""
    if [[ -n "$manifest" ]]; then
        [[ -r "$manifest" ]] || { printf 'kox-rollback: cannot read --manifest: %s\n' "$manifest" >&2; return 1; }
        mhash="$(sha256sum -- "$manifest" 2>/dev/null | awk '{print $1}')"
    fi

    local journal
    journal="$(_kox_rb_journal_path "$journal_arg")"
    _kox_rb_write_file "$journal" "$prev" "$current" "$branch" "$ts" \
        "$(_kox_rb_csv "${added[@]:-}")" "$(_kox_rb_csv "${removed[@]:-}")" \
        "$(_kox_rb_csv "${upgraded[@]:-}")" "$(_kox_rb_csv "${downgraded[@]:-}")" \
        "$mhash"
}

kox_rollback_journal_read() { # query entry point (see header)
    local journal_arg="" porcelain=0
    while (( $# > 0 )); do
        case "$1" in
            --journal)   (( $# >= 2 )) || return 1; journal_arg="$2"; shift 2 ;;
            --porcelain) porcelain=1; shift ;;
            *) printf 'kox-rollback: journal-read: unknown argument: %s\n' "$1" >&2; return 1 ;;
        esac
    done
    local journal
    journal="$(_kox_rb_journal_path "$journal_arg")"
    if [[ ! -r "$journal" ]]; then
        (( porcelain )) && printf 'status=missing\njournal=%s\n' "$journal"
        printf 'kox-rollback: no journal at %s\n' "$journal" >&2
        return 1
    fi
    if ! _kox_rb_journal_valid "$journal"; then
        (( porcelain )) && printf 'status=corrupt\njournal=%s\n' "$journal"
        printf 'kox-rollback: corrupt journal at %s\n' "$journal" >&2
        return 1
    fi
    local prev current branch ts mhash added removed upgraded downgraded
    prev="$(_kox_rb_field "$journal" prev_head)"
    current="$(_kox_rb_field "$journal" current_head)"
    branch="$(_kox_rb_field "$journal" branch)"
    ts="$(_kox_rb_num_field "$journal" timestamp)"
    mhash="$(_kox_rb_field "$journal" manifest_hash)"
    added="$(_kox_rb_list_field "$journal" added)"
    removed="$(_kox_rb_list_field "$journal" removed)"
    upgraded="$(_kox_rb_list_field "$journal" upgraded)"
    downgraded="$(_kox_rb_list_field "$journal" downgraded)"
    if (( porcelain )); then
        printf 'status=ok\n'
        printf 'journal.prev_head=%s\n' "$prev"
        printf 'journal.current_head=%s\n' "$current"
        printf 'journal.branch=%s\n' "$branch"
        printf 'journal.timestamp=%s\n' "$ts"
        printf 'journal.package_diff.added=%s\n' "${added:--}"
        printf 'journal.package_diff.removed=%s\n' "${removed:--}"
        printf 'journal.package_diff.upgraded=%s\n' "${upgraded:--}"
        printf 'journal.package_diff.downgraded=%s\n' "${downgraded:--}"
        printf 'journal.manifest_hash=%s\n' "${mhash:--}"
    else
        printf 'prev_head: %s\ncurrent_head: %s\nbranch: %s\ntimestamp: %s\n' \
            "$prev" "$current" "$branch" "$ts"
        printf 'package_diff.added: %s\n' "${added:--}"
        printf 'package_diff.removed: %s\n' "${removed:--}"
        printf 'package_diff.upgraded: %s\n' "${upgraded:--}"
        printf 'package_diff.downgraded: %s\n' "${downgraded:--}"
        printf 'manifest_hash: %s\n' "${mhash:--}"
    fi
    return 0
}

_kox_rb_invert_entry() { # "name old -> new" -> "name new -> old"
    local e="$1" nm rest old new
    nm="${e%% *}"; rest="${e#* }"
    old="${rest%% -> *}"; new="${rest##* -> }"
    printf '%s %s -> %s' "$nm" "$new" "$old"
}

_kox_rb_package_guidance() { # $1..$4 = added/removed/upgraded/downgraded csv
    # Guidance only: this function (and this module) NEVER executes
    # pacman. Restoring packages means downgrading/removing via the
    # local pacman cache or the Arch Linux Archive, by hand (D9).
    local added="$1" removed="$2" upgraded="$3" downgraded="$4"
    printf 'package guidance (manual only — nothing was executed):\n'
    printf '  added by the update (remove manually if undesired): %s\n' "${added:--}"
    printf '  removed by the update (restore manually from pacman cache/ALA): %s\n' "${removed:--}"
    printf '  upgraded by the update (restore old versions manually from cache/ALA): %s\n' "${upgraded:--}"
    printf '  downgraded by the update (flagged; restore pre-update versions manually): %s\n' "${downgraded:--}"
    printf '  hint: pacman -U <cached.pkg.tar.zst> / ALA download, then verify with pacman -Q <name>\n'
}

kox_rollback_execute() { # documented entry point (see header)
    local repo="${KOX_REPO:-$PWD}" journal_arg="" check_script=""
    local simulate=0 ts=""
    while (( $# > 0 )); do
        case "$1" in
            --repo)         (( $# >= 2 )) || return 1; repo="$2"; shift 2 ;;
            --journal)      (( $# >= 2 )) || return 1; journal_arg="$2"; shift 2 ;;
            --check-script) (( $# >= 2 )) || return 1; check_script="$2"; shift 2 ;;
            --simulate)     simulate=1; shift ;;
            --timestamp)    (( $# >= 2 )) || return 1; ts="$2"; shift 2 ;;
            *) printf 'kox-rollback: unknown argument: %s\n' "$1" >&2; return 1 ;;
        esac
    done
    [[ -n "$ts" ]] || ts="$(date +%s)"
    [[ "$ts" =~ ^[0-9]+$ ]] || { printf 'kox-rollback: invalid timestamp\n' >&2; return 1; }
    [[ -n "$check_script" ]] || check_script="$repo/tests/check.sh"

    # Phase 6b safety gate (refusal-only; no behavior fix): real-mode
    # rollback stays disabled until the §17 required-before-enable
    # checklist is verified during P5-1 wiring. Simulate unaffected.
    if (( simulate == 0 )); then
        printf 'refused: real-mode rollback is not enabled in v2 (task P5-1; see docs/v2-ground-truth.md §17 required-before-enable checklist)\n' >&2
        printf 'hint: use --simulate for a dry preview of the rollback plan\n' >&2
        return 2
    fi

    local journal
    journal="$(_kox_rb_journal_path "$journal_arg")"

    # --- refusal rules (exit 2) -----------------------------------------
    if [[ ! -r "$journal" ]]; then
        printf 'refused: rollback journal missing at %s\n' "$journal" >&2
        printf 'manual path: restore ~/.config-backup-<epoch> by hand, then re-run install.sh from a known-good checkout (blueprint §4.3)\n' >&2
        return 2
    fi
    if ! _kox_rb_journal_valid "$journal"; then
        printf 'refused: rollback journal corrupt at %s\n' "$journal" >&2
        printf 'manual path: restore ~/.config-backup-<epoch> by hand, then re-run install.sh from a known-good checkout (blueprint §4.3)\n' >&2
        return 2
    fi
    local marker="${XDG_STATE_HOME:-$HOME/.local/state}/kox/preview.json"
    if [[ -e "$marker" ]]; then
        printf 'refused: active theme preview (%s present, C7/D8)\n' "$marker" >&2
        return 2
    fi
    if ! git -C "$repo" rev-parse --git-dir >/dev/null 2>&1; then
        printf 'kox-rollback: not a git repo: %s\n' "$repo" >&2
        return 1
    fi
    if [[ -n "$(git -C "$repo" status --porcelain 2>/dev/null)" ]]; then
        printf 'refused: dirty worktree in %s (commit or stash first)\n' "$repo" >&2
        return 2
    fi
    local prev current branch mhash added removed upgraded downgraded
    prev="$(_kox_rb_field "$journal" prev_head)"
    current="$(_kox_rb_field "$journal" current_head)"
    branch="$(_kox_rb_field "$journal" branch)"
    mhash="$(_kox_rb_field "$journal" manifest_hash)"
    added="$(_kox_rb_list_field "$journal" added)"
    removed="$(_kox_rb_list_field "$journal" removed)"
    upgraded="$(_kox_rb_list_field "$journal" upgraded)"
    downgraded="$(_kox_rb_list_field "$journal" downgraded)"

    local cur_branch head_sha target_type
    cur_branch="$(git -C "$repo" symbolic-ref --short -q HEAD 2>/dev/null || true)"
    head_sha="$(git -C "$repo" rev-parse HEAD 2>/dev/null || true)"
    if [[ "$cur_branch" != "$branch" ]]; then
        # Detached HEAD exactly at the journaled current_head is the
        # expected state after a real rollback (rollback-of-rollback).
        if ! [[ -z "$cur_branch" && "$head_sha" == "$current" ]]; then
            printf 'refused: branch mismatch (journal branch=%s, current=%s)\n' \
                "$branch" "${cur_branch:-detached}" >&2
            return 2
        fi
    fi
    target_type="$(git -C "$repo" cat-file -t "$prev" 2>/dev/null || true)"
    if [[ "$target_type" != "commit" ]]; then
        printf 'refused: target %s missing or not a commit (missing/gc'\''d?)\n' "$prev" >&2
        return 2
    fi
    local target_sha
    target_sha="$(git -C "$repo" rev-parse "$prev" 2>/dev/null || true)"
    # Same-target guard compares against the journaled current head
    # (in simulate mode HEAD never moves, so actual HEAD would falsely
    # trip rollback-of-rollback); real mode also compares actual HEAD.
    if [[ "$target_sha" == "$current" ]] \
        || { (( simulate == 0 )) && [[ "$target_sha" == "$head_sha" ]]; }; then
        printf 'refused: target equals current HEAD (%s); nothing to roll back\n' "$target_sha" >&2
        return 2
    fi
    if [[ ! -r "$check_script" ]]; then
        printf 'kox-rollback: health runner not found: %s\n' "$check_script" >&2
        return 1
    fi

    # --- execution --------------------------------------------------------
    if (( simulate )); then
        printf 'simulate: would git checkout --detach %s\n' "$target_sha"
        printf 'simulate: would run KOX_ASSUME_DEFAULTS=1 bash %s/install.sh\n' "$repo"
    else
        printf 'rolling back: detaching HEAD at %s (next kox update returns to %s)\n' "$target_sha" "$branch"
        git -C "$repo" checkout -q --detach "$target_sha" || return 1
        if [[ -f "$repo/install.sh" ]]; then
            KOX_ASSUME_DEFAULTS=1 bash "$repo/install.sh" || {
                printf 'kox-rollback: installer failed after checkout; journal unchanged\n' >&2
                printf 'recovery: SUPER+SHIFT+ESC rescue terminal, or re-run a known-good install.sh\n' >&2
                return 1
            }
        fi
    fi

    # --- health delegation (never reimplemented here) ---------------------
    local health_out health_rc
    health_out="$(bash "$check_script" rollback 2>&1)"
    health_rc=$?
    printf '%s\n' "$health_out"
    if (( health_rc == 3 )); then
        printf 'rollback health FAIL (tests/check.sh rollback exit 3); journal left at pre-rollback state\n' >&2
        printf 'recovery: SUPER+SHIFT+ESC rescue terminal / TTY console, then retry or restore manual path\n' >&2
        return 3
    fi
    if (( health_rc != 0 )); then
        printf 'kox-rollback: health runner operational error (exit %s); journal unchanged\n' "$health_rc" >&2
        return 1
    fi

    # --- re-journal (swap) + package guidance -----------------------------
    local -a inv_added=() inv_removed=() inv_upgraded=() inv_downgraded=()
    local e
    IFS=',' read -ra _rb_tmp <<< "${removed:-}" ; for e in "${_rb_tmp[@]}"; do [[ -n "$e" ]] && inv_added+=("$e"); done
    IFS=',' read -ra _rb_tmp <<< "${added:-}"   ; for e in "${_rb_tmp[@]}"; do [[ -n "$e" ]] && inv_removed+=("$e"); done
    IFS=',' read -ra _rb_tmp <<< "${downgraded:-}"; for e in "${_rb_tmp[@]}"; do [[ -n "$e" ]] && inv_upgraded+=("$(_kox_rb_invert_entry "$e")"); done
    IFS=',' read -ra _rb_tmp <<< "${upgraded:-}"  ; for e in "${_rb_tmp[@]}"; do [[ -n "$e" ]] && inv_downgraded+=("$(_kox_rb_invert_entry "$e")"); done
    _kox_rb_write_file "$journal" "$current" "$prev" "$branch" "$ts" \
        "$(_kox_rb_csv "${inv_added[@]:-}")" "$(_kox_rb_csv "${inv_removed[@]:-}")" \
        "$(_kox_rb_csv "${inv_upgraded[@]:-}")" "$(_kox_rb_csv "${inv_downgraded[@]:-}")" \
        "$mhash" || return 1

    _kox_rb_package_guidance "$added" "$removed" "$upgraded" "$downgraded"
    printf 'rollback complete: %s (journal swapped; rollback again to return)\n' "$target_sha"
    return 0
}

# Direct execution: rollback.sh <journal-write|journal-read|rollback> [args]
if [[ "${BASH_SOURCE[0]:-$0}" == "$0" ]]; then
    _rb_cmd="${1:-}"
    [[ $# -gt 0 ]] && shift
    case "$_rb_cmd" in
        journal-write) kox_rollback_journal_write "$@" ;;
        journal-read)  kox_rollback_journal_read "$@" ;;
        rollback)      kox_rollback_execute "$@" ;;
        *)
            printf 'usage: rollback.sh <journal-write|journal-read|rollback> [args]\n' >&2
            exit 1
            ;;
    esac
    exit $?
fi
