# K.OX v2 — Ownership Additions (No-Second-Owner Table)

**Status:** Phase 0. Extends blueprint §6.1/§6.2 and ARCHITECTURE §6.
**Rule:** every state file/surface has exactly one owning component that
writes it (blueprint M1/M6). A second writer is a contract change requiring
human approval. Pre-existing exceptions are carried verbatim and flagged,
never silently "fixed" or extended.

## New v2 rows (the five mandated by overlay X4 + schema rulings)

| # | Surface / state | Owner (sole writer) | Written when | Readers (never write) |
| --- | --- | --- | --- | --- |
| O-1 | Motion token file + generator + generated motion artifacts (`GENERATED` header, C3) | **kox-scale** | Phase 1: generator run produces committed artifacts; artifacts deployed as files | Hyprland (deploy-time), Waybar/panel CSS (`@import`/concatenation), QML (literals, grep-verified — see ground truth D-05) |
| O-2 | Preview marker `~/.local/state/kox/preview.json` | **kox-theme** | Phase 3: written **first** (write-ahead, contract C7), cleared **last** on restore/commit | `kox doctor` (orphan detection), `kox rollback` (refusal check, C7) |
| O-3 | Preview snapshot `$XDG_RUNTIME_DIR/kox/preview/` | **kox-theme** | Phase 3: captured after marker, before any mutate leg | `kox-theme` restore path only |
| O-4 | Rollback journal `~/.local/state/kox/rollback.json` | **kox rollback** (i.e. the `kox` CLI rollback/update surface) | Phase 5: written by successful `kox update`; **swapped** by each rollback so rollback-of-rollback is one safe step (D8) | `kox rollback` (target selection), health runner (stale-head WARN, contract C9-adjacent) |
| O-5 | Deploy manifest `~/.local/state/kox/manifest` | **kox deploy** (`install.sh` deploy path) | Phase 2/6: written at end of every successful deploy (D5/Q2) | Health runner (`kox doctor`/post-update/installer contexts) — **never doctor writes it** |
| O-6 | Health check runner `tests/check.sh` | **kox health** (the runner itself, repo-side) | Phase 0 skeleton; Phase 2 implementation | All contexts invoke it; it writes nothing outside sandbox temp dirs |
| O-7 | Picker flock `$XDG_RUNTIME_DIR/kox/picker.lock` | **kox-theme** (preview window holder) | Phase 3: `flock -n` held for the preview window, kernel-released on death (C7) | Contenders observe refusal (exit 2) |

## Confirmation — exactly one owner per row

Each row above names one writer. No row was found to need a second owner
during Phase 0. Two structural notes, recorded honestly:

1. **O-4's owner label** merges "update writes the journal" and "rollback
   swaps it" under one component name (`kox rollback` per X4's wording).
   Both writers live in the same binary (`.local/bin/kox`); ownership is
   per-component, not per-subcommand, so M1 holds. If a future phase ever
   split update vs rollback into separate binaries, O-4 would need
   re-ruling.
2. **O-6 is repo-side only.** `tests/check.sh` is never deployed (it lives
   under `tests/`, outside the `.config`/`.local` trees `deploy_tree`
   installs). "Owner: kox health" means the runner's check definitions
   have one home; it does not make `tests/check.sh` a runtime component
   and it must never be copied into `~/.local/bin` by installer changes.

## Pre-existing exceptions carried (not created by v2)

| Exception | Writers | Disposition |
| --- | --- | --- |
| `~/.config/kox/pickers/accent` | `kox` (`cmd_theme` accent path) **and** `kox-theme` (write on accent commit, `rm` on theme commit) | Pre-existing, documented in ARCHITECTURE §6 as "`kox` / `kox-theme`". Blueprint §6.2's "kox-theme only" is stale (ground truth D-08). v2 carries the dual-writer as-is; **no third writer may be added** without human approval. |
| Waybar `config.jsonc` `"height"` + `theme-scale.css` | `kox-bar` renders the whole file; `kox-scale` patches `"height"` and owns `theme-scale.css` | Pre-existing split documented in ARCHITECTURE §5.4 ("the one documented split-ownership exception"). Not extended by v2: motion artifacts (O-1) are new files, not patches into `kox-bar`-owned files beyond the `@import` line the templates already carry pattern-wise. |

**Conflict check result (Phase 0):** no v2 row conflicts with an existing
owner. The two pre-existing exceptions above remain the only multi-writer
surfaces in the system, both grandfathered and frozen in scope.

## Cross-reference

- Contract definitions for these surfaces: `docs/v2-contracts.md`
  (C2/C3 tokens+artifacts → O-1; C7 marker/snapshot/flock → O-2/O-3/O-7;
  C9 manifest → O-5; journal semantics → O-4, Phase 5).
- v1 ownership baseline: blueprint §6.1 table + ARCHITECTURE §6. This file
  adds rows; it does not restate or alter v1 rows.
