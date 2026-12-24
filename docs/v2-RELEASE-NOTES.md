# K.OX v2 — Release Notes (Phase 8 handoff)

## 1. v2 Summary

K.OX v2 is a **cohesion release**, not a feature expansion. The same
desktop now runs on one documented motion language (token file +
generator + committed artifacts), one unified 18-row health runner
with per-context severities and a shared exit taxonomy, an installer
`--dry-run` walker with a deploy-time manifest and post-install
report, a single-generation rollback journal with a refusal-first
executor (real mode gated pending P5-1), and — on `arch-port` only —
the Plymouth boot splash aligned to the v2 tokens. Everything was
proven in sandbox fixtures; live drills that need a human at the
machine are listed in §3 and remain yours to run.

## 2. Commit Ledger

### main (Phases 0–6c + this Phase 8 docs commit)

| SHA | Intent |
| --- | --- |
| `5452e748697e204ce1adb57b6d67b0b699db4af1` | Phase 0: contracts, ownership, check skeleton, ground-truth |
| `62048031521f65dbf0da68e985ee29912133860a` | Phase 1: motion tokens, generator, committed artifacts, contract greps, regen check |
| `a1905e3a73d16bdcc43bf4d447215ac616e6ab09` | Phase 2: unified 18-row health runner, context policies, exit taxonomy, manifest binds, lock probe stubs |
| `d065ad00731fb76fee9797acb21f7c4f146613b5` | Phase 3: live theme preview tiers, marker/snapshot/flock, committed bar accent |
| `7cdb6e8e2e56844a8888519afc77a4e108da0c98` | Phase 4: `kox update` "what changed" summary module (git/package/appearance/runtime) + sandbox fixtures |
| `b6d7aa3fe1a6fb8601a955403790cf1f481dd0f8` | Phase 5: single-generation rollback journal, executor with refusal rules, package guidance, re-journaling swap, sandbox fixtures |
| `60a0189af62743960de96e57af22f561655e71f8` | Phase 6a: installer dry-run walker, deploy-time manifest, post-install report, manifest-identical test |
| `70dd6fc72317e4a24adc3c9ee725de6a75703ac5` | Phase 6b: gate rollback real-mode pending wiring-phase safety verification |
| `883f6996b6a3905fdcee6b0c29135c46106f1431` | Phase 6c: manifest `bind_count` derived statically from deployed source; live count informational only |
| *(this commit)* | Phase 8: release notes + drill resolution (main) |

### arch-port (Phase 7 + carry-forward of this commit)

| SHA | Intent |
| --- | --- |
| `3479e873187d923cb10fa607f008a104810399b7` | Phase 7a: merge main into arch-port (clean; preserves `install_plymouth`) |
| `bb186aaf6fab949972636af992fe8a6ddbace956` | Phase 7b: Plymouth tail (arch-only), systemd integration, REBOOT-REQUIRED verification |
| *(carry-forward commit)* | Phase 8: this release-notes/drill-resolution commit carried to arch-port |

## 3. Manual Live Drills (REBOOT-REQUIRED / human-only)

These were deliberately **not** executed by the agent. Run them
supervised, in this order:

1. **Plymouth splash rendering (checkmate, next supervised boot).**
   Boot the Arch machine and confirm the KOX splash appears with the
   short fade-in and centered glyphs, then drops cleanly to the
   login prompt. If the splash is broken, remove it with
   `scripts/remove-plymouth.sh`. Status before the drill:
   theme/motion/services fixture-verified only.
2. **Real-mode rollback drill (checkmate + Artix box).** Currently
   **gated** (Phase 6b): a real rollback refuses with exit 2 by
   design. First satisfy the §17 required-before-enable checklist
   in `docs/v2-ground-truth.md`, item by item:
   (1) detached-HEAD vs branch-mismatch semantics proven live;
   (2) a verified no-package deploy mode for the rollback installer
   invocation (D9); (3) remaining blueprint refusals implemented
   (ancestor check, target-tree preflight, distro/target checks);
   (4) this supervised both-machines drill itself. Then wire P5-1,
   then drill: update → rollback → health → rollback-of-rollback.
3. **Live picker browse (P3-3).** Run `kox theme`, arrow through
   themes (preview legs should recolor Waybar/borders live after
   ~150 ms), press Esc (everything must byte-revert), then Enter on
   a theme (full commit incl. wallpaper). Repeat with
   `kox wallpaper`/`kox cursor` to confirm no preview fires there.
4. **Root dry-run refusal (recorded resolution, §18):** on a TTY,
   `sudo ./install.sh --dry-run` must refuse via `die()` with
   **exit 1** (not 2 — the §18 expectation was corrected in
   Phase 8; `die()` is hardcoded `exit 1` at `install.sh:43`) and
   write nothing.

## 4. Post-v2 Task Ledger (parked — need the sacred worktree disposed first)

The five dirty files (`.local/bin/kox`,
`.local/bin/kox-pickers/kox-cursor`, `ARCHITECTURE.md`,
`CHEATSHEET.md`, `README.md`) block every item below; dispose of
them first (commit/stash/discard is your call), then:

- **P1-3 — Wire motion artifacts into live consumers.** Import
  `.config/waybar/theme-motion.css`, consume
  `.config/kox-panel/motion.css` in `load_css()`, and require
  `.config/hypr/motion.lua` from `looknfeel.lua` (or keep literals
  grep-locked — decide deliberately; artifacts are ready either way).
- **P3-1 — Preview `theme-border` decision.** Decide whether preview
  leg 6 should keep writing `theme-border` (current) or go
  live-only like kitty; update picker help text accordingly.
  (Also related: accent-only `blue`/`pink` bar-accent derivation
  under C5 — see `docs/v2-ground-truth.md` §14 P3-1 note.)
- **P3-2 — `kox doctor` orphan-preview hook.** Add the stale-preview
  detection/recovery report to the doctor path in `.local/bin/kox`
  (recovery itself already lives in `kox-theme`).
- **P4-1 — Summary wiring.** In `cmd_update`: capture `OLD_HEAD`
  before deploy, then call
  `.local/share/kox/lib/changes.sh`'s `kox_changes_summary` after
  deploy + health, report-only.
- **P5-1 — Rollback wiring.** In `cmd_update`: call
  `kox_rollback_journal_write` after successful deploy; add the
  `kox rollback` dispatch to `kox_rollback_execute` — **only after**
  the §17 required-before-enable checklist passes (real mode is
  gated by 6b until then).

## 5. Artifacts and Contracts (source of truth going forward)

- `docs/v2-contracts.md` — C1 exit taxonomy, C2 motion-token schema,
  C3 generated-header, C4 regen check, C5 bar accent, C6 lock probe,
  C7 preview ordering/flock, C8 exceptions registry, C9 deploy
  manifest (`bind_count=` canonical static-expected +
  `bind_count_live=` informational), C10 deferrals.
- `docs/v2-ownership.md` — O-1…O-7 (motion artifacts, preview
  marker/snapshot, rollback journal O-4 swapped by rollback, deploy
  manifest O-5, repo-side check runner O-6, picker lock O-7).
- `motion.tokens` (repo root) — the single human-editable motion
  source: tiers 150/200/250, v1 bezier families verbatim, lockscreen
  named literals, and the sanctioned exceptions registry (arch-port
  adds `plymouth-boot`, embedded early-boot exception).
- Generated artifacts (committed, byte-stable):
  `.config/hypr/motion.lua`, `.config/waybar/theme-motion.css`,
  `.config/kox-panel/motion.css` — regenerate only via
  `kox-scale motion`; `tests/check.sh` enforces greps + regen +
  manifest-identical on every run.
- Modules: `.local/share/kox/lib/changes.sh` (summary),
  `.local/share/kox/lib/rollback.sh` (journal/executor, real-mode
  gated), `tests/check.sh` (18 rows on main, 19 incl. Plymouth on
  arch-port), fixture suites under `tests/`.
- Decision history: `docs/v2-ground-truth.md` §11–§19 (one section
  per phase), `docs/v2-blueprint.md` (original design),
  `docs/v2-phase-plan.md` (phase scopes as amended by rulings).
