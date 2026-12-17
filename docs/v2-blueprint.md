# K.OX v2 — Architecture Blueprint (Design Only)

**Status:** DESIGN ONLY. No implementation is authorized by this document.
**Session railguards:** R1–R8 apply. Every dependency/contract change is marked
**REQUIRES HUMAN APPROVAL**. Every performance claim is a target or an
assumption and is marked **UNVERIFIED** until measured on both machines.
**Strategic decision (given, not reopened):** v2 is not a monolithic Quickshell
clone of Omarchy. v2 closes the cohesion gap — unified motion, live theme
preview, mature update/verification UX, hardened installer — while preserving
modularity and dual-init (Artix/OpenRC on `main`, Arch/CachyOS/systemd on
`arch-port`) as the moat.

**Baseline observed at design time (evidence, not assumption):**

- `ARCHITECTURE.md` (last updated 2026-12-13), `CHEATSHEET.md`, `install.sh`,
  `.local/bin/kox`, and all of `.config/hypr/*.lua` were read in full.
  Supporting surfaces read in full or in relevant part: `kox-theme`,
  `kox-wallpaper`, `kox-bar`, `kox-coverflow` + `kox-coverflow.qml`,
  `quickshell/lock.qml`, `kox-panel` (motion/CSS/signal paths), `kox-osd`,
  `kox-scale`, `kitty.conf`, `fuzzel.ini`, `mako/config`, Waybar
  `config.jsonc`/`style.css`/`theme-scale.css`/`theme-accent.css`.
- `git log` HEAD at design time: `d952b0e` ("Feat: auto-install Ndot 57
  lockscreen font in install.sh"). `ARCHITECTURE.md` names migration baseline
  `b859001`; that is older than HEAD — treat the working-tree files, not the
  baseline string, as truth.
- **The worktree was dirty at design time** (staged modifications including
  `kox-record`, `kox-record-status`, bar-style templates, `bindings.lua`,
  `kox`). `kox update` refuses a dirty tree by design. §7 phases therefore
  assume the human first commits/stashes this pre-existing work; this
  blueprint does not touch it.

---

## 1. SUMMARY

K.OX v2 is a cohesion release, not a rewrite: the same modular components
(Hyprland Lua, Waybar island, Quickshell lockscreen + coverflow pickers,
GTK3 panels, `kox-osd`, `kox-scale`, Mako, Fuzzel, Kitty, hypridle, cliphist)
keep their owners, their state files, and their replaceability, but they learn
to move as one language, preview themes live before committing, and prove
after every update that the deployed system is the system that is actually
running — with a rollback path when it is not. v2 is not a unified shell
process, not a new daemon, and not a boot/config change. Success looks like:
a user browsing themes sees the desktop recolor around the picker and can
press Esc back to exactly what they had; `kox update` ends with a health
report and a "what changed" summary instead of silence; `kox rollback`
restores the previous deployed state without touching live-only state; and
`install.sh --dry-run` shows every mutation before any mutation happens —
all inside the existing ≤ 900 MB idle RAM budget (target **UNVERIFIED** until
measured per §1.1) on both init systems.

| Goal | v1 state | v2 target | Risk | Effort |
| --- | --- | --- | --- | --- |
| Unified motion | Partial: Hyprland curves + panel + coverflow already share families; Waybar hover uses divergent `ease` 150 ms; lockscreen durations are literals; OSD uses a different easing model (§2) | One documented token set; every surface maps to a named tier; `verify_animations` extended to check tokens | Low (values mostly unchanged; drift, not revolution) | M |
| Live theme preview | None: coverflow applies only on Enter; Esc changes nothing because nothing was applied | Browsing a card live-applies accent (± wallpaper) via existing cascade legs; Esc/Enter-commit semantics with crash-safe snapshot revert (§3) | Medium (partial-apply, stale-snapshot states) | L |
| Update health + what-changed | `verify_animations` only (speeds + one grep + optional reload) | Full post-update health check reusing `kox doctor` checks + verify pattern; printed diff summary (§4) | Low (read-only checks) | M |
| `kox rollback` | Manual only (`~/.config-backup-*` + reinstall, undocumented as a flow) | Journal-based rollback to previous deployed HEAD, verified before and after; backup-restore as last resort (§4.3) | Medium (wrong-target restore) — mitigated by refusal rules | M |
| Installer `--dry-run` | Absent | Read-only preview of every mutation, sandbox-proven zero-write (§5.1) | Medium (a missed mutation site breaks the guarantee) — mitigated by test | M |
| Post-install health report | `verify_deploy()` (4 file checks) + `verify_critical_services()` | One report separating live-verifiable from reboot-required, honestly (§5.2) | Low | S–M |
| Modularity contract | ARCHITECTURE rules §3/§5 | Explicit v2 rules + ownership table + "no second owner" (§6) | Low | S |

### 1.1 Measurement method for every RAM/latency claim in this document

Claims below are stated as targets (**UNVERIFIED**). The acceptance method for
any phase that claims a delta: on each machine (Artix NVMe, Arch/CachyOS
SATA), boot to the idle desktop, wait 60 s, sum RSS
(`ps -o rss= -p <pids>`) over the session process set (Hyprland, Waybar,
kox-panel daemon, kox-osd, mako, hyprpaper, hypridle, quickshell if resident,
wl-paste watchers), and record the total against the ≤ 900 MB budget.
v1 reference points from the brief (Artix ~900 MB idle; Arch/CachyOS
~1.0–1.4 GB under load) are context, not v2 measurements.

---

## 2. UNIFIED MOTION SPEC

### 2.1 v1 inventory (verified from source — proposals only where marked)

| Surface | File(s) | v1 duration | v1 curve | Notes |
| --- | --- | --- | --- | --- |
| Windows (`windows`, `windowsIn`, `windowsOut`) | `.config/hypr/looknfeel.lua` | speed 2.5 = **250 ms** | bezier `koxOutCubic` `(0.05,0.9)(0.1,1.0)`, style `slide` | Checked at runtime by `verify_animations` in `.local/bin/kox` (`KOX_ANIM_SPEED=2.5`) |
| Workspaces | `looknfeel.lua` | **250 ms** | `koxOutCubic`, `slide` | Same check |
| Layer base (`layers`) | `looknfeel.lua` | speed 2 = **200 ms** | bezier `koxOutExpo` `(0.16,1.0)(0.3,1.0)`, style `fade` | `KOX_LAYER_SPEED=2` |
| Mako notifications | `looknfeel.lua` layer rule `slide right` on namespace `notifications`; inherits `layers`; `.config/mako/config` `default-timeout=3000` | **200 ms** in, 3 s display | `koxOutExpo` via layer rule | `verify_animations` also greps `looknfeel.lua` for the `slide right` rule |
| Fuzzel launcher | `looknfeel.lua` layer rule `fade` on namespace `fuzzel`; inherits `layers`; `.config/fuzzel/fuzzel.ini` has no animation keys | **200 ms** | `koxOutExpo` via layer rule | Fuzzel itself animates nothing |
| GTK panels (`kox-panel`) | `.local/bin/kox-panel` `DEFAULT_CSS` + `PANEL_TRANSITION_MS=200` | **200 ms** open/close; refresh deferred by the same 200 ms (`GLib.timeout_add`) | CSS `cubic-bezier(0.16,1.0,0.3,1.0)` = `koxOutExpo` on `margin-top` + `opacity` | GTK3 has no widget transform; slide-fade via margin+opacity is the documented substitute |
| Waybar workspace buttons | `.config/waybar/style.css` `#workspaces button` | `all 0.2s`, `background-color 0.25s` | `cubic-bezier(0.05,0.9,0.1,1.0)` = `koxOutCubic` for background; `all` uses CSS default `ease` | Partially aligned already |
| Waybar pills (wifi/bt/pulse/battery/power hover) | `style.css` | **150 ms** | CSS `ease` | **Divergent**: neither curve nor tier matches the Hyprland language |
| Waybar recording pulse | `style.css` `@keyframes kox-recording-pulse` | 1 s infinite alternate | `ease-in-out` | Functional status pulse, not a transition — candidate sanctioned exception |
| `kox-osd` | `.local/bin/kox-osd` | No fixed duration: exponential chase, `FRAC_TAU_MS=50`, `OP_TAU_MS=70`, hide after `HIDE_MS=1600`; settles ~150 ms under bursts (file comment) | `1-exp(-dt/tau)` per frame (tick callback), not a bezier | Continuous-chase model; key-repeat bursts must not restart a timed transition |
| Quickshell lockscreen | `.config/quickshell/lock.qml` | Veil 200 ms; entrance staged (clock 260, settle-scale 320, date 220 after 90 pause, pill 220 after 170 pause; ~390 ms total); exit 90/110/150 ms (~150 total); pill color/border 160 ms; focus ring 180 ms; status 140 ms; fail flash 60 up + 460 down; shake 5×45 ms | `Easing.OutCubic` throughout; shake `OutQuad` | All literals; no shared constants |
| Coverflow pickers | `.config/kox-pickers/kox-coverflow.qml` `animDur=200`, `animEase=Easing.OutCubic`; `highlightMoveDuration`, card/dot `Behavior` scale+opacity all use them; quit grace 150 ms; slideshow step 1600 ms | **200 ms** | Qt `OutCubic` (polynomial `1-(1-t)^3`) | Perceptual equivalence to `koxOutCubic` bezier is **UNVERIFIED** |

**Reading of the inventory:** v1 already has two curve families and two
duration tiers (250 ms window/workspace, 200 ms layer/panel), which is a
language in embryo. The incoherence is at the edges: Waybar hover (`ease`,
150 ms), the lockscreen's many literals, and the OSD's chase model. v2
unifies the edges; it does not retune the core values without evidence.

### 2.2 v2 motion language (proposal — every value below is a proposal, not a fact)

Named tokens. Durations are milliseconds; curves are the two existing v1
families, kept because the compositor checks already enforce them.

| Token | Duration | Curve | Surfaces (proposal) |
| --- | --- | --- | --- |
| `motion.window` | 250 | OutCubic bezier `(0.05,0.9)(0.1,1.0)` (`koxOutCubic`) | windows, windowsIn/Out, workspaces |
| `motion.layer` | 200 | OutExpo bezier `(0.16,1.0)(0.3,1.0)` (`koxOutExpo`) | Mako slide, Fuzzel fade, layer base |
| `motion.panel` | 200 | OutExpo (CSS `cubic-bezier(0.16,1.0,0.3,1.0)`) | `kox-panel` open/close |
| `motion.picker` | 200 | OutCubic (Qt `Easing.OutCubic`) | coverflow card/dot/highlight motion |
| `motion.interact` | 150 (**proposed change**) | OutCubic bezier (CSS `cubic-bezier(0.05,0.9,0.1,1.0)`) (**proposed change** from `ease`) | Waybar pill/workspace hover feedback only |
| `motion.lock-*` | veil 200; entrance stages 260/320/220/220 with 90/170 staggers; exit ≤150; micro 140–180 | OutCubic; shake OutQuad (sanctioned exception, §2.4) | lockscreen choreography, expressed as named constants instead of literals |
| `motion.osd-*` | chase taus 50/70; hide delay 1600 | exponential chase (sanctioned exception class, §2.4) | `kox-osd` only |
| `motion.status-pulse` | 1 s infinite | ease-in-out (sanctioned functional exception) | Waybar recording indicator only |

Explicitly **not** unilateral changes: `motion.window`/`motion.layer`
durations stay 250/200 because `verify_animations`, the layer rules, and user
muscle memory already encode them. If the human wants different core numbers,
that is a separate decision (Open Question OQ1).

### 2.3 Source of truth — options, trade-off, recommendation

**Option A — Shared token file + generated artifacts (recommended).**
One canonical token definition lives in the repo; a one-shot apply step
(never a daemon) renders the per-format snippets each consumer already
knows how to read, following the proven `kox-scale` pattern
(`theme-scale.css`, `kox-panel/scale.css`):

- Hyprland: tokens rendered into `looknfeel.lua` values (or a generated
  Lua include read by `looknfeel.lua` — see note below).
- Waybar: generated `theme-motion.css` imported by `style.css` next to
  `theme-scale.css`/`theme-accent.css`.
- `kox-panel`: generated `motion.css` appended in `load_css()` after
  `scale.css` (Gtk CssProvider has no `@import` of repo paths at runtime
  beyond what `load_css()` already concatenates).
- QML (coverflow, lockscreen): tokens applied at build/deploy time as
  literals, OR read at runtime via `FileView` (the lockscreen already does
  exactly this for accent from `theme-accent.css` with `watchChanges`).
  Runtime-read is possible but adds a file-watch surface; deploy-time
  literals keep QML self-contained. **Proposal: deploy-time literals,
  verified by grep (§2.5).**
- Mako/Fuzzel: **cannot read tokens at all** (no duration keys in
  `mako/config`/`fuzzel.ini`); they inherit Hyprland `layers`. Their
  "reading" is the layer rule in `looknfeel.lua`. Any design claiming they
  consume a token file directly is wrong for v1's binaries.

Trade-off: one truth, but a generator must exist and run at the right times
(boot self-heal like `kox-scale apply`, theme apply, install). The natural
host is an extension of `kox-scale` (it already runs at boot via
`autostart.lua`, owns write-if-changed + targeted signals, and is a one-shot
script, satisfying R4's "extend existing components" preference).
**Extending `kox-scale` to also own motion generation is a contract change
to a load-bearing script: REQUIRES HUMAN APPROVAL.** Alternative host: a new
one-shot `kox-motion` script — cleaner ownership, but a new file + a new
autostart line; also **REQUIRES HUMAN APPROVAL** (R4). RAM delta target:
0 MB resident (one-shot at apply/boot only) — **UNVERIFIED**, method §1.1.

**Option B — Documented contract + verification only.**
Tokens live in this blueprint/`ARCHITECTURE.md`; each component keeps its
own constants; `kox doctor`/health check (§4) greps every site against the
contract and fails loudly on drift. Trade-off: zero new machinery, zero
contract change, but drift is detected, not prevented; every future surface
must remember to copy values by hand.

**Recommendation:** Option A with the `kox-scale` host, **plus** Option B's
verification greps permanently (generator and checker are complements, not
alternatives). If the human rejects touching `kox-scale`, fall back to
Option B alone for v2 and revisit. This is Open Question OQ2.

Note on `looknfeel.lua`: it already reads `theme-border` via `io.open` with
a fallback, so a generated Lua token include fits its existing style — but
any new `require`/`dofile` in the loader path touches the rescue-bind
contract surface (§5.1 of ARCHITECTURE). Simplest safe form: the generator
rewrites the token block **inside** `looknfeel.lua` between marker comments
(the pattern `kox-theme` already uses for the kitty managed block), keeping
the module count and load order unchanged. Marker-rewrite inside
`looknfeel.lua` still touches a config file deploy owns; **REQUIRES HUMAN
APPROVAL** if it changes load semantics beyond the token values.

### 2.4 Sanctioned exceptions (documented, bounded)

1. **`kox-osd` chase model.** A timed transition is wrong for key-repeat
   bursts: the bar must chase the latest level every frame. The exponential
   taus are the token; the *model* is the exception. Any future timed
   volume UI must justify itself against this.
2. **Lockscreen failure shake/flash.** Communicative, accessibility-relevant
   motion; `OutQuad` shake and 60/460 flash stay, named as exceptions.
3. **Waybar recording pulse.** Infinite status indication, not a state
   transition; stays `ease-in-out` 1 s.
4. **Slideshow/play timers** (coverflow 1600 ms step, quit grace 150 ms):
   interaction timing, not motion language; documented, not tokenized.

### 2.5 Which v1 files read which tokens (proposal)

| File | Tokens consumed | Mechanism (proposal) |
| --- | --- | --- |
| `.config/hypr/looknfeel.lua` | `motion.window`, `motion.layer` | Marker token block (source of generated truth for Hyprland) |
| `.local/bin/kox` (`verify_animations`) | expected `motion.window`/`motion.layer` speeds | Derive from tokens, or contract-grep both sites (Option B check) |
| `.config/waybar/style.css` | `motion.interact` | Generated `theme-motion.css` import (survives `kox-bar` rendering only if every `bar-styles/*/style.template.css` keeps the import line — §3.4) |
| `bar-styles/*/style.template.css` (×4) | `motion.interact` transitively | Must retain `@import "theme-motion.css"`; templates must not hardcode the hover transition |
| `.local/bin/kox-panel` | `motion.panel` | `PANEL_TRANSITION_MS` from token; CSS transition in generated `motion.css` appended by `load_css()` |
| `.config/kox-pickers/kox-coverflow.qml` | `motion.picker` | `animDur`/`animEase` literals kept in sync by verify grep |
| `.config/quickshell/lock.qml` | `motion.lock-*` | Named root properties replacing literals; verify grep |
| `.local/bin/kox-osd` | `motion.osd-*` (exception) | Constants documented; no generator |
| `.config/mako/config`, `.config/fuzzel/fuzzel.ini` | — | No change possible/needed; inherit `motion.layer` via Hyprland |

---

## 3. LIVE THEME PREVIEW (coverflow)

### 3.1 v1 facts the design builds on

- Picker flow today: `kox-theme` builds JSON (`label/image/bucket/accent`
  per theme), calls `kox-pickers/kox-coverflow` (env in
  `KOX_CF_JSON/KOX_CF_OUT/KOX_CF_TITLE/KOX_CF_INITIAL`, result index out via
  `/tmp` file; exit 2 = cancel, exit 1 = Quickshell missing/failed →
  fuzzel fallback). The QML (`kox-coverflow.qml`) owns navigation
  (`move()`, `select()`, `cancel()`); **nothing is applied while browsing**.
- Commit path: `apply_spec()` in `kox-theme` runs the 7-step cascade
  (Waybar accent + SIGUSR2 → Fuzzel colors → Mako border + `makoctl reload`
  → Kitty block + live `kitty @ set-colors` → wallpaper via
  `kox-wallpaper --set` (skipped under `--restore`) → Hyprland border via
  `theme-border` + `hyprctl eval` → GTK gsettings + `settings.ini`), then
  writes state (`pickers/theme`, clears `pickers/accent`) and notifies
  `N/7 steps`.
- Every leg already has a live-apply mechanism — preview reuses them; it
  invents no new IPC. Notable existing live readers: the lockscreen QML
  watches `theme-accent.css` (`FileView watchChanges`), so accent changes
  are already visible to the next lock with no signalling code.
- `kox-panel` reads accent from `theme-accent.css` inside `load_css()`;
  the **daemon** reloads CSS on `SIGHUP` (`_reload_css`). The standalone
  one-shot panel path has no SIGHUP handler — preview signalling must
  target the daemon only and accept that a standalone panel opened later
  reads the then-current file anyway.
- `kox-wallpaper --set` **restarts hyprpaper** (kill, `sleep 0.3`, relaunch)
  unless the same image already owns state+conf+live daemon. That is the
  single heaviest leg to fire per arrow-key.

### 3.2 Interaction design (proposal)

- Browsing (arrow keys, mouse click-focus, slideshow advance, color-dot
  filter resulting in a new selection) fires a **preview** of the focused
  card after a debounce (§3.4): accent-family legs apply live; the picker
  stays open; the card rim already shows the candidate accent.
- **Enter** commits: full `apply_spec()` (all 7 legs incl. wallpaper +
  GTK), state files written, preview snapshot discarded, notification as
  today. **Esc** (or window close without selection) **reverts** to the
  pre-picker snapshot, then exits with the existing cancel code (exit 2),
  preserving every caller's current fallback logic.
- Double-click = select (existing) = commit immediately, identical to Enter.
- The fuzzel fallback path gets **no preview** (fuzzel has no focus-change
  hook usable here; v1 fallback behavior is preserved byte-for-byte).
- Wallpaper in preview: **proposal — excluded from the default preview
  tier** (accent + border legs only), with an opt-in knob only if the
  human wants it (OQ3). Rationale: per-browse hyprpaper restarts flicker,
  cost a 0.3 s sleep each, and churn `hyprpaper.conf` + wallpaper state —
  the exact partial-apply risk this feature must avoid. Border preview
  (step 6) gives most of the "desktop recolors around me" feedback without
  touching the wallpaper daemon.

### 3.3 Preview cascade (proposal: split `apply_spec` into tiers)

`apply_spec()` is refactored into **preview legs** (live-only, no state
files, no notifications) and **commit legs** (today's full cascade).
Refactoring `apply_spec` is behavior-preserving only if the commit path's
step counting (`N/7`, `6` under `--restore`) and `--restore` wallpaper skip
survive untouched — acceptance test in §3.5.

| Leg | Commit (v1, unchanged) | Preview (proposal) | Signal/mechanism |
| --- | --- | --- | --- |
| 1 Waybar accent | Write `theme-accent.css`, `pkill -USR2 -x waybar` | Same write + SIGUSR2 (file content differs; revert rewrites it) | `SIGUSR2` |
| 2 Fuzzel colors | `sed` prompt/match/selection in `fuzzel.ini` | Same sed (next fuzzel launch shows it; nothing live to signal) | Config write only |
| 3 Mako border | `sed border-color` + `makoctl reload` (SIGUSR1 fallback) | Same | `makoctl reload` |
| 4 Kitty | Rewrite managed block + live `kitty @ set-colors` | **Live leg only** (`kitty @ set-colors` to `unix:@kox-kitty`); managed block written at commit/revert only, else every browse rewrites `kitty.conf` | Remote socket, best-effort |
| 5 Wallpaper | `kox-wallpaper --set` | **Skipped** (default; OQ3) | — |
| 6 Hyprland border | Write `theme-border`, `hyprctl eval hl.config(...)` | Same | `hyprctl eval` (no `keyword` in this build — ARCHITECTURE §3.12) |
| 7 GTK | gsettings + both `settings.ini` | **Skipped in preview** (gsettings writes per browse are dconf churn with no visible picker-adjacent benefit; commit/revert apply) (**proposal**) | — |
| Panel accent | *(v1: none — panel re-reads on next `load_css()`)* | `SIGHUP` to `kox-panel --daemon` (**new leg, proposal**) so open/next panels show candidate accent text color | `SIGHUP` |
| Lockscreen accent | — | Automatic via existing `FileView` watch on `theme-accent.css` | None needed |
| State files | `pickers/theme` written, `pickers/accent` removed | **Never written during preview** | — |
| Notification | `N/7 steps` | **None during preview** (would spam mako per arrow-key) | — |

Latency target for one preview application: **UNVERIFIED**. Budget to
measure: debounce (proposal 120–200 ms after last navigation) + legs 1/3/6
+ panel SIGHUP. The wallpaper leg's 0.3 s sleep is the strongest argument
for its exclusion; including it converts preview latency into visible
flicker per browse step.

### 3.4 Revert safety and crash semantics (proposal)

**Snapshot.** Before the first preview leg fires, `kox-theme` captures the
exact pre-picker values of every file/dir the preview tier can touch:

- `~/.config/kox/pickers/theme`, `.../accent`, `.../theme-border`,
  `.../wallpaper` (if wallpaper preview ever enabled), `.../bar` (untouched
  by preview; recorded for completeness — see §3.5 interaction),
- `~/.config/waybar/theme-accent.css` (whole file — one line),
- the three accent lines of `~/.config/fuzzel/fuzzel.ini` (prompt/match/selection),
- `border-color` line of `~/.config/mako/config`,
- kitty live colors are *not* persisted during preview, but revert must
  re-fire `kitty @ set-colors` with the snapshot accent to undo live-leg
  changes,
- (commit-tier only) kitty managed block, GTK `settings.ini` pair +
  gsettings values, `hyprpaper.conf` path line.

**Where the snapshot lives — the decision that matters.** Two candidates:

- **(i) `$XDG_RUNTIME_DIR/kox-theme-preview.snapshot`** (proposal):
  per-boot by construction (same lifetime rationale as
  `kox-scale-boot.log`); a reboot clears a stale snapshot; `deploy_tree`
  never sees it. A crash mid-preview leaves it in place for the *same boot*
  to recover from.
- (ii) `~/.config/kox/pickers/.preview` (alternative): survives reboot,
  but becomes a new live-only state file deploy must preserve forever, and
  a stale one found weeks later forces a "revert to what?" judgement.
  Rejected as default; see OQ4.

Snapshot format: a directory mirroring relative paths (copies of the small
files above) + a manifest line (`picker_pid`, `started_epoch_s`). Copying
whole small files beats encoding values in a custom format — revert is
"put these bytes back, re-fire these signals," reusing commit-leg
mechanisms. **A new snapshot location under `$XDG_RUNTIME_DIR` adds no
deployed-tree state; if the human prefers (ii), that is a state-contract
change: REQUIRES HUMAN APPROVAL.**

**Crash mid-preview.** Failure modes and recovery (proposal):

1. QML/wrapper killed (SIGKILL, crash): wrapper exits non-zero; the
   `kox-coverflow` contract already distinguishes exit 1 (failure) from
   exit 2 (cancel). `kox-theme` on exit 1 must **revert from snapshot**
   before falling through to fuzzel — fuzzel then offers the *original*
   theme as current, not the crashed preview. (Today exit-1 falls through
   with nothing applied; with preview this ordering is load-bearing.)
2. `kox-theme` itself killed mid-preview: snapshot + manifest survive
   (same boot). Recovery hook: the *next* `kox-theme` invocation (any
   mode) and `kox doctor` first check for a snapshot whose `picker_pid`
   is dead; if found, revert and delete before proceeding, and report
   `[OK] stale preview reverted` / `[FAIL] …` respectively. Also checked
   by the §4 health check. Auto-revert on a timer/watcher is **rejected**:
   it would need a resident process (R4).
3. Machine reboots mid-preview: `$XDG_RUNTIME_DIR` snapshot is gone, but
   so is every live leg (Waybar/mako/kitty reap from persisted files).
   Persisted preview writes that *did* land (theme-accent.css, fuzzel.ini
   lines, mako border, theme-border) would survive the reboot while state
   files still name the old theme — a real desync. Mitigation (proposal):
   the first `kox-theme --restore` / installer restore pass compares
   persisted accent files against `pickers/theme` + `theme-border` and
   re-applies the committed theme when they disagree (i.e., extend the
   existing restore-verification idea; the §4 health check flags the same
   mismatch live). Residual risk without this check is **UNVERIFIED**
   frequency; the check is cheap and read-only, so it is included.
4. A leg fails mid-preview (e.g. mako not running): preview steps are
   best-effort per leg (same `|| true` idiom as v1); failure of one leg
   degrades the preview cosmetically. Snapshot revert re-fires all legs,
   so a transient failure heals on Esc. Commit path keeps v1's honest
   `N/7` accounting unchanged.

### 3.5 Trade-offs and interactions

- **Latency vs. fidelity.** Full 7-leg preview per browse is faithful but
  slow/flickery (hyprpaper restart, gsettings churn). Accent-tier preview
  (§3.3) is fast and covers what the picker is *about* (accent + borders);
  the wallpaper/GTK delta only appears at commit. If the human wants
  wallpaper preview, expect visible lag per step — OQ3.
- **Partial apply.** Signals are fire-and-forget (`pkill`, `makoctl`,
  `hyprctl eval`); Waybar may miss a SIGUSR2 if not running (harmless:
  next start reads the file), kitty socket may be absent (best-effort in
  v1 already). Preview must never *count* legs or claim success.
- **Interaction with `kox-scale`.** Scale owns `theme-scale.css`,
  `"height"`, `scale.css`, kitty `font_size`, fuzzel size, mako font.
  Preview writes none of those. Shared signals: Waybar SIGUSR2 reloads
  *both* accent and scale CSS — a preview SIGUSR2 during a concurrent
  `kox scale` is benign (files are disjoint; last writer per file wins;
  reload reads current bytes). Panel SIGHUP reloads scale.css too — same
  argument. No ordering lock is proposed; **concurrent scale+preview
  behavior is UNVERIFIED** and listed for the §7 test pass.
- **Interaction with `kox-bar`.** `kox-bar` renders `__ACCENT__` from
  `theme-accent.css` *at render time*. If a user could run `kox bar`
  mid-preview (picker holds keyboard focus on its own surface; bar picker
  cannot open simultaneously in practice), the rendered template would bake
  the candidate accent while state still names the old theme. Mitigation
  is the same restore-consistency check as §3.4(3): committed state wins
  on next restore/health check. Note bar templates are also the §2.5
  `@import theme-motion.css` constraint surface.
- **RAM.** Preview reuses the already-running Quickshell picker process
  and one-shot leg commands; target resident delta ≈ 0 MB (**UNVERIFIED**,
  §1.1). No new daemon, no watcher (R3/R4 satisfied by construction).
- **Accessibility/robustness.** Debounce prevents seizure-like recolor
  strobing on key-repeat; slideshow mode previews each auto-advanced card
  (same debounce path) — if that proves distracting, gate preview to
  manual navigation only (implementation choice, flagged in §7 Phase 3).

### 3.6 Acceptance tests for the preview phase (proposal)

Existing coverflow test hook (`KOX_CF_TESTDIR` scripted tour) extended:
browse → screenshot/apply assertions per leg file-content; Esc → byte-equal
restoration of every snapshotted file (`cmp`); Enter → commit equals v1
`apply_spec` output on a frozen fixture; kill wrapper mid-preview →
next `kox theme` reverts before opening; `--restore` still skips wallpaper
(ARCHITECTURE §3.7) with preview code present.

---

## 4. UPDATE & RUNTIME VERIFICATION UX

### 4.1 From `verify_animations` to a post-update health check

Today `kox update` ends with `verify_animations` (advisory): it checks the
five animation leaves (`windows`, `windowsIn`, `windowsOut`, `workspaces`
at 2.5; `layers` at 2), greps deployed `looknfeel.lua` for the Mako
`slide right` rule, force-reloads Hyprland once if stale, prints
`hyprctl configerrors`, and warns if still mismatched. `kox doctor`
separately checks PipeWire, Bluetooth, Waybar (guard-or-bar liveness), and
privileges. v2 proposal: one shared check list, run by `kox update`
(post-deploy), `kox doctor` (on demand), `install.sh` post-install report
(§5.2), and `kox rollback` (pre/post). One implementation, four callers —
no check is implemented twice.

Proposed check list (each row: what PASS looks like; anything else is FAIL
or SKIP-with-reason, never silent):

| # | Check | PASS signal | FAIL/SKIP signal |
| --- | --- | --- | --- |
| 1 | Hyprland config errors | `hyprctl configerrors` empty (v1 idiom: empty string = clean) | Non-empty output printed verbatim; FAIL |
| 2 | Animation runtime | `hyprctl animations` speeds match tokens (§2) for all five leaves | One reload attempted (v1 behavior), then FAIL with expected/actual |
| 3 | Mako slide rule deployed | `slide right` layer rule present in live `looknfeel.lua` (mako namespace) | Missing → FAIL (deployed tree ≠ repo intent) |
| 4 | Binds registered | `hyprctl binds -j` count > 0; count printed vs 118 baseline as *information* (baseline drifts as binds are added — OQ5) | 0 → FAIL (Emergency Mode territory; rescue bind contract) |
| 5 | Exactly one Waybar | `pgrep -x waybar` count == 1 | 0 or >1 → FAIL (duplicate-bar race, ARCHITECTURE §5.2) |
| 6 | Panel daemon | `$XDG_RUNTIME_DIR/kox-panel.sock` connectable (or daemon pid alive) | Unreachable → FAIL with "standalone fallback still works" note |
| 7 | Mako alive | `makoctl mode` answers / mako pid present | FAIL (notifications down) |
| 8 | Bluetooth state coherence | `kox-bt-state.json` exists and `bluetoothd`/`bluetooth` service active per init | Service down → FAIL; stale-file heuristic **not** used (daemon writes on change only) |
| 9 | Scale consistency | Recomputed expectations from `ui-scale` match `theme-scale.css`, waybar `"height"`, `scale.css`, kitty `font_size`, fuzzel `:size=`, mako font size | Any mismatch → FAIL naming the leg (this is §3.4(3)'s detector, generalized) |
| 10 | Theme consistency | `pickers/theme` (or `accent`) agrees with `theme-accent.css` + `theme-border` well-formedness (`rrggbbaa`) | Mismatch → FAIL; also the stale-preview detector (§3.4) when a snapshot exists |
| 11 | Wallpaper coherence | `pickers/wallpaper` path exists; `hyprpaper.conf` path matches it; hyprpaper pid present | Missing file or dead daemon → FAIL |
| 12 | Bar coherence | `pickers/bar` names a staged style; live `config.jsonc` contains `custom/recording`; no unsubstituted `__TOKEN__` remains | FAIL naming the token/style |
| 13 | Cursor state | `pickers/cursor` value resolves to an installed theme dir (`~/.local/share/icons`, `/usr/share/icons`) | FAIL |
| 14 | Services enabled (per init) | systemd: `is-enabled` true for NetworkManager/bluetooth/power-profiles (+connman *disabled*); OpenRC: `rc-update show` equivalents. Enabled ≠ active: label column "enabled (boot)" vs "active (now)" honestly | FAIL per unit |
| 15 | BlueZ + polkit gates | `AutoEnable=true` in `/etc/bluetooth/main.conf`; `49-kox-network.rules` installed | FAIL (panel Wi-Fi privileged ops break without it — ARCHITECTURE §3.10) |
| 16 | Kitty fullscreen guard | `remember_window_size no` present in `kitty.conf` | FAIL (known fullscreen regression) |
| 17 | Lock surface present | `lock.qml` + `pam/lock.conf` readable; `KOX_LOCK_DRY` probe **only on explicit request** (it maps a test window — side effect; OQ6) | Default: file-presence PASS/FAIL only |
| 18 | PipeWire / privileges | Existing `kox doctor` checks, unchanged | As today |

Rules for the check runner (proposal): read-only except the one sanctioned
`hyprctl reload` in check 2 (v1 precedent); no check may kill/restart a
component; every FAIL prints the remediation command; exit code non-zero iff
any FAIL (today `verify_animations` failure is advisory in `kox update` —
whether update should *fail* on health FAIL is a human decision, OQ7;
default proposal: update reports FAIL prominently but its exit status stays
0, matching v1 advisory semantics, while `kox doctor` exits 1 as today).

### 4.2 "What changed" summary printed by `kox update` (proposal)

`cmd_update` today: validate → branch select → dirty check → `pacman -Syu`
→ checkout/pull → `install.sh` → `verify_animations`. It records neither the
pre-pull HEAD nor any delta. Proposal: capture at validation time
`OLD_HEAD=$(git rev-parse HEAD)` and the appearance snapshot (§4.2.3);
print after deployment, before/after the health check:

1. **Repo delta:** `git diff --stat OLD..NEW` restricted to deployed trees
   (`.config/`, `.local/`, `bar-styles/`, `themes/`, `wallpapers/`,
   `etc/polkit-1/`, `install.sh`, `.bash_profile`), plus `--name-status`
   capped (proposal: first 50 paths, then "…and N more"; full list in
   journal §4.3). If `OLD == NEW`, print "dotfiles already current".
2. **Package delta:** parse `[ALPM] upgraded` lines from
   `/var/log/pacman.log` since update start (cheap, no extra `pacman -Q`
   snapshot). Alternative (rejected as default): before/after `pacman -Qq`
   set difference — simpler semantics, cost **UNVERIFIED** on large
   systems. Fallback if pacman.log unreadable (permissions): print
   "package delta unavailable" rather than guessing.
3. **Appearance/state deltas:** read before install and after restore:
   `pickers/theme`, `pickers/accent`, `pickers/theme-border`,
   `pickers/wallpaper`, `pickers/cursor`, `pickers/bar`, `ui-scale`,
   `defaults.lua` (browser/terminal/fileManager/editor), `hypridle.conf`
   timeouts. Print each as `preserved: <value>` or `CHANGED: <old> → <new>`
   (a change during update indicates a restore bug — surface it).
4. **Runtime deltas:** animation speeds before/after (reuse check 2 output).

All four blocks are pure reads of git/files/logs — no new state except the
§4.3 journal write. Dual-init: identical on both branches (the `kox` CLI is
shared; branch selection already happens before any of this).

### 4.3 `kox rollback` (proposal)

**What it restores — two mechanisms, explicit precedence:**

- **Primary: previous deployed HEAD.** Journal (below) records
  `old_head` for the last successful `kox update`. Rollback = verify target
  (§4.3 refusal rules) → checkout that commit → run `install.sh` with
  `KOX_ASSUME_DEFAULTS=1` (same deploy path as update, minus pacman/pull)
  → health check. Live-only state survives automatically because
  `deploy_tree()` preservation is unchanged — no journal field needs to
  encode theme/scale/wallpaper.
- **Last resort: file-tree backup.** `kox rollback --from-backup <dir>`
  restores `~/.config-backup-<epoch>` (`config/`, `local-bin/`,
  `bash_profile`) over the live tree, for the case where the repo/checkout
  itself is the problem (e.g. HEAD corrupt, installer broken at that sha).
  Proposal: this path stops at printing exact manual steps for a TTY
  session (restore files, then re-run install.sh from the *restored* tree
  or a known-good checkout) rather than auto-overwriting a live session's
  `~/.config` under a running Hyprland. Auto-restore under a live session
  is **rejected** in this design (watcher races are the Emergency Mode
  incident class).

**Journal (new live-only state — REQUIRES HUMAN APPROVAL):**
`~/.local/state/kox/last-update` (candidate; XDG state dir keeps it out of
the deployed config trees entirely — deploy_tree never touches
`~/.local/state`, so preservation is structural, not coded). Written by
`kox update` *after* successful deploy+health-advisory, fields:
`timestamp`, `distro`, `branch`, `old_head`, `new_head`, `backup_dir`
(newest `~/.config-backup-*` from that run, if any). Single-generation by
design (last update only); multi-generation history is a non-goal for v2
(OQ8). `XDG_STATE_HOME` fallback to `~/.local/state` per spec.

**Checkout mechanics (proposal):** detached HEAD at `old_head`
(`git checkout <old_head>`), then install. Rationale: no history rewrite,
no branch surgery; the next `kox update` re-checks-out `main`/`arch-port`
by name (existing v1 logic) and fast-forwards normally. Print a loud
notice: "detached at <sha>; next `kox update` returns to <branch>".
Alternative (`git reset --hard <branch> <old_head>`): rejected — rewrites
the branch, destroys the "previous" pointer, and violates the spirit of
R2/R6 for a routine operation.

**Refusal rules (rollback must refuse to roll back to a broken state):**

- Dirty worktree → refuse (same guard as update; message identical).
- Journal missing/corrupt, or `old_head` absent (`git cat-file -e`) →
  refuse; suggest `--from-backup` manual path.
- `old_head` is not an ancestor of the current branch → refuse (diverged
  history means the journal and the branch disagree; human sorts it out).
- Target tree fails installer's repo-completeness preflight (the
  `install.sh` checks for QML/wrappers/bar-styles/wallpapers) **before**
  deploying → refuse with the missing paths named. Implementation:
  `git archive old_head` to a temp dir and run preflight against it with
  `HOME` pointed away from live config (ARCHITECTURE §8 precedent for
  cross-mounted verify). Cost **UNVERIFIED**; tempdir only.
- Distro detection fails / territory mismatch (journal `distro` ≠ detected)
  → refuse.
- Post-deploy health check fails → rollback reports FAIL, keeps the
  journal pointing at the *pre-rollback* state (so a second rollback
  attempt or forward `kox update` remains possible), and prints the
  rescue-bind/TTY recovery pointer. It does **not** auto-forward-fix.

**Explicit non-goals:** packages are **not** downgraded (no `pacman -Syu`
inverse; a package-caused breakage is a pacman-restoration problem, stated
honestly in output); `arch-port` Plymouth/boot assets are untouched by the
shared rollback (branch-scoped checkout only — §7 Phase 6 is separate);
`~/.config-backup-*` pruning is out of scope (human approves deletions,
ARCHITECTURE §7).

---

## 5. INSTALLER MATURITY

### 5.1 `install.sh --dry-run` (proposal)

**Contract:** `--dry-run` parses before `preflight()`; in dry mode the
installer prints a banner `DRY RUN — no changes will be made`, requires no
sudo authentication (skips `sudo -v` and the keepalive — a password prompt
in a "read-only" preview would be a trust violation), downgrades the
internet check from `die` to a printed warning (a preview must work
offline), and never executes: `pacman -S`/AUR helper, backup creation,
any `deploy_tree` rename, `pkill` of the panel, `hyprctl reload`,
`rc-update`/`systemctl` enable/start, `usermod`, polkit `install`,
BlueZ `sed -i`, Ndot download/`fc-cache`, `chmod +x` sweep, kitty cache
deletion, `.bash_profile`/`.zprofile` edits.

**What it prints, per stage:**

| Stage | Dry-run output |
| --- | --- |
| Platform | Detected distro/init labels exactly as real run (`detect_platform()` unchanged — read-only) |
| Preflight | Repo completeness results (pass/missing paths); note "sudo/internet skipped in dry-run" |
| Packages | Full resolved `PACKAGES` list for the detected init + "already installed" subset via `pacman -Q` probes + the exact `pacman -S --needed --noconfirm …` command that *would* run; AUR GTK list + helper that would be used, or the warning text |
| Backup | Would-be `~/.config-backup-<epoch>` path + file/count summary that *would* be copied (walk, don't copy) |
| Deploy | Per-tree diff: `CREATE n / UPDATE n / IDENTICAL n` for `.config`, `.local`, themes staging, bar-styles staging — computed by `cmp -s` per file + type-change detection, **without creating the staging dir**; live-only preserved files listed as `PRESERVE` (ui-scale seed, bar seed, defaults.lua, hypridle.conf cases printed explicitly). Wallpaper dir: `INSTALL n / SKIP-PRESENT n` mirroring the real no-clobber rule |
| Restore/hygiene | Which saved-state restores *would* fire (theme/wallpaper/cursor/bar presence), scripts that *would* be chmodded (count), kitty cache present→would-delete |
| Shell/services/groups/system | Marker-block state for PATH/autologin (present/needs-refresh/would-add), per-unit enabled-line state + exact enable commands (init-appropriate), group diff (`needed`), polkit rule would-install lines, BlueZ AutoEnable current state |
| Font | Ndot present? URL + expected SHA-256 that *would* be fetched/verified |
| Summary | Counts by verb (WOULD CREATE/UPDATE/SKIP/ENABLE…), final line "dry-run complete: 0 writes" |

**Guarantee mechanism (the hard part, stated honestly):** the installer is
~1780 lines of direct mutation (`sed -i`, `mv`, `cp`, `sudo …`) with no
single `run()` choke point. A flag sprinkled at the top level does **not**
guarantee zero writes. Proposal, in order of strength:

1. **Sandbox acceptance test (required for sign-off):** run dry-run with
   `HOME` pointed at a populated fixture tree; hash the entire fixture
   (file list + `sha256sum` manifest + modes) before and after; require
   byte-identical manifests and identical mtimes. Also run with a
   symlinked `~/.config` (deploy_tree's documented edge) to prove the
   diff walker follows the same resolution as the real deploy.
2. **Guard discipline:** every mutating helper gets an explicit
   `DRY_RUN` branch at its mutation site (not just call-site skipping, so
   future edits inside a helper inherit safety); `deploy_tree` gains a
   diff-only mode.
3. **Audit list:** the §5.1 table above is the checklist; each row maps to
   named functions in `install.sh`
   (`install_packages`, `backup_existing_configs`, `deploy_dotfiles`,
   `deploy_wallpapers`, `deploy_themes`, `deploy_bar_styles`,
   `install_ndot_font`, `make_scripts_executable`,
   `clear_stale_kitty_cache`, `restore_user_choices`, `configure_shell`,
   `setup_services`, `setup_groups`, `install_system_files`).

**Contract sensitivity:** adding a diff mode inside `deploy_tree()` touches
the atomic-deploy core whose invariants are load-bearing (Emergency Mode
incident, ARCHITECTURE §5.8/§8). The diff walker must be a *separate*
function sharing no rename logic with the real path, and the change is
**REQUIRES HUMAN APPROVAL** with the §8 sandbox suite (files/dirs/symlinks/
broken symlinks/modes, redeploy preservation, file↔dir transitions,
concurrent-watcher, symlinked destination, failed-copy-untouched,
+ dry-run-manifest-identical) as the gate. Dual-init detection
(`detect_platform`, `KOX_INIT` override) is read-only today and stays
bit-identical in dry mode.

### 5.2 Post-install health report without a reboot (proposal)

Extend `verify_deploy()` + `verify_critical_services()` output into the
shared §4.1 check list, printed as one report with an honest two-column
boundary. What can be verified **live, today, without reboot**:

- Repo completeness of the deployed tree (files present, modes, QML readable).
- `Hyprland --verify-config` against the deployed tree (offline-safe).
- If a session is running: `hyprctl reload` + `configerrors`, animation
  speeds, binds > 0, exactly-one-Waybar, panel/mako/hyprpaper liveness,
  scale/theme/bar/wallpaper *file* consistency (checks 9–13).
- Service **enabled** state per init (`is-enabled` / `rc-update show`),
  connmand-disabled state, BlueZ `AutoEnable`, polkit rule presence,
  package presence (`pacman -Q`), script executability, marker blocks in
  profile files, Ndot font file presence + checksum.

What **requires** a reboot (or at minimum logout/login) — the report must
say so in those words, per check:

- Services actually started by init at boot (enabled-on-disk ≠ running;
  offline/chroot installs already say "starts on the next boot" in v1).
- TTY1 autologin actually handing off to `start-hyprland` (only provable
  at login; `KOX_NO_SESSION=1` escape remains).
- Group membership taking effect (`usermod` lines already warn: "after
  you log out or reboot" — keep).
- PipeWire user sockets at login on the systemd path when installed
  offline; OpenRC user-service starts at login.
- Plymouth appearance on `arch-port` (boot splash is definitionally
  reboot-verified; §7 Phase 6).
- Any kernel/driver-adjacent behavior (none claimed in v2).

This boundary is the anti-overclaim contract: a green live report means
"deploy is correct and consistent," never "the next boot is proven."

### 5.3 Preserved invariants (explicit)

- `deploy_tree()` staging + `mv -fT` atomic rename: unchanged semantics;
  §5.1 adds a separate read-only walker only. Any edit to the rename loop
  itself = **REQUIRES HUMAN APPROVAL** + full §8 sandbox suite.
- Dual-init detection (`detect_platform`, `KOX_INIT` test override,
  distro/init pairing refusals): unchanged; dry-run reuses it verbatim.
- Rescue bind contract (`hyprland.lua` order, removal only when all
  modules load and binds > 0): untouched by every proposal in §2–§5; the
  health check *asserts* it (check 4) instead of weakening it.
- Idempotence + `KOX_ASSUME_DEFAULTS=1` non-interactive path: dry-run must
  compose with it (`install.sh --dry-run` as a user; `kox update` never
  passes dry-run).

---

## 6. MODULARITY CONTRACT (v2 additions)

These rules extend ARCHITECTURE §3; on conflict, §3 wins.

- **M1 — One writer per state file.** Every file in §6.2 has exactly one
  owning component that writes it. Others may read. A second writer is a
  contract change: **REQUIRES HUMAN APPROVAL** with a migration note.
- **M2 — Signals are shared, files are not.** Multiple components may
  *signal* a consumer about their own file (Waybar SIGUSR2 from
  kox-theme/kox-scale/kox-bar; panel SIGHUP from kox-scale/preview), but a
  signal never grants write access to another component's file. Waybar's
  shared flock/`kox-waybar-autostart` liveness logic (ARCHITECTURE §5.2)
  remains the only cross-component locking, unchanged.
- **M3 — Contracts are files + signals + sockets, nothing else.** No
  component imports, sources, or execs another component's internals.
  Allowed surfaces: documented state files, documented signals
  (SIGUSR1/2, SIGHUP), documented sockets (`kox-panel.sock`,
  `unix:@kox-kitty`, mako D-Bus/`makoctl`), documented env IPC
  (`KOX_CF_*`), and the `hyprctl eval` surface. Anything else is coupling
  by accident and must be removed or promoted through review.
- **M4 — Replaceability test.** Any v2 change must pass: "replace this
  component with an upstream alternative (e.g. Mako→swaync, Waybar→anybar,
  coverflow→fuzzel-only) by changing only (a) this component's files,
  (b) its autostart line, (c) its layer/window rule if any." If a change
  fails this test, it is monolith drift: **REQUIRES HUMAN APPROVAL** with
  an explicit argument (R3).
- **M5 — No new resident processes without a verdict.** v2 adds zero
  daemons and zero polling loops. One-shot generators at apply/boot
  (Option A, §2.3) and one-shot checks (§4) are the only new execution
  shapes allowed without separate approval; each must be idempotent and
  write-if-changed where a file is produced (kox-scale idiom).
- **M6 — No second owner, second instance, second watcher.** Extends
  ARCHITECTURE §3.13 to appearance/motion/health state: one theme writer,
  one scale writer, one motion-token generator/{checker} pair, one
  journal writer (`kox update`), one preview-snapshot writer
  (`kox-theme`). Duplicate Waybar/panel/Bluetooth-watcher bans carry over
  verbatim.
- **M7 — Live-only state is untouchable by deploy.** Every v2 addition to
  live state (journal §4.3, snapshot §3.4) must state its preservation
  mechanism structurally (location outside deployed trees, or explicit
  preserve-list entry). "Hope deploy_tree skips it" is not a mechanism.
- **M8 — Dual-init by detection, always.** New checks/generators branch on
  `detect_platform`/`init_system` equivalents; shared code contains no
  `systemctl`-only or `rc-service`-only assumptions. Branch-specific deltas
  stay on `arch-port` only (Plymouth, Phase 6).
- **M9 — Verification is part of the component.** A component change that
  cannot be checked by an existing §4.1 row (or a new row added in the same
  change) is incomplete. Checks are read-only except sanctioned reloads.
- **M10 — Trips require signatures.** Cross-component imports, shared
  resident processes, second writers, deploy_tree semantic changes,
  rescue-bind changes, `main`/`arch-port` flow inversions (shared UI must
  land on `main` first): each is **REQUIRES HUMAN APPROVAL** named in the
  change itself.

### 6.1 Component ownership table (v2 consolidation)

| Component | Owns (surface) | Owns (state it writes) | Signals it sends | Reads (never writes) |
| --- | --- | --- | --- | --- |
| Hyprland entrypoint (`hyprland.lua`) | Rescue bind, module load order | — | — | Module files |
| `looknfeel.lua` | Borders/gaps/rounding, motion curves+speeds, layer rules | — (writes nothing; reads `theme-border`) | — | `theme-border` |
| `bindings.lua` | Keymap, `KOX_BINDINGS_REGISTERED` | — | — | `defaults.lua` |
| `autostart.lua` | Session start order | — | Spawns guarded autostarts | — |
| Waybar | Island bar, ghost-notch metrics | — (consumes config/css) | SIGRTMIN+8 consumed (BT) | `theme-accent.css`, `theme-scale.css`, bt-state.json |
| `kox-waybar-autostart` | Bar spawn/respawn guard, bar flock | `/tmp/kox-waybar.log` | — | Wayland socket |
| `kox-theme` (+ preview tier) | Theme cascade legs 1–7 | `pickers/theme`, `pickers/accent`, `theme-border`, `theme-accent.css`, fuzzel color lines, mako border line, kitty managed block, GTK settings (via its legs) | Waybar SIGUSR2, `makoctl reload`, kitty `@ set-colors`, `hyprctl eval`, panel SIGHUP (new leg) | `THEMES` table, picker state files for restore/snapshot |
| `kox-wallpaper` | Wallpaper apply | `pickers/wallpaper`, `hyprpaper.conf` path line | hyprpaper restart (process) | `Pictures/Wallpapers` |
| `kox-cursor` | Cursor apply | `pickers/cursor` | (config-level) | Icon theme dirs |
| `kox-bar` | Bar style rendering (full ownership of waybar config/style) | `pickers/bar`, rendered `config.jsonc` + `style.css` | Waybar SIGUSR2 | `kox-scale current`, `theme-accent.css` (`__ACCENT__`) |
| `kox-scale` | UI scale engine; (proposal) motion token generation | `ui-scale`, `theme-scale.css`, `"height"`, `scale.css`, kitty `font_size`, fuzzel size, mako font, (proposal) `theme-motion.css` | Waybar SIGUSR2/restart, panel SIGHUP, kitty `@ set-font-size`, `makoctl reload` | `ui-scale` |
| `kox` CLI | Command surface; update orchestration; (proposal) journal write, rollback, health runner | (proposal) `~/.local/state/kox/last-update` | Delegates to owners via exec | Repo git state, all state files (read-only checks) |
| `kox-panel` (+ daemon) | Wi-Fi/BT/battery dropdowns | Renderer-local only; socket `kox-panel.sock` | — | `scale.css`, `theme-accent.css` (accent text), `config.jsonc` height |
| `kox-osd` | Volume dot meter | — | — | PipeWire via pactl/wpctl |
| `kox-bt-watcher` | BT state | `$XDG_RUNTIME_DIR/kox-bt-state.json` | Waybar signal 8 | BlueZ |
| Quickshell lock (`lock.qml` via `kox-lock`) | Session lock UI | — | — | `theme-accent.css` (watch), PAM conf |
| Coverflow QML/wrapper | Picker UI + result IPC | `/tmp` result file (transient) | (proposal) preview exec to `kox-theme --preview` | `KOX_CF_*` env |
| Mako (`kox-mako-autostart` wrapper) | Notifications | `/tmp/kox-mako.log` | — | `mako/config` (border/font owned by theme/scale writers) |
| Fuzzel | Launcher/power menu | — | — | `fuzzel.ini` (colors owned by theme; font size by scale) |
| Kitty | Terminal | — | — | `kitty.conf` managed block (theme), `font_size` (scale) |
| `kox-record` / `kox-record-status` | Recording toggle + indicator | `$XDG_RUNTIME_DIR/kox-record.pid` | notify-send | wf-recorder |
| `install.sh` | Deploy (`deploy_tree`), services, shell markers, restores | `~/.config-backup-<epoch>`, seeded state (only-if-missing) | `hyprctl reload` (post-deploy) | Repo tree, detected platform |
| hypridle + `kox idle` | Idle timeouts | `hypridle.conf` (via `kox idle`) | — | — |
| `kox default` | App roles | `defaults.lua` + XDG associations | — | Installed `.desktop` entries |

### 6.2 "No second owner" — per state file (v2 restatement)

`ui-scale`→`kox-scale`; `defaults.lua`→`kox default`; `hypridle.conf`→
`kox idle`; `theme`/`accent`/`theme-border`→`kox-theme`;
`theme-accent.css`→`kox-theme`; `theme-scale.css`→`kox-scale`;
`scale.css`→`kox-scale`; `wallpaper` + `hyprpaper.conf` path→
`kox-wallpaper`; `cursor`→`kox-cursor`; `bar` + rendered waybar
config/style→`kox-bar` (with `"height"`/scale-CSS patching rights
explicitly carved to `kox-scale` per ARCHITECTURE §5.4 — the one documented
split-ownership exception, pre-existing, not extended by v2);
`kox-bt-state.json`→`kox-bt-watcher`; `kox-record.pid`→`kox-record`;
kitty managed block→`kox-theme` while `font_size`→`kox-scale`; fuzzel color
lines→`kox-theme` while `:size=`→`kox-scale`; mako `border-color`→
`kox-theme` while font size→`kox-scale`. New in v2 (both
**REQUIRES HUMAN APPROVAL**): preview snapshot→`kox-theme` only;
update journal→`kox` only.

---

## 7. MIGRATION PLAN (v1 → v2)

Ordering principle: verification/visibility first (no behavior change),
then motion (values mostly static), then preview (highest interaction risk),
then update/rollback, then installer. Shared UI lands on `main` first and
merges forward to `arch-port` (ARCHITECTURE §7). **No phase requires a
reboot to verify, except Phase 6's marked subset.** Each phase is one
concern, atomic commits (`Feat:`/`Fix:`/`Chore:`), and independently
revertible by `git revert` of its commits + redeploy (or §4.3 rollback once
Phase 5 exists). Precondition for all phases: human commits/stashes the
currently dirty worktree (see Baseline above) — this blueprint changes none of it.

### Phase 0 — Contracts on paper (docs + checker skeleton)
- **Files:** `ARCHITECTURE.md` addendum (motion tokens §2.2, ownership §6),
  `CHEATSHEET.md` (health/rollback/dry-run rows are added when the commands
  land, not before — docs must not promise absent features).
- **Risk:** none (no runtime files).
- **Rollback:** revert docs commit.
- **Verification:** human read-through; `bash -n` unaffected.
- **Branch:** `main` → merge forward.

### Phase 1 — Motion unification (Option B first, then A if approved)
- **Files:** `.config/waybar/style.css` + `bar-styles/*/style.template.css`
  (`motion.interact`: 150 ms `ease` → OutCubic bezier — the one deliberate
  feel change); `.config/kox-pickers/kox-coverflow.qml` (name the
  `animDur/animEase` as the picker token; no value change);
  `.config/quickshell/lock.qml` (literals → named root properties, no value
  change except none); `.local/bin/kox` (`verify_animations` gains token
  greps for waybar/panel/lock/coverflow sites, Option B checker).
  Phase 1b (only if OQ2 approved): `kox-scale` motion generation legs +
  `theme-motion.css` + marker block in `looknfeel.lua` +
  `load_css()` append slot in `kox-panel`.
- **Risk:** low. Hover feel change is subjective — single-line revert.
  Quickshell QML edits risk breaking the lock; dry-run gate below.
- **Rollback:** revert commit(s); redeploy. Values in `looknfeel.lua` are
  untouched in 1a, so compositor motion cannot regress there.
- **Verification:** `bash -n` on touched scripts; `Hyprland --verify-config`;
  `hyprctl reload` + `configerrors` empty; `hyprctl animations` speeds still
  2.5/2/2; `KOX_LOCK_DRY=1 quickshell -p lock.qml` visual check (maps a
  test window — human-run); coverflow test tour (`KOX_CF_TESTDIR`);
  Waybar hover eyeball; panel open/close timing unchanged (200 ms).
- **Branch:** `main` first (all surfaces shared). No reboot.

### Phase 2 — Health check consolidation (§4.1, read-only)
- **Files:** `.local/bin/kox` (shared check runner used by `doctor` +
  post-update; existing four doctor checks preserved verbatim as rows).
- **Risk:** low (read-only; the one sanctioned reload moves behind check 2
  exactly as v1 `verify_animations` does today).
- **Rollback:** revert; `verify_animations` behavior is subsumed, keep its
  output strings stable where CHEATSHEET/users may grep them.
- **Verification:** `bash -n .local/bin/kox`; `kox doctor` green on both
  machines (Artix + Arch, live sessions); deliberate-fault drills (stop
  mako → FAIL row; duplicate-waybar impossible to drill safely — code-read
  only); `kox update` dry observational run on a throwaway… (no — update
  mutates; verify by code inspection + doctor equivalence instead).
- **Branch:** `main` → merge forward.

### Phase 3 — Live theme preview (§3)
- **Files:** `.config/kox-pickers/kox-coverflow.qml` (selection-change
  preview hook + debounce Timer; `handleKey` unchanged otherwise),
  `.local/bin/kox-pickers/kox-theme` (`apply_spec` split into preview/commit
  tiers, `--preview` entry, snapshot capture/revert, stale-snapshot guard at
  every entry point, panel SIGHUP leg), `.local/bin/kox-pickers/kox-wallpaper`
  (only if OQ3 enables wallpaper preview — default: untouched),
  `.local/bin/kox` (doctor/health gains stale-preview row via §4.1 #10).
- **Risk:** medium — highest in v2. Failure shapes: partial preview stuck
  on crash (mitigated §3.4), commit-path regression from the tier split
  (mitigated by byte-equal commit fixture test), SIGUSR2/SIGHUP storms on
  key-repeat (debounce).
- **Rollback:** revert tier commits; coverflow returns to v1
  apply-on-Enter with exit-code contract intact. Snapshot artifacts in
  `$XDG_RUNTIME_DIR` vanish at reboot; delete manually if needed.
- **Verification:** §3.6 suite (scripted tour + `cmp` byte-equality on
  Esc-revert; Enter-commit fixture equals v1 output; kill-wrapper drill;
  `--restore` wallpaper-skip re-verified); manual browse both pickers
  (theme + wallpaper unaffected); `kox theme <name>` direct-apply path
  unchanged (bypasses preview entirely).
- **Branch:** `main` first. `arch-port` merge must re-run the §3.6 suite
  (Plymouth assets untouched). No reboot.

### Phase 4 — What-changed summary (§4.2)
- **Files:** `.local/bin/kox` (`cmd_update` captures OLD_HEAD + appearance
  snapshot; prints four blocks). No new files.
- **Risk:** low (pure reads after deploy; failure of any block prints
  "unavailable", never blocks update).
- **Rollback:** revert; update flow returns to v1 tail.
- **Verification:** `bash -n`; one real `kox update` on Artix dev box with
  a known one-file change → summary names exactly that file; up-to-date
  tree → "already current" path; appearance block shows preserved values
  equal to pre-update snapshot.
- **Branch:** `main` → merge forward.

### Phase 5 — Journal + `kox rollback` (§4.3)
- **Files:** `.local/bin/kox` (journal write in `cmd_update`; new
  `cmd_rollback` + health pre/post hooks). `CHEATSHEET.md` rollback row.
- **Risk:** medium (checkout/deploy under a live session; wrong-target
  guard quality is the whole design — refusal rules §4.3).
- **Rollback of the rollback feature:** revert commits; journal file is
  inert (one small file under `~/.local/state`, manually deletable);
  manual backup-restore path (ARCHITECTURE §9) remains available throughout.
- **Verification:** drill on dev box: make a visible one-commit change →
  update → rollback → health green + appearance preserved + detached-HEAD
  notice correct → next `kox update` returns to branch cleanly; refusal
  drills (dirty tree, corrupt journal fixture, non-ancestor fixture).
  Both machines before declaring done (SATA Arch drill included).
- **Branch:** `main` first; rollback on `arch-port` drills Plymouth-untouched
  assertion. No reboot.

### Phase 6 — Installer `--dry-run` + post-install report (§5) — shared, then arch-only tail
- **Files (shared):** `install.sh` (arg parse, diff walker separate from
  `deploy_tree`, per-helper dry branches, §5.2 report wiring to the §4.1
  runner where an installer-context equivalent exists).
- **Files (`arch-port` only):** Plymouth consistency line in the health
  report (theme dir present on `arch-port`, absent-stream on `main`).
- **Risk:** medium — a missed mutation site silently breaks the dry-run
  guarantee; mitigated only by the §5.1 sandbox manifest test, which is a
  hard gate, not a suggestion. `deploy_tree` untouched-rename invariant is
  the review focus. **REQUIRES HUMAN APPROVAL** for any `deploy_tree` body
  edit; the proposal needs none.
- **Rollback:** revert commits; real install path byte-identical to v1 when
  `--dry-run` absent (assert via `bash -n` + sandbox redeploy suite).
- **Verification:** §8 sandbox suite + dry-run manifest-identical test
  (populated fixture HOME, symlinked-config fixture, fresh-empty fixture);
  real `--dry-run` on both machines diffed by eye against a subsequent real
  install's actions; `KOX_ASSUME_DEFAULTS=1` path re-verified.
- **Branch:** shared parts `main` first → merge forward. Plymouth tail is
  `arch-port`-only by definition. **Reboot-required verification (marked):**
  Plymouth splash + first-boot service starts + TTY1 autologin can only be
  proven by rebooting the Arch machine; everything else in Phase 6 verifies
  live.

### Phase summary

| Phase | Lands on | Revertible by | Reboot to verify? |
| --- | --- | --- | --- |
| 0 Docs/contracts | `main` → `arch-port` | revert | No |
| 1 Motion | `main` → `arch-port` | revert + redeploy | No |
| 2 Health checks | `main` → `arch-port` | revert | No |
| 3 Live preview | `main` → `arch-port` | revert (snapshot self-cleans) | No |
| 4 What-changed | `main` → `arch-port` | revert | No |
| 5 Rollback | `main` → `arch-port` | revert (manual §9 path survives) | No |
| 6 Installer (+Plymouth tail) | shared: `main` → `arch-port`; tail: `arch-port` only | revert | **Phase 6 tail only: Yes (marked)** |

---

## 8. OPEN QUESTIONS FOR THE HUMAN

Nothing in §2–§7 should be implemented until these are answered. Each names
the conflict/ambiguity and the default this blueprint assumed.

- **OQ1 — Core motion values.** Fixed: keep v1's 250 ms / 200 ms cores and
  only unify the edges (§2.2)? Or retune cores now (new numbers would
  invalidate `verify_animations` expectations and baked muscle memory)?
  *Assumed: keep.*
- **OQ2 — Motion source of truth.** Approve Option A (token file +
  generator hosted in `kox-scale`, **REQUIRES HUMAN APPROVAL**, §2.3),
  Option B (contract + checker only), or A-with-new-`kox-motion`-script?
  This decides Phase 1b's shape and a possible new autostart line.
- **OQ3 — Preview scope.** Accent-tier only (default proposal, §3.2), or
  include wallpaper live-swap per browse (hyprpaper restart flicker +
  0.3 s sleep per step)? Include GTK legs in preview? *Assumed: neither.*
- **OQ4 — Snapshot location.** `$XDG_RUNTIME_DIR` (§3.4(i), assumed) vs
  persistent `~/.config/kox/pickers/.preview` (§3.4(ii), new live-only
  state — **REQUIRES HUMAN APPROVAL** either way as a new contract entry).
- **OQ5 — Binds baseline.** Health check 4 asserts > 0 and prints the 118
  baseline informationally. Should a future bind-count *drop* ever FAIL
  the check, or is >0 the permanent contract? *Assumed: >0 only.*
- **OQ6 — Lock probe in health checks.** Row 17 is file-presence only by
  default because `KOX_LOCK_DRY` maps a visible test window. Acceptable, or
  should `kox doctor` offer an explicit `--probe-lock` that runs it?
  *Assumed: presence-only; probe opt-in undecided.*
- **OQ7 — Update exit status on health FAIL.** Advisory (v1 semantics,
  assumed — update exits 0, doctor exits 1) or should `kox update` exit
  non-zero when deployed state fails health? Affects scripting/cron users.
- **OQ8 — Journal retention.** Single-generation `last-update` (§4.3,
  assumed) vs bounded history (e.g. last 5)? Rollback depth = journal
  depth. Also confirm `~/.local/state/kox/` as the home: new state
  (**REQUIRES HUMAN APPROVAL**).
- **OQ9 — Rollback package stance.** Confirm packages are never downgraded
  by `kox rollback` (stated honestly in output, §4.3), accepting that a
  package-caused breakage needs manual pacman restoration.
- **OQ10 — RAM budget enforcement.** Which machine(s) gate v2 sign-off
  (§1.1 method) — both daily drivers, or Artix-only with Arch spot-checked?
  The brief's "≤ 900 MB" vs measured Arch ~1.0–1.4 GB under load needs a
  human ruling on idle-vs-load wording before any phase claims compliance.
- **OQ11 — Dry-run authority.** Should `install.sh --dry-run` refuse to run
  as root / with `KOX_ASSUME_DEFAULTS=1` combined, or accept and print?
  (Real path forbids root; dry-run printing sudo commands still implies
  an applicable target user.) *Assumed: same non-root rule, flag composable.*
- **OQ12 — Conflict check (R8): preview vs. `kox-bar` render.** §3.5 notes
  a mid-preview bar render would bake a candidate accent. Picker focus
  makes this near-impossible in practice, but the restore-consistency
  check is the only guard. Accept the guard, or must preview *block*
  concurrent picker launches (flock in `kox-theme`)? Blocking is stronger
  and touches the picker launch path shared by wallpaper/cursor/bar.

---

*End of blueprint. Design only — no phase above is implemented, deployed,
committed, or pushed by this session.*
