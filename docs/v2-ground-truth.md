# K.OX v2 — Ground Truth (Step 0, re-derived from source)

**Status:** Step 0 evidence, updated for Phase 0 (contracts + ownership +
check-runner skeleton; no implementations). Phase 0 completes with its
docs commit; Phase 1 requires explicit human go-ahead (see
`docs/v2-phase-plan.md`).
**Method:** every value below was re-derived from the working tree at
`main` HEAD `9bf6ae5` ("Style: shift full bar widgets right for consistent
insets"), this machine (`ved`, Artix/OpenRC). Numbers quoted in the handoff
prompt or blueprint were used only as search hints, never copied.
**Phase 0 update (§11):** the human ruled on B-1 and Q1–Q7 before Phase 0
work began; rulings are recorded there and applied throughout the plan.
**Authority overlay:** `docs/v2-blueprint.md` (966 lines, read in full) +
the D1–D12 approval overlay. Where blueprint, prompt, and repo disagree,
this file records the disagreement instead of resolving it silently.

---

## 0. Environment and git state (verified)

| Fact | Evidence |
| --- | --- |
| HEAD `main` | `9bf6ae5` — "Style: shift full bar widgets right for consistent insets" (bar-styles/full only) |
| Blueprint commit | `cd30757` "Docs: K.OX v2 architecture blueprint" is an ancestor of HEAD |
| Branches | `main` == `origin/main`, `arch-port` == `origin/arch-port` (rev-list 0/0 both ways) |
| Ancestry | `git merge-base --is-ancestor main arch-port` → **true**: `main` is a strict ancestor of `arch-port`; arch-port is 38 commits ahead |
| Working tree | **DIRTY — 5 pre-existing unstaged modifications**, nothing staged, nothing untracked (see §9) |
| Prompt's "dirty/staged" characterization | **Stale.** At design time (blueprint session) the same class of work was *staged*; today `git diff --cached --name-only` is empty and the 5 files are unstaged. The restriction (never touch them) is unchanged; the mechanism (explicit-path staging only) is unaffected. |
| No AGENTS.md / CONTRIBUTING | `glob` found neither. Conventions are ARCHITECTURE.md + in-file comments. |
| Test surface | Pre-Phase-0: `tests/` contained only `visual-test.sh` (eyeball launcher). Phase 0 adds the `tests/check.sh` skeleton (Q5; real rows land Phase 2) |

## 1. Actual v1 motion values (re-derived)

### 1.1 Hyprland — `.config/hypr/looknfeel.lua` (lines 51–82)

| Item | Actual value |
| --- | --- |
| Curve `koxOutExpo` | bezier points `{ {0.16, 1.0}, {0.3, 1.0} }` |
| Curve `koxOutCubic` | bezier points `{ {0.05, 0.9}, {0.1, 1.0} }` |
| Leaves `windows`, `windowsIn`, `windowsOut`, `workspaces` | `speed = 2.5`, `bezier = "koxOutCubic"`, `style = "slide"` |
| Leaf `layers` | `speed = 2`, `bezier = "koxOutExpo"`, `style = "fade"` |
| Layer rule `fuzzel` | `animation = "fade"` |
| Layer rule `notifications` | `animation = "slide right"` |
| File comment | "Speeds are in 100 ms units" → 2.5 = 250 ms, 2 = 200 ms **by the file's own convention** |

### 1.2 Runtime check — `.local/bin/kox`

- `KOX_ANIM_SPEED="2.5"`, `KOX_LAYER_SPEED="2"` (lines 481–482).
- `animation_speed()` parses `hyprctl animations` output (`name:`/`speed:` awk).
- `verify_animations()` (line 504): greps deployed `looknfeel.lua` for
  `animation = "slide right"`, skips when no `HYPRLAND_INSTANCE_SIGNATURE`,
  reloads once if stale, prints `hyprctl configerrors`.
- **Live probe this session:** `hyprctl animations` output did not match the
  parser's expected shape (zero leaves printed), while `hyprctl configerrors`
  was empty and `hyprctl binds -j | jq length` returned **118**.
  *UNVERIFIED:* whether the empty animations parse is a live-session quirk
  or a format drift — Phase 2 must handle "unparseable" as its own row state
  (SKIP-with-reason), never as PASS.

### 1.3 CSS / panel / QML / OSD (all re-derived)

| Surface | Actual values (source) |
| --- | --- |
| Waybar workspace buttons (`.config/waybar/style.css:62-63`, all 5 bar templates) | `transition: all 0.2s, background-color 0.25s cubic-bezier(0.05, 0.9, 0.1, 1.0)` — the bezier **is** `koxOutCubic`; the `all` leg has no curve (CSS default `ease`) |
| Waybar pills hover (`style.css:137,182`; ×2 per template ×5) | `transition: background-color 0.15s ease` — 150 ms, CSS `ease` keyword |
| Waybar recording pulse (`style.css:244`; ×1 per template ×5) | `@keyframes kox-recording-pulse`, `animation: … 1s ease-in-out infinite alternate` |
| Bar templates | `.config/waybar/style.css` + `bar-styles/{minimal,dense,floating,accent-line,full}/style.template.css` = **6 surfaces** (prompt/blueprint say ×4 — stale, see §7 D-03). All six import `theme-scale.css` + `theme-accent.css` (lines 1–2). All six carry the identical hover/pulse declarations above. |
| `kox-panel` (`.local/bin/kox-panel:165,825-827`) | `PANEL_TRANSITION_MS = 200`; CSS `.panel` transition `margin-top 200ms cubic-bezier(0.16, 1.0, 0.3, 1.0), opacity 200ms cubic-bezier(0.16, 1.0, 0.3, 1.0)` — bezier **is** `koxOutExpo`. Used for open animation, close finish timeout, and refresh deferral. |
| `kox-panel` CSS load order (`load_css()`, lines 1047–1075) | built-in `DEFAULT_CSS` (with `%%ACCENT%%` substituted from `theme-accent.css` at load) → `~/.config/kox-panel/style.css` (user overlay, **not in repo**) → `~/.config/kox-panel/scale.css` (generated by kox-scale). Each load installs a *new* CssProvider at increasing priority; references kept alive in `_CSS_PROVIDERS`. SIGHUP → `_reload_css()` (daemon only; standalone panel has no SIGHUP handler). |
| Coverflow (`.config/kox-pickers/kox-coverflow.qml:31-32`) | `animDur: 200`, `animEase: Easing.OutCubic`; drives `highlightMoveDuration`, card/dot `Behavior` scale+opacity (7 sites). Quit-grace timer 150 ms (line 186), slideshow step 1600 ms (192), test-tour step 700 ms (214). |
| Lockscreen (`.config/quickshell/lock.qml`) | Veil 200 ms `OutCubic` (149–150); engage timer 220 ms (163); entrance: clock 260 / settle-scale 320 (from 0.97) / date 220 after 90 pause / pill 220 after 170 pause (183–191); exit: pill 90 / date 110 / clock 150 / scale 150→0.985 (201–204); fail flash 60 up + 460 down (219–220), shake 5×45 `OutQuad` (224–228); veil-close 90 (279); focus retries 120/420 (285–286); clock tick 1000 (324); pill color/border `ColorAnimation` 160 (381–382); focus ring 180 (393); status 140 (454). **All literals; no shared constants.** |
| `kox-osd` (`.local/bin/kox-osd:43-45`) | `HIDE_MS = 1600`, `FRAC_TAU_MS = 50.0`, `OP_TAU_MS = 70.0`; per-frame exponential chase `1-pow(e, -dt/tau)` (278–279); tick removes itself at rest. |

**Tier truth (D1):** v1 has exactly three duration tiers in active CSS/Lua —
micro 150 (Waybar hover only), fast 200, base 250 — plus the lockscreen's
choreography literals (90–460) and larger interaction timers (700/1000/1600)
that are not motion tiers. D1's "150 ms becomes a sanctioned micro tier"
matches reality; the blueprint's §2.2 proposal to re-curve it to OutCubic is
**overridden by D1 + hard rule 4 (no retuning)** — see §7 D-01.

## 2. Actual config formats per consumer

| Consumer | Format (actual) | Motion-relevant truth |
| --- | --- | --- |
| Hyprland | Lua (`hl.curve`/`hl.animation`/`hl.layer_rule`), entrypoint `hyprland.lua` requires modules with `pcall` | No `@import`/token mechanism exists; `looknfeel.lua` already reads `theme-border` via `io.open` with `pcall` + fallback (lines 11–22) — the established house pattern for runtime/external values |
| Waybar | JSONC (`config.jsonc`) + CSS with `@import url("theme-*.css")` at lines 1–2 of every stylesheet | `@import` chain is the live mechanism; GTK CSS (Waybar uses GTK3) has **no custom properties** — `var()` is unsupported; transitions must be emitted as literal declarations in a generated file imported last |
| `kox-panel` | GTK3 CssProvider concatenation (see §1.3 load order) | `load_css()` concatenates strings; a generated motion file slots in exactly like `scale.css` today. GTK3 CSS also lacks `var()`. |
| Mako | INI-ish flat `key=value` (`.config/mako/config`, 16 lines) | **No duration/animation keys exist** (`default-timeout=3000` is display time, not motion). Inherits Hyprland `layers` via the `notifications` layer rule. D2's "no Mako artifact" is the only honest option. |
| Fuzzel | INI with `[main]`/`[colors]`/`[border]` (`.config/fuzzel/fuzzel.ini`) | **No animation keys.** `layer=overlay`, inherits Hyprland `layers` via the `fuzzel` layer rule. Same conclusion. |
| Kitty | `kitty.conf` key-value; managed theme block `# BEGIN KOX theme … # END KOX theme` rewritten by `kox-theme` | Backend marker-block pattern already proven in-repo (the blueprint's preferred `looknfeel.lua` form) |
| Lockscreen / coverflow | QML (QtQuick), Quickshell | Lockscreen already reads accent at runtime via `FileView` on `theme-accent.css` with `watchChanges` (lines 53–59) — precedent for a QML token file read, if desired |
| hyprpaper | hyprpaper 0.8.5 schema (`wallpaper { monitor = *; path; fit_mode }`) | Restart-based apply (kill + sleep 0.3 + relaunch) in `kox-wallpaper` |

## 3. Bind count — actual sources (D5)

| Source | Value | Note |
| --- | --- | --- |
| Live runtime | `hyprctl binds -j \| jq length` → **118** | This session, live session present |
| `bindings.lua` statement-initial `safe_bind(` calls | 91 | Includes the 3 workspace-loop sites |
| Derived max | 91 − 3 loop sites + 30 (3 binds × workspaces 1–10) = **118** | Matches live count exactly → every `safe_bind` currently succeeds, including the `hl.dsp.window.cycle_next` and `hl.dsp.group` guarded blocks and the `send_key_state` clipboard block (all present in this build) |
| ARCHITECTURE.md | "Baseline bind count \| 118" + §8 `hyprctl binds -j \| jq length  # baseline 118` | Documentation only; **no manifest exists** (see §6) |
| `KOX_BINDINGS_REGISTERED` | incremented per successful `safe_bind` (bindings.lua:28-33); rescue bind in `hyprland.lua` removed only if all modules load **and** count > 0 | The >0 floor D5 mandates is exactly this existing contract |

D5 implementation truth: expected count must come from a deployed manifest.
**No such manifest exists anywhere in the repo today** (grep: zero hits for
`manifest` in `install.sh`; no deploy-time list file is written). The
manifest's path, format, and writer are therefore new design surface (§7
D-07, §8 Q2) — the only writer candidates that do not violate
no-second-owner are `install.sh` (deploy) per D5's own words.

## 4. Actual component owners (re-derived from code, highlights)

Full table is blueprint §6.1; deltas vs blueprint/prompt found this session:

| Component | Actual owner truth |
| --- | --- |
| `kox-scale` | Owns generated `theme-scale.css`, panel `scale.css`, waybar `"height"`, kitty `font_size`, fuzzel `:size=`, mako font, GTK text-scaling-factor. One-shot, `write_if_changed()` (cmp-gated atomic `mv`), boot self-heal via `autostart.lua` (`KOX_SCALE_BOOT=1 kox-scale apply`), verdict to `$XDG_RUNTIME_DIR/kox-scale-boot.log`. Already the token-generator host in everything but name. |
| `kox-theme` | Owns the 7-step cascade (`apply_spec()`): 1 accent CSS + SIGUSR2, 2 fuzzel colors, 3 mako border + `makoctl reload`, 4 kitty managed block + live `kitty @ set-colors`, 5 wallpaper via `kox-wallpaper --set` (skipped under `--restore`), 6 `theme-border` + `hyprctl eval`, 7 GTK gsettings + `settings.ini`. Writes `pickers/theme`, clears `pickers/accent`. `--restore` = 6 steps by design. |
| `kox` (accent path) | **Dual writer (pre-existing exception):** `cmd_theme` accent-only path writes `pickers/accent` + copies palette CSS to `theme-accent.css` + SIGUSR2 (kox:701,685ff). ARCHITECTURE §6 documents `accent` owner as "`kox` / `kox-theme`". Blueprint §6.2 restates this as `kox-theme` only — **stale**; the exception must be carried into v2 docs unchanged, not "fixed" without approval (see §7 D-08). |
| `kox-bar` | Full ownership of rendered `config.jsonc` + `style.css`; token pass `__BAR_HEIGHT__/__FONT_SIZE__/__ACCENT__/__SCALE__` (single substitution; unsubstituted token = hard fail; temp files in target dir + `mv -f` before SIGUSR2). `read_accent()` parses `theme-accent.css` today → the D12 "committed accent only" contract is a one-line semantic change (read committed state, not the live file) — but the exact committed-accent source needs a decision (§8 Q4). |
| `install.sh` | Enumerates **5** bar styles in preflight (`minimal dense floating accent-line full`, line 589). Deploys `.config`, `.local`, `themes/`→`~/.local/share/kox/themes`, `bar-styles/`→`~/.local/share/kox/bar-styles` via `deploy_tree`; preserves `defaults.lua` + `hypridle.conf` via explicit pre-copy/`mv` restore; seeds `ui-scale=10` and `pickers/bar=minimal` only-if-missing; backs up to `~/.config-backup-<epoch>`. |
| `kox-lock` | `flock -n` on `$XDG_RUNTIME_DIR/kox-lock.lock` (fd held for lock lifetime); primary Quickshell `lock.qml`, `hyprlock` fallback on any failure. **Precedent for D12's picker flock idiom.** |
| `kox-coverflow` wrapper | env-in (`KOX_CF_JSON/OUT/TITLE/INITIAL`, optional `KOX_CF_COLORFILTER/ACCENT/TEST*`), `/tmp/kox-cf-$$-$RANDOM.out` result out; exit 0 select / 2 cancel / 1 Quickshell-missing-or-failed. QML writes result via detached `sh -c printf` then 150 ms quit timer. |
| `kox-panel` daemon | Unix socket `$XDG_RUNTIME_DIR/kox-panel.sock`; SIGHUP→`_reload_css()` (daemon path only, lines 2979–2995); standalone one-shot panel has no SIGHUP handler. Accent text color comes from `theme-accent.css` parsed per `load_css()`. |

## 5. Actual state paths (live-only, re-derived)

| Path | Owner | Notes |
| --- | --- | --- |
| `~/.config/kox/ui-scale` | kox-scale | Live machine: `10` |
| `~/.config/kox/pickers/{theme,theme-border,wallpaper,cursor,bar}` | respective pickers | Live `bar` = `floating` (differs from repo seed `minimal` — by design, live state wins) |
| `~/.config/kox/pickers/accent` | kox **and** kox-theme (see §4) | Absent on this machine (theme path active) |
| `~/.config/waybar/theme-{accent,scale}.css`, `~/.config/kox-panel/scale.css` | kox-theme / kox-scale | Generated; committed copies exist in repo as shipped defaults |
| `~/.config/kitty/kitty.conf` (managed block + `font_size`) | kox-theme / kox-scale split | Live kitty socket `unix:@kox-kitty` |
| `~/.config/gtk-{3,4}.0/settings.ini` | kox-theme | + gsettings live values |
| `$XDG_RUNTIME_DIR/kox-bt-state.json` | kox-bt-watcher | Waybar signal 8 |
| `/tmp/kox-waybar.log`, `/tmp/kox-waybar.lock`, `/tmp/kox-mako.log` | autostart wrappers | **Hardcoded `/tmp`** (not XDG_RUNTIME_DIR) — sandbox tests must account for this (see §7 D-11) |
| `$XDG_RUNTIME_DIR/kox-scale-boot.log` | kox-scale | Per-boot verdict |
| `$XDG_RUNTIME_DIR/kox-record.pid` | kox-record | Drives Waybar recording indicator |
| `/tmp/kox-cf-*.out`, `/tmp/kox-kitty-colors.*` | coverflow / kox-theme | Transient IPC/temp |
| **Do not exist yet** (grep-verified absence): `~/.local/state/kox/rollback.json`, `~/.local/state/kox/preview.json`, `$XDG_RUNTIME_DIR/kox/preview/`, `$XDG_RUNTIME_DIR/kox/picker.lock`, any deploy manifest | — | All are new v2 surface per D4/D8/D12/D5; owners per overlay (X4 rows) |

Repo `.gitignore` contains `state/` (line 6) — a bare `state/` path pattern.
It does not cover `~/.local/state` (outside repo) and must not be relied on
for in-repo fixture dirs without checking (see §7 D-10).

## 6. Branch truth

| Fact | Evidence |
| --- | --- |
| `main` is ancestor of `arch-port` | `merge-base --is-ancestor` → true; 0 behind / 38 ahead |
| `main..arch-port` diff (7 files) | `install.sh` (+204), `cachy-powermenu` (29 changed), `plymouth/themes/kox/{kox.plymouth,kox.script,kox-bar.png,kox-x.png}`, `scripts/remove-plymouth.sh` |
| Plymouth on `main` | **absent** (ls-tree empty) — arch-port-only, as designed |
| Merge-forward risk | `install.sh` diverges by 204 lines on arch-port. Every shared `install.sh` phase (Phase 6 dry-run walker is the big one) will touch the same file on both branches. Merge-forward conflicts are **expected**, not exceptional; Phase 6 must be planned as two-sided work, and "merge forward" is a manual resolution step, never a blind merge. |
| `cachy-powermenu` | arch-port carries the systemd variant; any shared touch to that file needs the same care (no v2 phase currently plans to touch it) |

## 7. Discrepancies — prompt/blueprint vs repo (decisions needed)

Severity: **BLOCKER** = phase cannot proceed as written; **DECIDE** = needs a
human ruling recorded before that phase; **NOTE** = carried-forward
correction, no ruling needed.

| # | Sev | Discrepancy | Evidence | Effect |
| --- | --- | --- | --- | --- |
| D-01 | DECIDE | Blueprint Phase 1a proposes re-curving Waybar hover 150 ms `ease` → OutCubic bezier. D1 + hard rule 4 ("preserve v1 feel exactly, no retuning") forbid it: 150 ms `ease` is now a **sanctioned micro tier**. | §1.3; overlay D1 | Phase 1a shrinks to checker+tokenization with **zero value changes**. Blueprint §2.2's `motion.interact` row and Phase 1 text are superseded by D1. Confirm this reading. |
| D-02 | DECIDE | D1: "Lockscreen literals map to existing tiers." But lockscreen uses 90/110/120/140/160/170/180/220/260/320/420/460 — none are 150/200/250 except veil 200. Mapping them **to tiers changes values** (retuning, forbidden); mapping them **as named exceptions** contradicts "map to tiers". | §1.3 lockscreen inventory | Phase 1 must either (a) name each lockscreen literal as its own token (values preserved, tiers untouched), or (b) register lockscreen choreography as a sanctioned-exception family in the token file (X3 registry). (b) is cleaner and consistent with the shake precedent. Needs ruling: which lockscreen values, if any, are tier-mapped vs exception-registered? |
| D-03 | NOTE | Bar-style count is **5** (`full` added in `541eb16`), not 4. Blueprint §2.5/§6 and ARCHITECTURE §5.4 say "minimal/dense/floating/accent-line". `install.sh:589` and `ls bar-styles/` agree on 5. | §1.3, §4 | Every "×4 templates" statement becomes ×5 (+ shipped `.config/waybar/style.css` = 6 surfaces). Phase 1/2 greps and Phase 6 preflight must enumerate from the tree, never a hardcoded list. |
| D-04 | DECIDE | D2: "Generated artifacts are committed" + regen check `git diff --exit-code`. But the natural artifact targets are **live-only generated files** (`theme-scale.css` pattern: repo copies are shipped *defaults*, live values regenerated at runtime by kox-scale from `ui-scale`). A committed artifact that is also runtime-regenerated from live state will **always diff** unless the regen check regenerates into a sandbox HOME. | `theme-scale.css`/`scale.css` today: committed defaults exist *and* kox-scale rewrites them live | Regen check needs a defined sandbox protocol (temp HOME + token file copy → generate → diff against committed artifacts). Also: which artifacts are committed-vs-live-only must be decided per consumer (§8 Q1). |
| D-05 | DECIDE | D2 artifacts for QML consumers (coverflow `animDur`, lockscreen literals-to-be-named): QML cannot consume CSS/Lua artifacts. Options: (a) literals kept in QML, contract-grep verifies equality with token file (blueprint §2.3's proposal); (b) QML `FileView` runtime read (lockscreen already does this for accent). (a) makes "generator emits whatever format each consumer reads" partially false for QML. | §1.3, §2 | Phase 1 design must pick per QML file. (a) is lower-risk (no runtime file-watch on the lock path — a lockscreen that depends on a readable token file at unlock time is a safety question). Recommend (a) + greps; needs ruling because D2's wording implies (b)-style emission. |
| D-06 | DECIDE | D6 lock probe: `KOX_LOCK_DRY=1` does **not** give a config-load-only probe. `lock.qml` in dry mode maps a real `Window` (720p, `WindowStaysOnTopHint`, `FramelessWindowHint`) and its `Component` runs `enterFx` + focus timers. There is no headless/offscreen validation mode in the file today. With a timeout-kill wrapper the window *does* appear briefly on screen. D6: "leave no surface on screen… If you cannot guarantee no-grab, downgrade it to opt-in and report." | `lock.qml` lines 285–286, 477–493; dry-run window visible unless… `visible: root.dryRun` | **Finding: no-grab/no-surface cannot be guaranteed with the existing dry-run path.** Per D6's own escape hatch, the probe must default to **opt-in only** (`--lock-probe` explicit), presence+executability everywhere else. No code written yet; ruling requested (§8 Q3). |
| D-07 | BLOCKER (Phase 2/5/6) | D5 manifest: no deploy manifest exists; path, format, schema, and the *expected-count derivation* (from manifest? from `bindings.lua` parse? from `hyprctl binds` at deploy time?) are all unspecified. D5 says "written by deploy, never by doctor" and "expected count comes from the deployed manifest" — but deploy (`install.sh`) currently writes no manifest and the checker (doctor, in `kox`) must read one that a *different* machine/user may not have (fresh install pre-first-deploy). | §3, §5 | Phase 2 cannot implement check #4 beyond `>0` until: path (proposal: `~/.local/state/kox/manifest` alongside rollback.json — **new owner question**: install.sh writes, kox reads; X4 must gain a row), format (proposal: `key=value` lines to stay dependency-free in bash), derivation (proposal: count `safe_bind` executions is impossible statically due to guards/loops — deploy-time `hyprctl binds -j \| jq length` is the only exact source, but deploy may run with **no session** (fresh install, `reload_hyprland_if_running` already handles that case) → manifest must support `binds=unknown` and checker must SKIP-with-reason, not WARN, in that case). Needs a recorded decision (§8 Q2). |
| D-08 | NOTE | `pickers/accent` has **two writers** (`kox` cmd_theme + `kox-theme` rm/write paths) — pre-existing, documented in ARCHITECTURE §6. Blueprint §6.2 says `kox-theme` only (stale). X4/no-second-owner must carry this as a documented pre-existing exception; v2 must not add a third writer. | §4 | Docs correction in Phase 0; no behavior change. |
| D-09 | DECIDE | "Check runner" (overlay §5: "run the check runner + contract greps + regen check" after every phase) **does not exist**. Only `tests/visual-test.sh`, which is an eyeball launcher (opens kitty/fuzzel — a live-session surface, unusable in sandbox/CI-style runs). | §0 | Phase 0/1 must define the runner: name, location (proposal: `tests/check.sh`, repo-side only, never deployed — `.local/` deploy would ship it if placed under `.local/bin`), contents (`bash -n` sweep, contract greps, regen check, sandbox manifest test per X1). Needs ruling on location/name (§8 Q5). |
| D-10 | NOTE | `.gitignore` has bare `state/` — matches any `state/` dir at any depth. Sandbox fixtures under `tests/` must use a name that is either ignored-on-purpose or cleaned up; a fixture named e.g. `tests/state/` would be silently gitignored (good) but invisible to `git status` proof (bad for §7.4 confirmations). Prefer `/tmp`-based fixtures (overlay §2.3 sanctions `XDG_*` overrides) + explicit cleanup. | §5 | Test-hygiene rule for Phases 1–6. |
| D-11 | NOTE | Several runtime paths are **hardcoded `/tmp/...`** (waybar/mako logs + lock, coverflow out, kitty colors temp) and **do not honor `XDG_RUNTIME_DIR`**. Sandbox isolation via XDG overrides is therefore partial: the dry-run manifest-identical test (Phase 6) must run with a private `TMPDIR` *and* accept that `/tmp/kox-*.lock` handles may collide with the live session's. Dry-run (read-only walker) must not open those locks at all. | §5 | Phase 6 test design constraint; noted, not a blocker. |
| D-12 | DECIDE | Blueprint Phase 5 verification ("update → rollback drill on the dev box") vs overlay §1 NOT APPROVED: "`kox rollback` or a live theme commit on the real machine" and "anything that kills the running session". A real rollback drill **deploys** (rewrites `~/.config`, reloads Hyprland). It cannot run in Phase 5 as blueprinted without violating the envelope. | Overlay §1 vs blueprint Phase 5 | Phase 5 verification must be re-scoped to sandbox-only (fixture HOME + fixture git repo) unless the human grants a drill exception. Sandbox drill can still prove: journal write, refusal rules, checkout-to-scratch + `git archive` preflight, swap semantics. It cannot prove live-session deploy. Needs ruling (§8 Q6). Same applies to blueprint Phase 3's "manual browse" verification — sandbox QML tour (`KOX_CF_TESTDIR`) covers logic; live eyeball is the human's, reported UNVERIFIED-by-agent. |
| D-13 | NOTE | Blueprint §2.5/Hyprland row + D2 imply a generated Lua artifact. `looknfeel.lua` is a *deployed config file* edited by deploy (atomic rename). If kox-scale generates a Lua include at runtime, deploy overwrites it and boot `kox-scale apply` must regenerate before Hyprland reads it — but `autostart.lua` runs *after* Hyprland has already parsed `looknfeel.lua` for the session. **A runtime-generated Lua include can never affect the already-loaded session; it only matters across reload+boot ordering.** The marker-block-inside-`looknfeel.lua` form has the same reload semantics issue, milder (file is correct on disk; next reload picks it up). | `autostart.lua` order; `hyprland.lua` module load | Phase 1 must state this honestly: Hyprland consumes tokens **at deploy/reload time** (committed artifact + deploy), not at `kox-scale apply` time. kox-scale generation for Hyprland is therefore a *repo-side/check-time* act, distinct from its runtime legs. This is the sharpest D2 tension; §8 Q1 frames the options. No ruling needed if the human accepts "Hyprland artifact is deploy-time only" — but it must be recorded. |
| D-14 | NOTE | Live `~/.config/waybar/style.css` on this machine is the **rendered `floating`** style (live state `bar=floating`), while the repo's `.config/waybar/style.css` is the shipped default. Repo-vs-live diffs in that file are expected (ARCHITECTURE §7 "live differences") and must not be "synced" as fixes. Phase 1 edits to bar CSS go to **templates + shipped default**, verified via `kox-bar` render in sandbox, never by editing live files. | §5 live state | Standing caution for Phases 1/3. |
| D-15 | NOTE | `hyprctl animations` live parse returned zero leaves this session (§1.2). Either the IPC format differs from the awk parser's assumption in this build, or the call needs instance-signature context the shell lacked. `configerrors` empty + binds 118 prove the session itself is healthy. | §1.2 | Phase 2 check #2 needs a format probe + SKIP-with-reason path. UNVERIFIED which. |

## 8. Questions for the human (blocking Phase 1 design unless noted)

- **Q1 (D-04/D-13) — Artifact commitment model.** For each consumer, is the
  generated artifact (a) committed in-repo and deployed (Hyprland Lua block,
  Waybar `theme-motion.css`, panel `motion.css`), regenerated by kox-scale
  into the *deployed* tree at apply/boot (live-only, not committed), or
  (b) both: committed canonical copy + runtime regeneration? The regen check
  only works cleanly under (a) with a sandbox-HOME protocol. Recommendation:
  **(a) for Hyprland/Waybar/panel CSS** (deploy-time truth; kox-scale regenerates
  the same bytes — idempotent — but the deployed/committed copy is the
  contract), QML literals verified by grep (D-05 option (a)). Ruling needed.
- **Q2 (D-07) — Deploy manifest.** Approve: path `~/.local/state/kox/manifest`
  (owner: `install.sh` writes at deploy end; `kox` doctor/health reads;
  X4 row added), `key=value` format with at minimum `binds=<n>|unknown`,
  `deployed_head=<sha>`, `branch=<name>`, `deployed_at=<epoch>`; derivation =
  `hyprctl binds -j | jq length` when a session is present at deploy,
  else `unknown` (checker SKIPs the count, still FAILs on 0). Alternative:
  derive expected count in the checker by parsing `bindings.lua` (91 sites +
  loop expansion) — brittle under guards, but needs no writer. Ruling needed.
- **Q3 (D-06) — Lock probe downgrade.** Accept the finding (dry-run window
  *does* surface) and downgrade to opt-in `--lock-probe` only, with
  presence+executability as the default row in all contexts? Or invest in a
  new no-surface validation mode in `lock.qml` (QML change + behavior risk
  on the lock path)? Recommendation: **opt-in only**; revisit if a headless
  Quickshell validation mode is ever added upstream.
- **Q4 (D12 detail) — "Committed accent" source for `kox-bar`.** Today
  `read_accent()` reads `theme-accent.css`. Under preview, that file holds
  the *candidate*. Committed-accent sources: (i) `pickers/theme-border`
  (first 6 hex of `rrggbbaa`) — always written by commit legs, absent only
  pre-first-theme; (ii) resolve `pickers/theme` via the `THEMES` table;
  (iii) a new committed-accent state file (new owner surface — avoid).
  Recommendation: **(i) with (ii) fallback**, no new state. Ruling needed.
- **Q5 (D-09) — Check runner.** Approve `tests/check.sh` (repo-only, never
  deployed) as the runner home: `bash -n` sweep over touched scripts,
  contract greps (X3 registry), regen check (Q1 protocol), sandbox
  manifest-identical test (X1, Phase 6+; stub with explicit SKIP until then)?
- **Q6 (D-12) — Rollback/preview live drills.** Confirm Phase 3/5 verification
  is sandbox-only under the current envelope (live drills = human-run,
  reported UNVERIFIED-by-agent), or grant a one-time drill exception for the
  dev box? Recommendation: **sandbox-only**; the envelope as written forbids
  the blueprint's drill text.
- **Q7 (D-01/D-02) — Motion-value freeze confirmation.** Confirm: (a) 150 ms
  `ease` micro tier stays byte-identical (values *and* curve keyword);
  (b) lockscreen choreography values are preserved as named tokens or one
  registered exception family (recommendation: named tokens for the
  phase/duration literals that map 1:1 today — veil 200, pill 160, ring 180,
  status 140, exit 90/110/150 — with shake/flash/pause-stagger as registered
  exceptions). Any value change, however small, needs its own ruling.

## 9. Pre-existing dirty worktree (untouched — evidence)

`git status -sb` at Step 0 (all unstaged, `M` in worktree column; nothing staged):

```
 M .local/bin/kox
 M .local/bin/kox-pickers/kox-cursor
 M ARCHITECTURE.md
 M CHEATSHEET.md
 M README.md
```

Content summary (read via `git diff`, **not** modified): 5 files, +380/−19.

- `kox-cursor` (+371/−12): coverflow cursor picker with stdlib-Python
  Xcursor preview cards (`~/.cache/kox/pickers/cursors/*.png`), `ColorFilter`
  hidden; applies via `hyprctl setcursor` + gsettings.
- `kox` (1 line), `ARCHITECTURE.md`, `CHEATSHEET.md`, `README.md`: cursor
  picker wording ("fuzzel" → "coverflow… (fallback: fuzzel)") + the new
  cursors cache row in the state table.

This is coherent, near-complete user work. **Hard rule 1 forbids touching
it**, and hard rule 2 (one commit per phase) + blueprint Phase 0 (docs
commit to `ARCHITECTURE.md`/`CHEATSHEET.md`) collide with it: Phase 0's
files are exactly two of the dirty five. **Step 0 therefore stops here:**
this document is written but **not committed**, and no phase starts, until
the human disposes of the dirty five (commit them, or explicitly authorize
staging them as their own commit). See §10.

## 10. Phase plan (proposed, awaiting go-ahead) and Step 0 blocks

> Phase numbering: blueprint §7 defines Phases 0–6 (7 phases). The overlay
> says "the blueprint's 7 migration phases" and §5 "execute … in order".
> This plan keeps blueprint numbering; the earlier session summary's
> "Phase 5 = installer" was a miscount and is corrected here.

| Phase | Scope (overlay-adjusted) | Commit shape | Verification (agent-runnable) |
| --- | --- | --- | --- |
| 0 | Docs/contracts: ARCHITECTURE addendum (tiers per D1, ownership incl. D-08 exception, X4 rows), CHEATSHEET rows **only** for commands that land in later phases (blueprint rule: docs must not promise absent features; so Phase 0 CHEATSHEET = none or health-taxonomy note only if Q7/D7 lands early — recommend none) | 1 docs commit, **blocked by §9** until dirty five disposed | Human read-through; `bash -n` unaffected |
| 1 | Motion tokens (D1/D2/X3): token file + kox-scale generator legs + committed artifacts per Q1 ruling; lockscreen named tokens/exceptions per Q7; coverflow literals grep-locked; **zero duration/curve value changes** (D-01) | 1 commit (token file + generator + artifacts + consumer wiring). If Q1 splits deploy-time vs runtime artifacts, still 1 commit — splitting would break revertibility | Sandbox regen (temp HOME) + `git diff --exit-code`; contract greps; `bash -n`; `Hyprland --verify-config` on fixture HOME; lockscreen dry-run is human-only (D-06) → UNVERIFIED-by-agent for visuals |
| 2 | Health runner (X2/D5/D6/D7): one 18-row implementation in `kox` with context policy table (doctor/update/installer/rollback); exit taxonomy 0/1/2/3; binds row per Q2 manifest (SKIP when `unknown`); lock row presence-only (Q3); Plymouth row is Phase 6 tail, **not here** | 1 commit (`.local/bin/kox` only + `tests/check.sh` runner per Q5) | `bash -n`; sandbox doctor against fixture HOME (most rows SKIP/FAIL-by-design on empty fixture — asserted, not eyeballed); live `kox doctor` is **read-only** and permitted? It runs the *deployed* binary, not the new code — new code path verified in sandbox + by inspection only. UNVERIFIED live until human deploys |
| 3 | Live preview (D3/D4/D12): coverflow debounce hook; `kox-theme` tier split (`--preview` legs 1,2,3,4-live,6 + panel SIGHUP; commit = full v1 cascade byte-identical); marker→snapshot→mutate; `$XDG_RUNTIME_DIR/kox/picker.lock` flock; bar committed-accent contract (Q4) | 1 commit | Sandbox: fixture HOME + fake `hyprctl`/`makoctl`/socket stubs on PATH; Esc-revert byte-equality (`cmp`) per leg file; Enter-commit fixture vs v1 `apply_spec` output; kill-wrapper drill; `--restore` wallpaper-skip re-asserted. QML tour via `KOX_CF_TESTDIR` in sandbox if quickshell runs headless there — else UNVERIFIED |
| 4 | What-changed summary (X6): `cmd_update` captures OLD_HEAD + appearance snapshot; git/package/appearance/runtime blocks; package block from pacman.log slice (journal) | 1 commit (`.local/bin/kox`) | Sandbox git fixture (temp repo, two commits) → summary names exactly the changed file; up-to-date path; appearance-preserved block |
| 5 | Rollback (D8/D9): journal write in `cmd_update`; `kox rollback` with swap re-journaling; refusal rules incl. active-preview-marker; package diff stored, guidance printed, never executed | 1 commit (`.local/bin/kox` + CHEATSHEET rollback row — command lands **in this phase**, so the row is allowed) | Sandbox entirely (Q6): fixture repo + fixture HOME; update→rollback→health drill; refusal drills (dirty tree, corrupt journal, non-ancestor, marker-active). **No live deploy drill** |
| 6 | Installer (D11/X1/X5): `--dry-run` with separate read-only walker (deploy_tree rename loop untouched); post-install report wiring; Plymouth doctor row (arch-port only, marked reboot-required) | Shared: 1 commit on `main`, then merge-forward commit(s) on `arch-port` for the Plymouth tail. **Merge-forward will conflict in `install.sh`** — resolution is part of the phase, reported as such | Sandbox manifest-identical test (populated fixture, symlinked-`.config` fixture, empty fixture) in `tests/check.sh` on every run from now on (X1); `install.sh --dry-run` against fixture HOME (zero-write hash+mtime proof). Live `--dry-run` on the real machine is read-only and CAN be human-run; agent runs fixture-only. Reboot-required: Plymouth splash, first-boot services, TTY1 autologin |

RAM gate (D10): measurement script + baseline template land with Phase 2
(the runner that consumes them) or Phase 0 docs — recommend Phase 2,
`tests/ram-baseline/` (script + template with machine/`MemTotal` fields,
all values empty/UNVERIFIED until the human runs it on ved + checkmate).
No numbers are claimed anywhere in v2 until then.

### Step 0 conclusion — STOP, awaiting human

1. **Blocker B-1 (worktree):** the dirty five (§9) block every phase commit
   and Phase 0 outright (same files). Human action needed: commit them
   (recommended — the work is coherent), or authorize a staging commit.
   Until then, `docs/v2-ground-truth.md` exists **uncommitted** (untracked),
   no phase commits are possible without violating hard rule 1/2.
2. **Decisions needed (§8):** Q1 artifact model, Q2 manifest, Q3 lock-probe
   downgrade, Q4 committed-accent source, Q5 check-runner home, Q6 sandbox-only
   drills, Q7 motion freeze scope. Q7's reading (a values-frozen, D1 wins
   over blueprint Phase 1a) is the plan's assumption — flag if wrong.
3. **No implementation has occurred.** Blueprint fully re-read; all Step 0
   evidence is in this file. Nothing was staged, committed, deployed,
   installed, or executed against live state (read-only probes used:
   `git status/diff/log/ls-tree`, `hyprctl binds/configerrors` reads,
   file reads/greps, one `ls`/`cat` of live config).

**Requested go-ahead shape:** (i) dispose of the dirty five, (ii) rule on
Q1–Q7 (or accept the recommendations inline), (iii) confirm Phase 0 may
also include committing this ground-truth file, after which Phase 0 → 6
execute one commit per phase with the §5 status format.

---

## 11. Phase 0 update — rulings applied, dirty-worktree disposition, new findings

### 11.1 Human rulings on Q1–Q7 (received before Phase 0 work began)

| Ruling | Decision | Where recorded |
| --- | --- | --- |
| Q1 artifact model | Committed artifacts, **no runtime regen**; byte-stable (no timestamps/metadata); regen check in `tests/check.sh` | `docs/v2-contracts.md` C2/C3/C4; ownership O-1 |
| Q2 deploy manifest | `~/.local/state/kox/manifest`, `key=value`, deploy-time bind derivation, **UNVERIFIED** (`unknown` + SKIP-with-reason) when no session | contracts C9; ownership O-5 |
| Q3 lock probe | Opt-in only (`--lock-probe`); default presence+executability; `kox doctor` + TTY only; no-grab limitation documented honestly (contract C6 states the dry-run window *does* surface — the D-06 finding stands) | contracts C6 |
| Q4 bar accent | **theme-border primary → theme-table fallback**; committed-only during preview; explicit contract line | contracts C5 (normative text in `kox-bar` lands Phase 3) |
| Q5 check runner | `tests/check.sh` created Phase 0 as repo-only skeleton: context enum, per-context policy table shape, regen/grep stubs, taxonomy exits, runnable without root/network/session | `tests/check.sh`; ownership O-6 |
| Q6 live drills | **All verification sandbox-only.** Blueprint Phase 5's live-drill text and Phase 3's manual-browse verification are superseded (D-12 stands) | `docs/v2-phase-plan.md` Phases 3/5 |
| Q7 motion freeze | 150 ms micro tier byte-identical to v1 (value **and** `ease` keyword); lockscreen shake, recording pulse, OSD chase remain named exceptions with owners; **no tier remapping** (D-01/D-02 resolved in favor of freeze + registry) | contracts C2/C8 |

All seven rulings are reflected in the phase plan
(`docs/v2-phase-plan.md`): Q1→Phases 1–2, Q2→Phases 2/6, Q3→Phase 2,
Q4→Phase 3, Q5→Phases 0–2, Q6→Phases 1–6 verification columns, Q7→Phase 1.

### 11.2 Dirty Worktree Disposition (B-1)

**Ruling:** the dirty worktree stays untouched. The five files below were
modified before this session, are **unstaged**, and remain so. Phase 0
work staged *only* its own five explicit deliverable paths, verified
against this list before committing (pre-commit `git status --porcelain`
is reproduced in the Phase 0 report).

Protected files (never staged, committed, stashed, reset, or edited by
any v2 phase until the human disposes of them):

```
 M .local/bin/kox
 M .local/bin/kox-pickers/kox-cursor
 M ARCHITECTURE.md
 M CHEATSHEET.md
 M README.md
```

Integrity evidence (re-derived at Phase 0 start): combined
`git diff` sha256 of the five files =
`8f391589f83b379c47572c7dade15efa1f1d7aa65fc886901fc732a6f4ae98f9`
(identical to the Step 0 value — the work is byte-unchanged).
Content: a coherent coverflow cursor-picker feature (see §9). Because
`ARCHITECTURE.md` and `CHEATSHEET.md` are inside the protected set,
blueprint Phase 0's originally-planned ARCHITECTURE/CHEATSHEET addendum
was **deferred**, relocated to the new `docs/v2-*.md` files, which are
additive and touch no protected file. When the human commits the five,
the docs addendum can be folded into ARCHITECTURE.md by a later,
separately-approved commit.

### 11.3 New discrepancies / findings during Phase 0

- **P0-1 (DECIDE, Phase 1): token-file format.** Contracts C2 fixes the
  *schema* (`key=value`, dependency-free, bash-native) but not the
  filename or extension. Phase 1 must pick and record both in the file
  header; no repo precedent exists for a `.tokens` file (nearest idioms:
  `theme-*.css` generated files, `ui-scale` single-value state). Not a
  Phase 0 blocker — flagged so Phase 1's human review sees the choice.
- **P0-2 (NOTE): `tests/check.sh` policy table** ships Phase 0 with
  `doctor/update/rollback = enforce`, `installer/dry-run = report`
  placeholders for all 18 rows. These are *shape demonstrations*, not
  decided severities — Phase 2 must fill each cell deliberately. The
  skeleton exits 0 in all contexts by design (ruling Q5: currently
  returns 0 with the skeleton message); the taxonomy wiring (exit 2 on
  bad context) is already live.
- **P0-3 (NOTE):** no Phase 0 deliverable required touching a protected
  file, and no contract definition was found to conflict with the
  blueprint as amended by Q1–Q7. The blueprint's two superseded texts
  (Phase 1a hover re-curve; Phase 5 live drill) are recorded as
  superseded in §7 D-01/D-12 and in the phase plan, not silently dropped.

## 12. Phase 1 Decisions

Phase 1 implemented (single commit): motion tokens, the `kox-scale`
generator, committed generated artifacts, contract greps + regen check
in `tests/check.sh`, and this section. No consumer file was wired to
the artifacts in Phase 1 (see discrepancy P1-3).

**P0-1 resolution — token filename/extension:** `motion.tokens` at the
repo root. Rationale: contract C2 fixes a bash-native, dependency-free
`key=value` schema (one assignment per line, `#` comments) in the same
idiom as `kox-scale`'s own reference tables; no repo precedent for a
`.tokens` file exists (§11.3). Repo-root placement makes the single
source visible and lets the generator resolve it via `KOX_REPO`,
script-relative path, or `$HOME/KOX-OS` (in that order, after the
`KOX_MOTION_TOKENS` override). The token file itself is never deployed
(Q1: no runtime regeneration); only its artifacts deploy.

**Generator host:** a `motion` subcommand inside the existing
`.local/bin/kox-scale` binary (owner `kox-scale` per C2 / ownership
O-1), **not** a new script — so no new deployed binary or autostart
line appears. `kox-scale motion [outdir]` is one-shot and repo-side
only; it never runs from `apply`/boot and touches no live state. It is
the only place unit conversion happens (ms → Hyprland deciseconds,
ms → CSS `s`/`ms`). Emission order is fixed in code; output contains
no timestamps/hostnames/build metadata (byte-stable, verified).

**Repo-format discoveries (consumer truth, §2 extended):**

- GTK3 CSS (Waybar, `kox-panel`) has no custom properties — `var()` is
  unsupported — so motion artifacts emit literal declarations in the
  consumer's own format (Waybar `theme-motion.css` selector rules,
  panel `motion.css` `.panel` rule), exactly like the existing
  `theme-scale.css`/`scale.css` generated files. Artifact value
  formatting matches v1 byte-for-byte where v1 has a spelling
  (`0.15s`, `0.2s`, `0.25s`, `200ms`, `cubic-bezier(0.05, 0.9, 0.1, 1.0)`).
- Hyprland has no token/import mechanism; the generated artifact is a
  Lua return table mirroring `looknfeel.lua`'s curve/speed values
  (`.config/hypr/motion.lua`), ready for a future `require` wiring.
- Mako (INI, no duration keys) and Fuzzel (INI, no animation keys)
  get **no artifact**; both inherit the compositor `layers` animation.
  QML surfaces (coverflow, lockscreen) get no artifact either
  (ownership O-1): their literals are locked to token values by the
  contract greps instead.

**Motion extraction (freeze check — every value re-derived from source
before tokenizing; all matched byte-for-byte):**

| Source (file:line) | Actual v1 value | Token mapping |
| --- | --- | --- |
| `.config/hypr/looknfeel.lua:53-56` | `koxOutExpo` points `{ {0.16, 1.0}, {0.3, 1.0} }` | `curve.outExpo.bezier=0.16,1.0,0.3,1.0` |
| `.config/hypr/looknfeel.lua:57-60` | `koxOutCubic` points `{ {0.05, 0.9}, {0.1, 1.0} }` | `curve.outCubic.bezier=0.05,0.9,0.1,1.0` |
| `.config/hypr/looknfeel.lua:62-70` | windows/windowsIn/windowsOut/workspaces `speed = 2.5` | `duration.base.ms=250` → deciseconds 2.5 (generator only) |
| `.config/hypr/looknfeel.lua:76-82` | layers `speed = 2`, `koxOutExpo` | `duration.fast.ms=200` → deciseconds 2 |
| `.local/bin/kox:481-482` (grep-read only; protected file) | `KOX_ANIM_SPEED="2.5"`, `KOX_LAYER_SPEED="2"` | must equal generator deciseconds of base/fast (grep G5) |
| `.config/waybar/style.css:62-63` + all 5 `bar-styles/*/style.template.css` workspace rules | `transition: all 0.2s, background-color 0.25s cubic-bezier(0.05, 0.9, 0.1, 1.0)` | fast (200, default ease leg) + base (250, `curve.outCubic`) |
| `.config/waybar/style.css:137,182` + templates ×5 (e.g. minimal:138,183; full:145,191) | `transition: background-color 0.15s ease` | `duration.micro.ms=150` + `curve.micro=ease` (Q7 sanctioned keyword, byte-identical) |
| `.config/waybar/style.css:244` + templates ×5 (minimal:246; full:250) | `animation: kox-recording-pulse 1s ease-in-out infinite alternate`, opacity 1→0.35 | exception `recording-pulse` (registry, not a tier) |
| `.local/bin/kox-panel:165` | `PANEL_TRANSITION_MS = 200` | `duration.fast.ms` (grep G4) |
| `.local/bin/kox-panel:825-827` | `.panel` transition `200ms cubic-bezier(0.16, 1.0, 0.3, 1.0)` ×2 legs | fast + `curve.outExpo` → `.config/kox-panel/motion.css` |
| `.config/kox-pickers/kox-coverflow.qml:31-32` | `animDur: 200`, `animEase: Easing.OutCubic` | fast tier duration; Qt named easing as-is (grep-locked, no artifact) |
| `.config/kox-pickers/kox-coverflow.qml:186,192,214` | timers 150 (quit grace) / 1600 (slideshow) / 700 (tour step) | interaction timing, **not** motion tiers — documented, excluded from greps |
| `.config/quickshell/lock.qml:149-150` | veil `duration: 200`, `Easing.OutCubic` | `lock.veil.ms=200` (value equals fast tier; site literal preserved) |
| `.config/quickshell/lock.qml:163` | engage timer `interval: 220` | `lock.engage.ms=220` |
| `.config/quickshell/lock.qml:183-184` | entrance clock 260 / settle-scale 320 (from 0.97), `OutCubic` | `lock.entrance-clock/settle-scale.ms` |
| `.config/quickshell/lock.qml:186-191` | pauses 90 / 170; date 220; pill 220, `OutCubic` | `lock.entrance-*.ms` named literals |
| `.config/quickshell/lock.qml:201-204` | exit pill 90 / date 110 / clock 150 / settle 150, `OutCubic` | `lock.exit-*.ms` (150 = micro *value* but OutCubic curve — named literal, not tier-remapped) |
| `.config/quickshell/lock.qml:219-220` | fail flash 60 up (linear) / 460 down `OutCubic` | exception `lock-flash` |
| `.config/quickshell/lock.qml:224-228` | shake 5 × 45 ms `OutQuad`, amplitudes −8/+7/−5/+3/0 | exception `lock-shake` |
| `.config/quickshell/lock.qml:279,285-286,324` | veil-close 90; focus retries 120/420; clock tick 1000 (timers) | `lock.veil-close/focus-retry-*/clock-tick.ms` |
| `.config/quickshell/lock.qml:381-382,393,454` | pill ColorAnimation 160 ×2; focus ring 180; status 140 | `lock.pill-color/focus-ring/status.ms` |
| `.local/bin/kox-osd:43-45,278-279` | `HIDE_MS=1600`, `FRAC_TAU_MS=50.0`, `OP_TAU_MS=70.0`, chase `1-exp(-dt/tau)` | exception `osd-chase` (registry values; grep G8) |

Lockscreen wording resolved: the Phase 1 prompt's "literal mappings
to existing tiers" is recorded in `motion.tokens` as a per-literal
classification only — veil (200) and exit clock/settle (150) are
annotated as tier-valued, everything else is a named `lock.*` literal.
No site changes value or curve (Q7's no-remapping ruling governs;
contract C2).

**P1 discrepancies / deferrals found:**

- **P1-1 (NOTE):** `looknfeel.lua` speeds are deciseconds by the
  file's own comment ("Speeds are in 100 ms units", line 52), not ms.
  The generator is therefore the only ms→decisecond converter, and
  the artifact emits `2.5` / `2` exactly as v1 spells them.
- **P1-2 (NOTE):** the micro tier has no bezier family — its sanctioned
  form is the CSS `ease` keyword (`curve.micro=ease` token), so the
  contract surface is two bezier families + one registered keyword.
- **P1-3 (DECIDE, later phase):** the Phase 1 prompt's exact-file list
  (token file, generator, artifacts, `tests/check.sh`, this file)
  excludes consumer wiring. The three artifacts are therefore
  committed but not yet imported/required by `looknfeel.lua`, the bar
  styles, or `kox-panel`'s `load_css()`; the blueprint §2.5 wiring
  rows remain future work requiring human approval of those consumer
  files. Phase 1 instead locks every existing consumer literal to the
  tokens with contract greps (G1–G12) + the regen check, so drift is
  caught before wiring lands.
- **P1-4 (NOTE):** regen check semantics in `tests/check.sh` follow
  contract C4's sandbox protocol: regenerate into a temp sandbox and
  byte-compare against the committed artifacts, plus
  `git diff --exit-code` on the generated paths. Failure exits 3 in
  doctor/update/installer/rollback contexts and is WARN-only
  (exit 0) in dry-run. Negative-tested in a sandbox copy: a tampered
  `0.3s` bar duration and a tampered artifact each FAIL (exit 3),
  dry-run stays exit 0.

## 13. Phase 2 Decisions

Phase 2 implemented (single commit): the unified 18-row health runner
in `tests/check.sh` — context enum, per-context severity policy table,
exit-taxonomy aggregation, the manifest-aware binds row, and the lock
row (presence default + gated probe) — plus this section. The Phase 1
motion greps/regen check are preserved untouched and still run after
the rows. The other 16 rows are structurally complete stubs
(`[SKIP] <row>: not implemented in Phase 2`, shell success) so later
phases fill them without restructuring.

**Policy table design:** `policy_for <row>` prints one severity cell
(`FAIL | WARN | INFO | SKIP`) for `$CONTEXT` (columns: doctor, update,
installer, rollback, dry-run; doctor cells enumerated per row, other
contexts by documented wildcard defaults). Semantics: FAIL = a row
FAIL prints `[FAIL]`, counts failed, exits 3; WARN = FAIL downgraded
to `[WARN]`, exit stays 0; INFO = FAIL prints/counts but never sets
exit 3 (report-only contexts); SKIP = row not run. Assignments:
doctor/update/rollback = FAIL for all rows (D7: post-update and
rollback-gate FAILs exit 3; doctor is the on-demand diagnosis);
installer (blueprint §5.2 report) and dry-run = INFO for all rows.
No WARN-tier cells are assigned in Phase 2 deliberately — enforce
contexts must not silently downgrade a health FAIL (D7), report
contexts must not affect exit; WARN exists as a tier and as a row
*result* (binds manifest states) for later phases to assign when
their rows are implemented. Callers pass only the context; there is
no caller-side row filtering (X2). Aggregation: exit 0 iff no
FAIL-tier row failed and no Phase 1 gate failed; exit 3 on either;
exit 1 operational (unknown flag); exit 2 refused (unknown context).
The runner never fixes/remediates/rolls back (D7).

**Binds row (04, C9/D5/Q2):** expected count is read from
`${XDG_STATE_HOME:-~/.local/state}/kox/manifest` (override
`KOX_MANIFEST` for sandbox fixtures; runner writes nothing — manifest
writing stays Phase 6 per C9). Key spelling discrepancy found and
resolved compatibly: the Phase 2 prompt specifies `bind_count=`
(primary here), contract C9 specifies `binds=` (accepted fallback);
values `UNVERIFIED` (prompt) and `unknown` (C9) both mean unverified.
Outcomes: manifest missing → WARN (pre-v2 deploy); unverified →
WARN; malformed → WARN treated-as-unverified; manifest 0 or live 0 →
FAIL (rescue-bind floor, C9); live unavailable → SKIP-with-reason;
equal → PASS; positive mismatch → WARN (drift, C9). No count is
hardcoded anywhere; live count is `hyprctl binds -j | jq length`
when a session + jq are present. Verified with fixtures: absent,
UNVERIFIED, `unknown`, match, mismatch, 0 (FAIL/exit 3 in doctor),
bogus-signature session (SKIP).

**Lock row (17, C6/D6/Q3):** default is presence-only (repo
`lock.qml` + `pam/lock.conf` readable, `quickshell` on PATH) → PASS,
or FAIL naming the missing item. `--lock-probe` enables the
`KOX_LOCK_DRY=1 quickshell -p lock.qml` config-load probe **only**
when context is `doctor` **and** stdout is a TTY; otherwise the row
reports presence-only with the reason (`doctor context required` /
`TTY required`). The probe is timeout-bounded (3s + kill grace,
Phase 2 picks the bound per C6): clean exit → PASS `probe:
clean-exit`; timeout kill → WARN `probe: surfaced-window
(timeout-killed)`; other exit → FAIL. The no-grab limitation (dry
mode maps a real always-on-top window; no headless mode exists) is
stated in code comments and in every lock row message. Probe
*execution* is UNVERIFIED in the agent environment: no TTY test was
run against the live session (it would surface the dry window);
gating (default, `--no-lock-probe`, redirected-stdout TTY guard,
non-doctor guard) is verified.

**Discrepancies vs blueprint/phase-plan (recorded, not silently
dropped):**

- **P2-1 (NOTE):** `docs/v2-phase-plan.md` Phase 2 scopes all 18 rows
  implemented + manifest writing + a RAM measurement script. The
  Phase 2 prompt narrows this phase to binds + lock implemented, 16
  rows stubbed, manifest read-only (writing stays with deploy,
  Phase 6 per C9), and no RAM script. The prompt governs; the
  phase-plan text is superseded for this phase.
- **P2-2 (NOTE):** blueprint §4.1's closing proposal (doctor exits 1,
  update advisory exit 0) is superseded by D7/C1 (doctor and update
  FAIL → exit 3). The runner follows C1.
- **P2-3 (NOTE):** bind-count baseline: blueprint row 4 mentions
  printing count "vs 118 baseline as information"; C9 forbids
  hardcoding any baseline in checker code. The row prints/compares
  live vs manifest only.
- **P1-3 remains deferred (re-confirmed):** motion artifacts are
  still not wired into `looknfeel.lua`, bar styles, or `kox-panel`;
  Phase 2 touched only `tests/check.sh` + this file, read the
  artifacts read-only (Phase 1 greps/regen), and changed no consumer.
  Row 02 (animation runtime) is stubbed accordingly — when
  implemented it must not reload-or-fix beyond the one sanctioned
  v1 reload decision, which needs its own ruling.

## 14. Phase 3 Decisions

Phase 3 implemented (single commit): live theme preview in
`kox-theme` (tier split, write-ahead marker → snapshot → mutate,
picker flock, orphan recovery), the coverflow selection-change
debounce hook, and `kox-bar`'s committed-only accent derivation
(C5). Files: `kox-theme`, `kox-bar`, `kox-coverflow` wrapper,
`kox-coverflow.qml`, this file. Motion artifacts/tokens untouched
(read-only); P1-3 consumer wiring remains deferred.

**Tier split without refactoring `apply_spec`:** the v1 commit
cascade is byte-identical by construction — `apply_spec` was not
modified at all; `apply_preview_spec` mirrors its legs 1/2/3/6
command-for-command plus leg 4-live-only (no managed block) and the
new panel-daemon SIGHUP leg, skipping wallpaper (5) and GTK (7).
Duplication was chosen over extracting shared leg functions because
the Phase 3 gate is "commit path proven unchanged": a sandbox drill
compares new-code commit output file-for-file against the pre-Phase-3
script's output (equal). Preview writes no picker state
(`theme`/`accent` untouched) and sends no notification.

**Session machinery (C7/O-2/O-3/O-7):** marker
`~/.local/state/kox/preview.json` (committed theme, candidate
name/hash, picker pid, start epoch, touched paths) is written
first, snapshot second (`$XDG_RUNTIME_DIR/kox/preview/`, whole-file
copies of the 7 touched files + `.present` existence list), mutate
third; revert/commit clears the snapshot and the marker **last**.
Corrupt snapshot (missing `.present`) never deletes on guesswork —
it falls back to committed re-render. Picker flock: `flock -n` on
`$XDG_RUNTIME_DIR/kox/picker.lock` held on fd 9 by the picker
process for the whole window; contention exits 2 before any card
work. `--preview` sub-invocations never flock (host owns it).
Orphan recovery (dead marker pid) runs at the next main invocation
(picker/named/`--restore`): snapshot revert when present, committed
re-render (restore semantics, no wallpaper) when the snapshot is
gone (reboot). `--preview-begin`/`--revert-preview` are internal
session plumbing modes (picker lifecycle + sandbox drills).

**QML hook:** `KOX_CF_PREVIEW_CMD` (set only by `kox-theme`, passed
through the wrapper; empty disables preview for wallpaper/cursor
pickers). Selection changes via `onSelChanged` (keys, clicks,
slideshow, Home/End) plus `applyFilter()` restart a 150 ms debounce
Timer (micro tier value; inside the blueprint 120–200 ms budget,
C10's deferred pick) that execs `<cmd> --preview <label>`. Enter =
existing select/commit; Esc = cancel → host revert. Fuzzel fallback
gets no preview (v1 behavior preserved), and a QML failure (exit 1)
reverts *before* the fuzzel fallback so it offers the original theme.

**Bar accent (C5/Q4/D12):** `kox-bar read_accent()` no longer parses
`theme-accent.css`. Primary: `pickers/theme-border` first 6 hex.
During an active preview the snapshot copy of theme-border is
authoritative (the live file then holds the candidate); marker
without usable snapshot skips the primary entirely. Fallback:
committed `pickers/theme` resolved through `kox-theme`'s THEMES
table by read-only parse (kox-theme remains sole table owner).
Final fallback: shipped `#2ec4b6`, announced on stderr. Sandbox
drills cover all six cases (primary-over-candidate-CSS, malformed →
table, absent → announced default, preview/no-snapshot → table,
preview/snapshot → snapshot wins over a different table theme).

**Discrepancies / deferrals:**

- **P3-1 (NOTE):** accent-only selections (`kox theme blue|pink`)
  persist only `pickers/accent`, never `theme-border`/theme-table —
  under C5 their bar accent now derives from any stale
  theme-border/theme entry or the `#2ec4b6` default, not the palette.
  This is the C5 contract as ruled (Q4); flagged because it differs
  from v1's theme-accent.css read for that path. Ruling needed
  before live use if blue/pink bar accent must stay exact.
- **P3-2 (NOTE):** blueprint §3.4's `kox doctor` orphan hook lives
  in `.local/bin/kox` — a sacred dirty-worktree file this phase may
  not touch. Orphan recovery is therefore implemented at every
  `kox-theme` invocation only; doctor (row 10 in `tests/check.sh`)
  remains a stub. Hook the doctor side when the dirty five are
  disposed of.
- **P3-3 (NOTE):** drill limitation — the sandbox commit drill's
  `--preview-begin` process exits immediately, so its marker pid is
  dead when the named-commit drill runs (orphan-revert, then commit).
  Final files still equal v1 `apply_spec` output byte-for-byte, but
  the live-holder path (apply_spec then `preview_clear_commit` in
  the picker process) is verified by code inspection + the Esc/
  revert drills, not by a live picker run. QML syntax is likewise
  UNVERIFIED by linter (none installed; no live picker run — changes
  are additive Timer/property code only).
- **P1-3 remains deferred (re-confirmed):** no motion artifact was
  imported into any live config; `tests/check.sh` Phase 1/2 greps
  and regen still pass unchanged.

## 15. Phase 4 Decisions

Phase 4 implemented (single commit): the `kox update` "what changed"
summary as a standalone module plus sandbox fixtures. No sacred file
was edited; `kox update` itself is unchanged until P4-1.

**Module path/owner rationale:** `.local/share/kox/lib/changes.sh`.
Owner is `kox update` — the module is an implementation detail of
that existing owner, not a new component, and it creates no state
files (stdout/report only), so no ownership-table row was added (the
`docs/v2-ownership.md` table governs surfaces with writers; this
module writes nothing — recorded here instead, per the Phase 4
ruling's fallback). Path choice: the repo has **no sourced helper
library convention** (re-derived: only `/etc/os-release` sourcing and
`BASH_SOURCE` main-guards in `install.sh`/`kox-scale`), so the
prompt's fallback path was used. It deploys alongside the other
`~/.local/share/kox/` staged content (themes, bar styles) and is
sourceable (functions only, no side effects) as well as directly
executable via the same `BASH_SOURCE` guard idiom `install.sh` uses.

**Entry-point API (stable for Phase 5 / P4-1, no refactor needed):**
`kox_changes_summary --from <sha> --to <sha> [--repo DIR]
[--pkgs-from FILE] [--pkgs-to FILE] [--state-before DIR]
[--state-after DIR] [--check-script PATH] [--no-runtime]
[--porcelain] [--with-timestamp]`. Phase 5's journal will simply
supply `--from` (the recorded pre-update HEAD) — the rollback journal
is never read by this module, so Phase 5 changes nothing here except
the caller. Legs: git (explicit refs only; unresolvable →
UNVERIFIED, never fabricated), package (diffs two snapshot FILES —
added/removed/upgraded, downgrades flagged; never invokes pacman;
`vercmp` read-only classification when present), appearance
(committed appearance paths between the refs — `motion.tokens`,
motion artifacts, `themes/`, `bar-styles/`, waybar theme CSS,
`looknfeel.lua` — plus optional live-state dirs; no deltas prints
exactly `appearance preserved`), runtime (invokes
`tests/check.sh update`, reports its exit code + summary line;
reimplements no health row and does not adopt its exit code).
Output is deterministic (no timestamps unless `--with-timestamp`);
porcelain mode emits stable `key=value` lines. Exit codes: 0 ok
(incl. UNVERIFIED legs), 1 operational, 2 reserved-refused (no
Phase 4 path returns it), never 3.

**P4-1 (post-v2, deferred wiring):** one line (plus OLD_HEAD +
snapshot capture) in `cmd_update` inside the sacred `.local/bin/kox`:
after deploy and the health run, call
`kox_changes_summary --from "$OLD_HEAD" --to <new HEAD> ...`.
Editing that file is forbidden until the human disposes of the
dirty worktree; wiring is therefore recorded here, not done.

**Carry-forwards restated:**

- **P3-1 (pending human decision, not a Phase 4 task):** preview
  leg 6 writes `theme-border`; whether preview should stop writing
  it (and the picker help-text update) stays parked for a post-v2
  ruling. Nothing in Phase 4 touches preview.
- **P3-2 (still pending):** the `kox doctor` orphan-preview hook
  lives in the sacred `kox` file; recovery currently happens at
  `kox-theme` invocation only.
- **P1-3 (still deferred):** motion artifacts remain unwired into
  live consumers; Phase 4 read tokens/artifacts read-only (git diff
  paths only) and changed no consumer.
- **Manifest key spelling:** `bind_count=` (Phase 2 prompt) vs
  `binds=` (C9) alignment remains a later docs pass; the binds row
  accepts both, Phase 4 changed nothing here.

**Fixtures:** `tests/changes-fixtures.sh` (the repo's first committed
fixture suite; Phase 3 drills were uncommitted sandbox runs) builds a
temp git repo (A→B appearance, B→C docs-only), package snapshots for
added/removed/upgraded/downgraded, stub `vercmp`/`pacman`/`hyprctl`
and a stub check script, and asserts: git/path summary, package
verdicts, exact `appearance preserved`, missing-baseline UNVERIFIED
at exit 0, zero-write tree-hash equality with clean stub logs,
runtime delegation (stub exit 3 reported, module exit 0; no row
names in module source), real `tests/check.sh update` delegation,
byte-identical porcelain across runs, already-current, sourced
entry point, state-dir compare, and exit-1 operational errors.
38 assertions, all passing. No `tests/check.sh` change was needed:
the 18-row set has no summary row (row counts unchanged from the
Phase 3 baseline: 1 passed, 1 warned, 0 failed, 16 skipped).

## 16. Phase 5 Decisions

Phase 5 implemented (single commit): the single-generation rollback
journal + executor as `.local/share/kox/lib/rollback.sh` (owner
`kox rollback`, following the Phase 4 lib convention), sandbox
fixtures in `tests/rollback-fixtures.sh`, and this section. No
sacred file was edited; the CLI wiring is task **P5-1 (post-v2)**:
one line in `cmd_update` to call `kox_rollback_journal_write` after
deploy, and dispatch of `kox rollback` to `kox_rollback_execute` —
both inside the sacred `.local/bin/kox`, deferred until the human
disposes of the dirty worktree. The module is sourceable and
directly executable (`journal-write|journal-read|rollback`
subcommands), so wiring later needs no refactor.

**Journal (O-4):** `~/.local/state/kox/rollback.json` (the Phase 5
prompt's "O-3" is the preview-marker row; journal is O-4 in
`docs/v2-ownership.md` — noted, not edited). Fields exactly as
specified: `prev_head`, `current_head`, `branch`, `timestamp`,
`package_diff` {added, removed, upgraded, downgraded},
`manifest_hash` (sha256 of the deploy manifest file, empty when no
manifest was supplied). Single-generation: each write atomically
(temp + rename in the same directory) overwrites the previous
entry; no history is kept (blueprint §4.3 non-goal). The package
diff is computed read-only from the two snapshot files the deploy
passes in — the same Phase 4 snapshot interface, so `kox update`
wiring (P4-1/P5-1) supplies `--pkgs-from/--pkgs-to` and the journal
inherits the changes.sh classification (vercmp read-only; downgrades
flagged in the stored lists).

**Executor + refusal rules (exit 2):** corrupt/missing journal
(with the blueprint's manual backup-restore pointer printed),
active preview marker (`preview.json` present, C7/D8), dirty
worktree (`git status --porcelain` non-empty in the target repo),
branch mismatch (journal branch ≠ current branch; a detached HEAD
exactly at the journaled `current_head` is accepted as the expected
post-rollback state so rollback-of-rollback works in real mode),
missing/gc'd/non-commit target (`git cat-file -t`), and target ==
journaled current HEAD. Execution order: refusals → detached
checkout (real mode; `--simulate` prints what would run and moves
nothing) → installer (real mode only, `KOX_ASSUME_DEFAULTS=1`) →
health delegation to `tests/check.sh rollback` (no row logic here;
exit 3 leaves the journal unswapped and prints the rescue pointer,
never auto-fixes) → swap re-journaling (prev↔current, package lists
inverted, manifest hash carried) → package guidance printed.
Guidance is manual-only (pacman cache/ALA names + versions, never
executed; packages are never downgraded by this module — D9).

**Fixture proof (60 assertions, all in temp dirs):** journal
write/read fields + atomicity (no temp leftovers) + single-generation
overwrite; simulated rollback → swap (lists inverted incl.
upgraded↔downgraded version flips) → rollback-of-rollback succeeds
and swaps back; guidance output contains the exact package names
with the pacman stub log clean; dirty / missing-SHA / branch /
marker / missing-journal / corrupt-journal refusals each exit 2
with distinct messages; health-FAIL exits 3 with journal unswapped;
zero-write tree hash identical (journal lives outside the fixture
repo by design in fixtures, and is the only file the executor ever
rewrites); stub logs prove no pacman and no hyprctl calls at all.

**Carry-forwards restated:**

- **P1-3 (still deferred):** motion artifacts remain unwired;
  Phase 5 read tokens/artifacts not at all (git paths only in
  fixtures) and changed no consumer.
- **P3-1 (pending human decision):** preview `theme-border` write
  + picker help text — untouched, parked post-v2.
- **P3-2 (still pending):** `kox doctor` orphan-preview hook lives
  in sacred `kox`; recovery is at `kox-theme` invocation only.
  (Rollback's marker refusal reads the same marker file, so Phase 5
  does not depend on P3-2 landing first.)
- **P4-1 (post-v2):** summary wiring in `cmd_update` still deferred
  with P5-1; the journal entry point is designed to be called from
  the same future hook (post-deploy, after health advisory per
  blueprint §4.3 — journal writes only on successful deploy).
- **Manifest key alignment:** `bind_count=` vs C9 `binds=` still
  pending a later docs pass; unchanged this phase (the journal
  stores only the manifest file's sha256, no parsed binds key).

## 17. Phase 6 Decisions

Phase 6 (main only) lands as two independent commits: **6a**
(installer `--dry-run` walker, deploy-time manifest, post-install
report, manifest-identical test, C9 key alignment) and **6b**
(rollback real-mode gate; see the 6b subsection appended by that
commit). Plymouth/`arch-port` carry-forward is a separate approved
step, not attempted here.

**6a — dry-run walker design:** `install.sh --dry-run [--porcelain]`
is a separate read-only walker in `install.sh`, entered from `main`
before `preflight` and never touching `deploy_tree`'s rename loop.
It shares the real path's gates by construction: the root refusal
and the repo-completeness block were extracted into
`refuse_root()` / `validate_repo_completeness()` used by both
`preflight` and the dry-run entry, so refusal messages/codes match
by construction (root *execution* parity is UNVERIFIED — `EUID` is a
bash builtin and root was not simulated; see below). Sudo auth,
internet check, packages, services, and system files are reported
as deferred, never attempted (offline-safe). The walker emits
`create|overwrite|skip<TAB><path>` lines for the exact deploy
destinations of `main()`'s deploy calls (`.config`, `.local`,
themes → `.local/share/kox/themes`, bar-styles →
`.local/share/kox/bar-styles`, wallpapers → `Pictures/Wallpapers`
with create/skip-only semantics mirroring `deploy_wallpapers`):
present destination → `overwrite` (deploy_tree replaces
unconditionally), absent → `create`, wallpaper present+non-empty →
`skip`. It writes nothing (no files/dirs/manifest/backups/logs);
`--porcelain` keeps stdout to plan lines only (gates silenced,
banner skipped). `KOX_ASSUME_DEFAULTS=1` composes as in real mode.

**Manifest (C9 aligned):** canonical key is now **`bind_count=`**
(docs/v2-contracts.md C9 updated in 6a; `binds=` remains a legacy
fallback read by the binds row — alignment item closed). Written
only by real deploy (`write_deploy_manifest` after
`verify_deploy`, atomic temp+rename to
`~/.local/state/kox/manifest`): `bind_count` derived at deploy time
from the deployed configuration's runtime binds (`hyprctl binds -j
| jq length` when a session answers after deploy), else
`UNVERIFIED`; plus `deployed_head`, `branch`, `deployed_at`. Only
deploy writes it — doctor/check and dry-run never do (fixture
proof). Interpretation note: the prompt's "from the deployed config
source, not from a live session" is implemented as deploy-time
derivation (the manifest is a deploy-time snapshot; the checker
later compares live vs manifest) — counting Lua call sites instead
would undercount loop-generated workspace binds and disagree with
the runtime the row exists to guard.

**Post-install report:** `print_post_install_report` (real deploy
only, after manifest write) prints a live-verifiable section by
delegating to `tests/check.sh installer` verbatim (exit code
reported, not adopted — the captured invocation is errexit-guarded
so a FAIL verdict cannot abort the installer), and a
reboot-required section pointing at boot-time apply. No row logic
is reimplemented (X2).

**Manifest-identical test (X1):** `tests/install-fixtures.sh`
builds a template copy of the real trees (dummy wallpaper
payloads), seeds identical sandbox HOMEs, runs the walker
(porcelain) and a fully stubbed real deploy, then derives the
actual action set from before/after inode+content snapshots over
the same tree list and byte-compares. Negative: perturbing the
walker's tree list in a sandbox copy must (and does) fail the
comparison. Wired into `tests/check.sh` on every run via
`--manifest-identical-only` (~4s; skipped-with-PASS-note only when
the fixture script is absent, e.g. inside fixture templates — no
recursion). Non-root parity is by construction + source grep;
actual root execution UNVERIFIED (EUID unfakeable without root and
root was not simulated).

**Carry-forwards (unchanged):** P1-3 consumer wiring deferred;
P3-1 parked pending human decision; P3-2 doctor hook pending
(sacred `kox`); P4-1 summary wiring and P5-1 rollback wiring both
post-v2 (one-line hooks in sacred `kox`). Manifest-key alignment
is closed by 6a.

**6b — rollback real-mode gate (refusal-only):** the non-`--simulate`
path of `kox_rollback_execute` now refuses immediately with exit 2
(“real-mode rollback is not enabled in v2”, pointing at P5-1 and this
section). `--simulate`, journal write/read, swap logic, and every
existing refusal are behavior-identical (rollback fixtures green,
plus the new R11 gate drill: real mode exit 2 with journal unchanged
and health check never invoked; simulate still swaps). No real-mode
behavior was fixed — that is deliberate until the checklist below is
verified in the wiring phase (P5-1).

Required-before-enable checklist (all must hold before the gate is
lifted in a later, separately approved change):

1. **Detached-HEAD vs branch-mismatch semantics resolved:** a real
   detached checkout leaves no current branch, so the branch
   refusal would block a second real rollback (the fixture R2 pass
   exists only because `--simulate` does not check out). Decide and
   prove the detached-state acceptance rule (e.g. HEAD == journaled
   `current_head`, already coded as the acceptance branch — needs a
   live drill, not just inspection).
2. **Verified no-package deploy mode** for any installer invocation
   from rollback (D9): the real-mode installer leg must be proven
   to run zero package mutations (stubbed + supervised drill).
3. **Blueprint refusals not yet implemented:** ancestor check
   (target must be an ancestor of the current branch — interacts
   with item 1), target-tree install preflight (`git archive` to
   temp + completeness check before deploying), and
   distro/journal-territory checks.
4. **Live, human-supervised rollback drill on both machines**
   (Artix/OpenRC + Arch/systemd): checkout → install → health →
   swap → rollback-of-rollback, with the session observed end to
   end. REBOOT-REQUIRED class evidence; agent sandbox drills do
   not substitute.

## 18. Phase 6c — derivation correction

**Deviation (6a, corrected here):** 6a derived `bind_count` from
`hyprctl binds -j | jq length` after deploy. That records the live
session as its own expectation: the binds row then compares live
against live and cannot detect a deploy that produced the wrong
count (it would record the broken value and PASS), and every
session-less (TTY) install got `UNVERIFIED`. Ruling Q2 always
specified static-from-deployed-source semantics.

**Correction:** `write_deploy_manifest` now derives `bind_count`
statically from the deployed `~/.config/hypr/*.lua` tree via
`static_bind_count` (no session needed), and records the post-deploy
live count separately as informational **`bind_count_live=`**,
which no verdict ever reads (checker fixtures prove a differing
live field cannot change PASS/WARN outcomes). C9 rewritten to
match; legacy `binds=` acceptance in the checker stays.

**Understood forms (conservative — anything else is `UNVERIFIED`):**
statement-initial `safe_bind(` calls in any deployed `hypr/*.lua`
(conditional blocks count once each); numeric `for v = a, b [, step]
do` loops with integer literal bounds (body calls × iterations;
no nested blocks inside); the `safe_bind` definition and its
internal `hl.bind` excluded; the `hyprland.lua` rescue
`pcall(hl.bind, …)` excluded (temporary guard removed in the
healthy steady state); known literal dynamic loads only
(`dofile`/`loadfile` with a literal `.config/hypr/*.lua` path,
literal `require("name")`, the loader's `pcall(require, module)`).
Generic `for`/`while` loops containing binds, nested numeric-loop
blocks, non-statement-initial `safe_bind` uses, other `hl.bind`
calls, unresolvable dynamic loads, or missing
`bindings.lua`/`hyprland.lua` all yield `UNVERIFIED`. Two awk
lessons are baked in: gawk regex `\b` is backspace (word boundaries
are `\<…\>`), and `pcall(dofile, …)` comma form must be recognised
alongside direct-call form.

**Repo cross-check (re-derived, not trusted):** 91 textual
statement-initial `safe_bind(` calls in `bindings.lua`, of which 3
sit inside the single `for i = 1, 10` loop → 88 + 3×10 = **118**,
equal to the live `hyprctl binds -j | jq length` = 118 and to the
Step-0 figure. The fixture asserts 118 against the repo config as a
fixture expectation only — no baseline exists in checker or
installer code (two early derivation bugs — the `\b` regex class
and the dofile-literal path shape — were caught precisely because
the conservative fallback returned UNVERIFIED instead of a guess,
and the fixtures now lock the generic-loop/dynamic-load fallbacks).

**Human-drill checklist (record only — do not execute in-agent):**

1. `sudo ./install.sh --dry-run` must refuse (root rule, mirrored
   by construction via shared `refuse_root`) and write nothing —
   safe because dry-run is zero-write. **Resolved in Phase 8:** the
   expectation of exit 2 was wrong — the installer's `die()` is
   hardcoded `exit 1` (`install.sh:43`), and both the real preflight
   and the dry-run gate call that same `die()` via `refuse_root`, so
   the actual refusal code is **1** in both paths (verified by
   inspection). Live root execution is UNVERIFIED: `sudo -n true`
   in the agent sandbox returns “sudo: a password is required”, so
   no non-interactive root run was possible; the human drill should
   assert exit **1** + zero writes, not 2.
2. Live picker browse (P3-3): preview legs fire on navigation,
   Esc byte-reverts, Enter commits — human-observed only.
3. Real-mode rollback drill: gated by 6b; execute only after the
   §17 required-before-enable checklist is completed in the wiring
   phase (detached-HEAD semantics, no-package deploy mode,
   remaining blueprint refusals, supervised drill on both machines).

**Carry-forwards restated:** P1-3 consumer wiring still deferred;
P3-1 parked pending human decision; P3-2 doctor hook still pending
(sacred `kox`); P4-1 summary wiring and P5-1 rollback wiring still
post-v2 (one-line hooks in sacred `kox`). Manifest-key alignment
(`bind_count=` canonical since 6a) stands; `bind_count_live=` is
new in 6c and informational-only.

## 19. Phase 7 — carry-forward + Plymouth tail

### 7a carry-forward (Option A: merge main into arch-port)

Merge-base was `9bf6ae5`; main-only commits were exactly the nine v2
commits (`5452e74`..`883f699`). Arch-port's 38 ahead commits are its
standing merge history, cherry-picked parallels of pre-v2 shared work,
and the Plymouth line (`e3665eb`, `bd02dac`, `bccd8ed`) — shared-file
divergence from the merge base touched only `install.sh`. `git
merge-tree` therefore merged cleanly with **no conflicts**: the merged
`install.sh` carries both the v2 dry-run/manifest/report functions and
the arch-only `install_plymouth` + its `main()` call (self-gating to
Arch/systemd), and the Plymouth theme tree is preserved untouched.
The merge was executed by plumbing (`merge-tree` + `commit-tree` +
`update-ref`) so the main worktree never switched branches and the
five sacred dirty files were never at risk; this §19 section was
folded into the merge tree itself so 7a stays a single commit.
Verification (check.sh contexts, regen, greps, all fixture suites) ran
in a temporary `arch-port` worktree; results are in the Phase 7
report. The five sacred files' committed versions come from main via
the merge as ordinary shared history — their *dirty* modifications
exist only in the main worktree and are in no commit here.

### 7b Plymouth tail (arch-port only)

Theme location (pre-existing on arch-port): `plymouth/themes/kox/`
(`kox.plymouth`, `kox.script`, `kox-x.png`, `kox-bar.png`), installed
to `/usr/share/plymouth/themes/kox` by the existing arch-only
`install_plymouth()` (theme copy, default-theme set, mkinitcpio hook,
GRUB splash, initramfs rebuild; self-gates to Arch/systemd). 7b adds:
`systemctl enable plymouth-start/plymouth-quit/plymouth-quit-wait`
inside that same gated function (stub-fixture proven under simulated
Arch/systemd vars; skips on OpenRC vars).

**Motion derivation — embedded, sanctioned exception:** Plymouth
runs before any user session and cannot read `motion.tokens` at
runtime, and the script module has no duration/bezier API. The
values are therefore embedded verbatim in `kox.script`
(`KOX_MOTION_BASE_MS = 250`, `KOX_MOTION_OUTCUBIC =
"0.05,0.9,0.1,1.0"` — byte-identical to the v2 base tier + outCubic
curve) and used by a ~250 ms OutCubic-shaped fade-in in the refresh
callback. Registered as `exception.plymouth-boot` in `motion.tokens`
(arch-port only; the shared generator ignores the extra keys and
regenerated artifacts stay byte-identical — verified). The check
runner's sanctioned-exceptions list gained `plymouth-boot` on
arch-port only. **REBOOT-REQUIRED:** splash rendering/fade are
verified only at the next boot on the Arch machine (checkmate);
no live boot was attempted and the health row says so in its PASS
message.

**Health row:** `19-plymouth` exists only on arch-port (main keeps
the 18-row set). Policy: doctor/installer INFO (report-only),
update/rollback/dry-run SKIP. It reports theme presence, embedded
motion values vs tokens, and (only under systemd) service
enablement; non-systemd systems SKIP with reason
(`KOX_PLYMOUTH_SYSTEMD` is the fixture seam for the detection
branch). Row count on arch-port is 19 vs main's 18 — the one
justified delta.

**Carry-forwards restated:** P1-3 consumer wiring still deferred;
P3-1 parked; P3-2 doctor hook pending (sacred `kox`); P4-1/P5-1
wiring post-v2. Plymouth remains arch-port-only and absent from
main (fixture-asserted via `git ls-tree main`).

## 20. Post-v2: Plymouth logo

Asset: `plymouth/themes/kox/logo.png` (arch-port only) — **real
content, not a placeholder**: the tight glyph crop (x=40..360,
y=16..176) of the existing 640×240 `kox-x.png` KOX wordmark,
extracted with ffmpeg as a 320×160 RGBA PNG (verified magic,
dimensions, color-type 6). Because the crop is tight, its canvas
centre is the glyph centre, so `kox.script` centres it with zero
offsets (`LOGO_OFFSET_X/Y = 0`) — the measured `GLYPH_OFFSET_*`
fudge for the uncropped canvas is retained in the script for
reference but no longer used by the logo sprite. The fade-in
(existing 250 ms OutCubic-shaped approximation) now applies to the
logo sprite, so the boot splash has visible content behind it.
`kox-x.png` itself is unchanged and still shipped.

Install: no `install.sh` change was needed — `install_plymouth`
copies the whole theme tree (`cp -a theme_src/. theme_dst/`) to
`/usr/share/plymouth/themes/kox/`, so `logo.png` deploys with the
theme (fixture-asserted via a copy-executing sudo stub).
Health: the `19-plymouth` row now also requires `logo.png`
presence. Replacement instructions: drop a PNG at
`plymouth/themes/kox/logo.png` keeping the 320×160-ish tight-crop
geometry (or re-derive the offsets); keep the filename, or update
`Image("logo.png")` + the row + fixtures together. Rendering
remains **REBOOT-REQUIRED** (next boot on checkmate); no live
boot was attempted.

## 21. Post-v2: theme reinstall regression

**Root cause (diagnosed before fixing):** accent palettes
(`themes/{blue,pink}.css` → `~/.local/share/kox/themes/`) deploy
through `deploy_tree()`, which stages a full copy and `mv -fT`s
**every** entry unconditionally — there is no content comparison
anywhere in the path. The Phase 6a dry-run walker deliberately
mirrors that semantics (`overwrite` whenever the destination
exists), and the deploy manifest records no theme hashes (only
bind counts/head/branch/time), so “already deployed” is
unobservable to both walker and installer alike: every update
re-renames both palette files (new inodes/mtimes) even when their
content is byte-identical. Answering the five diagnosis questions:
(1) walker always emits `overwrite` for existing destinations —
yes by design mirror; (2) the manifest-identical test compares
plan vs actual action sets derived from inode+content snapshots —
it faithfully proves the unconditional behaviour, it cannot prefer
skips that deploy never performs; (3) manifest records no theme
state; (4) no conditional copy exists (`deploy_tree` +
`cp -a` staging is unconditional); (5) no regeneration is involved
— palettes are static committed CSS, and kox-theme's ffmpeg cards
write only the cache (`~/.cache/kox/pickers/themes`), never this
tree.

**Fix (content-aware skip, themes tree only):**
`deploy_themes` now uses a dedicated `deploy_tree_skip_identical`
path: per file, identical content (sha256; symlink target compare)
→ `skip`, different/missing → atomic per-file temp+`mv -fT`
rename (same rename(2) atomicity and parent-dir creation as
`deploy_tree`; directory mode/timestamp application preserved).
Everything else keeps unconditional `deploy_tree` semantics —
only the small static palette tree opts in, so the blast radius is
two files. The walker gained a `themes` mode emitting `skip` on
content equality, `overwrite` on difference, `create` when absent,
so plan and reality stay identical. `write_deploy_manifest` now
records `theme_<name>_sha256=<hash>` per deployed palette (the
destination hash after deploy; C9 updated) — informational
provenance, never trusted for skip decisions (content is
re-hashed at deploy time). Known tradeoff, accepted: a skipped
file keeps its existing mode/timestamps rather than being
restamped from source (deploy_tree restamps); content is what
`kox-theme` reads, and per-file mode drift on these 644 files is
not a real-world case. Fixtures prove: first deploy creates,
second deploy skips with zero inode changes in the theme dir,
single-palette change overwrites only that file, manifest carries
the hashes, and the manifest-identical test passes in all three
scenarios (its harness learned the `skip` read-back for the
themes tree).

**Incident found during this fix's regression sweep (repaired same
session, with human approval):** the install fixtures' no-session
sourced-function test set `HOME` to the fixture dir *before* sourcing
`install.sh`, which recomputes `TARGET_HOME` from `$HOME` at source
time — but the test then reassigned `TARGET_HOME` to the fixture
home without updating the derived globals consistently as first
written, and an earlier variant of the block had leaked a real
manifest into live `~/.local/state/kox/manifest` (birth 16:00 during
fixture runs; content: static 118/live 118 from the then-current
HEAD). Effect: the binds row flipped WARN→PASS in every context
(22→23 PASS lines), which is how it was caught. Remediation: leaked
file removed (provenance recorded before deletion; it was the sole
file in that state dir), both sourced blocks now pin
`TARGET_HOME`/`WALLPAPER_DIR`/`PROFILE_FILE` after sourcing, a
regression assertion fails the suite if a live manifest appears,
and all contexts were re-verified at the 6b baseline
(`1 passed, 1 warned, 0 failed, 16 skipped`, 22 PASS lines) with
no live manifest recreated. The leaked file was itself correct
static-manifest content — no other live state was touched.
