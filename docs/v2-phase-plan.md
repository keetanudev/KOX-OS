# K.OX v2 — Phase Plan (Approved, Overlay-Adjusted)

**Status:** Phase 0 complete upon the Phase 0 commit (see git log).
**Authority:** `docs/v2-blueprint.md` §7 (Phases 0–6) as amended by the
D1–D12 overlay and the human's Phase 0 rulings Q1–Q7
(`docs/v2-contracts.md`, `docs/v2-ownership.md`). Repo facts:
`docs/v2-ground-truth.md`.
**Branch law:** shared changes land on `main` first, merge forward to
`arch-port`. Plymouth is `arch-port`-only and **REBOOT-REQUIRED** to verify.
**Commit law:** one commit per phase; each independently revertible with
`git revert <sha>`; pre-existing dirty worktree entries are never staged
or absorbed (ground truth §9, "Dirty Worktree Disposition").

## Phase 0 — Contracts, ownership, check skeleton, ground truth

- **Scope:** `docs/v2-ground-truth.md` (Step 0 evidence + B-1 disposition),
  `docs/v2-contracts.md`, `docs/v2-ownership.md`, `docs/v2-phase-plan.md`
  (this file), `tests/check.sh` skeleton (context enum + policy-table shape
  + stubs, zero checks implemented).
- **Explicitly not:** token file, generator, artifacts, health rows, lock
  probe logic, manifest writing, preview, flock, rollback journal, dry-run
  walker, Plymouth. No ARCHITECTURE.md/CHEATSHEET.md edits (both are in the
  protected dirty set; their Phase 0 addendum text waits for the human to
  dispose of that work — see ground truth §9).
- **Verification:** human read-through of this commit + ground-truth update.
- **Gate to Phase 1:** human review of the Phase 0 commit (this phase's
  deliverables) **and** the updated ground-truth doc. Explicit go-ahead
  required; Phase 1 does not auto-start.

## Phase 1 — Motion tokens + committed artifacts (Q1, Q7, D1, D2, X3)

- **Scope:** human-editable token file (schema per contract C2); generator
  hosted in `kox-scale` (O-1) emitting **committed** artifacts with the C3
  header, byte-stable; consumer wiring for Hyprland (deploy-time),
  Waybar CSS (all 5 bar templates + shipped default), `kox-panel`
  concatenation slot; QML literals grep-locked (ground truth D-05 option
  (a)); exceptions registry inside the token file (C8). Contract greps
  (whitelisted via registry, X3) + regen check wired into
  `tests/check.sh` (C4).
- **Motion freeze (Q7):** zero duration/curve value changes. Micro 150 ms
  `ease` byte-identical; lockscreen literals preserved as named
  tokens/exceptions; no tier remapping.
- **Verification (sandbox-only, Q6):** temp-HOME regen + `git diff
  --exit-code` clean; contract greps pass; `bash -n` on touched scripts;
  `Hyprland --verify-config` on a fixture HOME; lockscreen/coverflow
  visuals **UNVERIFIED-by-agent** (dry-run surfaces a real window —
  contract C6 limitation; human-run only).
- **Gate:** regen check green + greps green in `tests/check.sh`; human
  eyeball of hover/lock/coverflow feel reported, not assumed.

## Phase 2 — Health runner (X2, D5, D6, D7, Q2, Q3, Q5)

- **Scope:** implement all 18 blueprint §4.1 rows in `tests/check.sh`'s
  policy model (one implementation, context enum, no caller-side
  filtering); deploy-manifest schema (C9) written by `install.sh` deploy
  path; binds row per C9 (`>0` FAIL floor, manifest-mismatch WARN,
  `unknown` SKIP); lock row presence+executability default, opt-in
  `--lock-probe` TTY-doctor-only (C6); exit taxonomy C1 everywhere,
  including `kox update` FAIL → 3. RAM measurement script + baseline
  template (D10) land here under `tests/` — all values UNVERIFIED until
  the human runs it on ved (Artix) and checkmate (Arch).
- **Verification (sandbox-only):** fixture-HOME doctor runs asserting
  SKIP/FAIL-by-design rows; deliberate-fault drills in sandbox only
  (e.g. fixture without mako socket); `bash -n` sweep. Live `kox doctor`
  on the real machine runs the *deployed* (v1) binary — new-code live
  behavior stays UNVERIFIED until a human deploys.
- **Gate:** every row has a sandbox-asserted outcome in every context;
  policy table cells all filled (no `skip` defaults remain unexplained).

## Phase 3 — Live theme preview (D3, D4, D12, Q4, Q6)

- **Scope:** coverflow selection-change debounce hook; `kox-theme`
  preview/commit tier split (preview = legs 1,2,3,4-live,6 + panel
  SIGHUP; commit = full v1 cascade byte-identical, incl. `--restore`
  wallpaper skip and `N/7` accounting); write-ahead marker → snapshot →
  mutate (C7); picker flock (O-7); bar reads committed accent only (C5).
  Wallpaper/GTK legs are commit-tier (D3); preview writes no gsettings,
  swaps no wallpaper, mutates no committed state.
- **Verification (sandbox-only):** fixture HOME + stubbed
  `hyprctl`/`makoctl`/kitty socket; Esc-revert byte-equality via `cmp`;
  Enter-commit fixture equals v1 `apply_spec` output; kill-wrapper drill;
  orphan-marker re-render drill. Live visual browse: human-run,
  UNVERIFIED-by-agent.
- **Gate:** byte-equality + drill suite green; v1 commit path proven
  unchanged on fixtures before any live use.

## Phase 4 — Update "what changed" summary (X6, blueprint §4.2)

- **Scope:** `cmd_update` captures OLD_HEAD + appearance snapshot before
  deploy; prints git / package (pacman.log slice) / appearance / runtime
  blocks after deploy, each degrading to "unavailable", never blocking.
  Composes with Phase 2 health output (live vs reboot-required split, X6).
- **Verification (sandbox-only):** fixture git repo (two commits, one-file
  delta) → summary names exactly that file; up-to-date tree path;
  appearance-preserved block equality.
- **Gate:** summary correctness on fixtures; no behavior change to the
  update flow itself (validate → pull → deploy order untouched).

## Phase 5 — Rollback journal + `kox rollback` (D8, D9)

- **Scope:** journal at `~/.local/state/kox/rollback.json` (O-4), written
  by successful update, **swap** re-journaling on rollback; detached-HEAD
  checkout + installer deploy (no pacman, ever — D9; package diff stored
  for manual restoration guidance, printed, never executed); refusal rules
  (dirty tree, missing/gc'd sha, branch mismatch, **active preview
  marker**, unsafe target per blueprint §4.3); CHEATSHEET rollback row
  (command lands in this phase, so the row may land with it).
- **Verification (sandbox-only, Q6 — this amends blueprint Phase 5's live
  drill text, which the approval envelope forbids):** fixture repo +
  fixture HOME; update → rollback → health drill; refusal drills (dirty,
  corrupt journal, non-ancestor, marker-active). **No live deploy drill.**
- **Gate:** sandbox drill suite green. Live rollback remains a human-run,
  UNVERIFIED-by-agent operation until separately authorized.

## Phase 6 — Installer `--dry-run` + post-install report + Plymouth tail (D11, X1, X5)

- **Scope (shared, `main` first):** `install.sh --dry-run` (arg parse,
  separate read-only walker sharing the C9 manifest's deploy list — X1;
  `deploy_tree` rename loop untouched, D11); non-root rule mirrors real
  installs; offline-safe (network check = deferred note); refusal exit
  codes mirror real runs (2). Post-install report wired to the Phase 2
  runner with the live-verifiable vs reboot-required split printed per
  check (blueprint §5.2). Sandbox manifest-identical test in
  `tests/check.sh` from this phase on (X1: runs on every subsequent
  deploy/walker change).
- **Scope (`arch-port` only):** Plymouth doctor row (X5) — theme dir
  present on `arch-port`, absent-stream on `main`. **REBOOT-REQUIRED:**
  splash appearance, first-boot service starts, and TTY1 autologin can
  only be proven by rebooting checkmate; the row reports
  `reboot-required` until the human verifies there. Merge-forward of the
  shared `install.sh` is expected to conflict (arch-port carries +204
  lines); resolution is part of this phase and is reported as such.
- **Verification (sandbox-only):** fixture-HOME dry runs (populated,
  symlinked-`.config`, empty) with hash+mtime zero-write proof; real
  `--dry-run` on the live machine is read-only and may be human-run.
- **Gate:** zero-write proof green; real-install path byte-identical when
  `--dry-run` absent (`bash -n` + sandbox redeploy suite).

## Standing rules across all phases

- Sandbox/temp verification only (Q6); nothing destructive to `$HOME`
  outside overridden `XDG_*`/`HOME` fixtures.
- No package installs, service changes, session kills, pushes, tags, or
  history rewrites at any phase (envelope §1).
- RAM claims stay UNVERIFIED until the human runs the D10 protocol on both
  machines; gates are deltas vs the v1 baseline, absolute ≤900 MB is WARN
  until baselines exist (D10).
- Every report labels claims VERIFIED (command + output) / UNVERIFIED
  (reason) / REBOOT-REQUIRED.
