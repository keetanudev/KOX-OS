# K.OX v2 — Machine-Grepable Contracts

**Status:** Phase 0 contract definitions. These definitions govern Phases 1–6;
they are not implementations. **Authority:** `docs/v2-blueprint.md` +
handoff overlay D1–D12, as amended by the human's Phase 0 rulings (Q1–Q7).
**Repo supremacy:** on matters of fact (actual curve points, formats, paths),
the repo overrides this document. Every value quoted here was re-derived in
`docs/v2-ground-truth.md`; nothing was copied from the overlay prompt.

This file is written to be greppable: contract keys use the prefix
`contract:` so a future grep (`grep -n '^contract:' docs/v2-contracts.md`)
enumerates the contract surface mechanically.

---

## C1. Exit code taxonomy (D7)

contract:exit-codes — `0` ok (incl. WARN); `1` operational error;
`2` refused-unsafe / precondition; `3` health FAIL.

| Code | Meaning | Consumers |
| --- | --- | --- |
| 0 | Success, or success with WARN rows | All check-runner contexts |
| 1 | Operational error (tool missing, IO failure, parse failure) | `kox`, `install.sh`, `tests/check.sh` |
| 2 | Refused: precondition violated or target unsafe (dirty tree, unsafe rollback target, active preview, root guard) | `kox update`/`rollback`, `install.sh --dry-run` (mirrors real refusals, D11) |
| 3 | Health FAIL: deployed/running state contradicts contracts | `kox doctor`, post-update health, rollback post-check, dry-run report (report-only) |

Rules:

- `tests/check.sh` exits per this taxonomy for every context (Q5).
- `kox update` exit status follows health: FAIL → 3 (D7). **Never
  auto-rollback** on FAIL; the code informs, the human decides.
- WARN never changes an exit code from 0.
- SKIP-with-reason never counts as FAIL and never as PASS.

## C2. Motion token file schema (Phase 1 creates the file; schema fixed here)

contract:motion-tokens — one human-editable, dependency-free token file;
generator is `kox-scale` (owner, see `docs/v2-ownership.md`); artifacts are
**committed, no runtime regen** (Q1); generation is deterministic and
idempotent; unit conversion happens **only inside the generator**.

Schema (format decision recorded here so Phase 1 does not re-litigate;
bash-native, no new dependency — same idiom as `kox-scale`'s own
reference tables):

```
# <path>.tokens — example shape, NOT the Phase 1 file itself
# one assignment per line: key=value ; '#' comments ; no quoting needed
duration.micro.ms=150
duration.fast.ms=200
duration.base.ms=250
curve.outCubic.bezier=0.05,0.9,0.1,1.0
curve.outExpo.bezier=0.16,1.0,0.3,1.0
exception.osd.chase.tau_frac_ms=50.0
exception.osd.chase.tau_op_ms=70.0
exception.osd.hide.ms=1600
exception.recording-pulse.duration=1s
exception.recording-pulse.curve=ease-in-out
exception.lock-shake.step.ms=45
exception.lock-shake.curve=OutQuad
exception.lock-flash.up.ms=60
exception.lock-flash.down.ms=460
```

Rules:

- Duration tiers are exactly three (D1): `micro=150`, `fast=200`,
  `base=250`. **Motion freeze (Q7):** the 150 ms micro tier is
  byte-identical to v1 — value *and* CSS `ease` keyword. No tier remapping
  of any existing literal in v2.
- Two curve families only, using **v1's actual control points** (§1.1 of
  ground truth): OutCubic `0.05,0.9,0.1,1.0`; OutExpo `0.16,1.0,0.3,1.0`.
  Never substitute canonical easing values.
- Unit conversion (ms → Hyprland deciseconds, ms → CSS `s`/`ms`, QML ms)
  happens **only inside the generator** (D2). Consumers never convert.
- Lockscreen choreography literals (90–460 ms, §1.3 of ground truth) are
  preserved as named tokens or registered exceptions (Q7 ruling:
  preserved values; shake/flash are named exceptions). Which literals become
  named tokens vs registry entries is a Phase 1 detail **recorded in the
  token file itself** — it must not silently change any value.
- Mako and Fuzzel get **no motion artifacts** (D2). They inherit the
  compositor `layers` animation. The token file must say so in a comment.
- Sanctioned exceptions live in a registry inside the token file (X3):
  each entry = name, owner, reason, values (see C8).

## C3. Generated artifact header

contract:generated-header — every generated artifact's first line is
exactly:

```
GENERATED — DO NOT EDIT — source: <token-file-path>
```

(with the em-dash, per D2's literal wording; `<path>` is the token file
path as committed in the repo). Artifacts contain **no timestamps, no
build metadata, no hostnames** — byte-stable across runs (Q1). Comments
in CSS/Lua artifacts use the host format's comment syntax
(`/* … */`, `-- …`) with the header text inside.

## C4. Regen check

contract:regen-check — regenerate all artifacts from the token file into a
sandbox; `git diff --exit-code` on the committed artifacts must be clean.
Hosted in `tests/check.sh` (repo-only runner, Q5), implemented in Phase 1,
stubbed in Phase 0. Failure mode: drift between committed artifacts and
token file → check-runner exit 3 in contexts `doctor|update|installer|
rollback` when run repo-side; in `dry-run` context it is report-only WARN
(see C1). The sandbox protocol (temp HOME, token copy) is defined in
Phase 1; Phase 0 fixes only the contract: deterministic, no live paths.

## C5. Bar accent derivation contract (D12, Q4)

contract:bar-accent — `kox-bar`'s `__ACCENT__` token derives from
**committed** accent only:

1. **Primary:** `~/.config/kox/pickers/theme-border` — first 6 hex digits
   of the `rrggbbaa` value, `#`-prefixed → `#rrggbb`.
2. **Fallback:** resolve `~/.config/kox/pickers/theme` through the
   `kox-theme` `THEMES` table (accent field). If both `theme-border` and
   `theme` are absent/unresolvable, `kox-bar` keeps v1 behavior's shipped
   default (`#2ec4b6`, `kox-bar:100`) and says so — never reads a preview
   candidate.

Rules:

- During an active preview (C7 marker present), render reads committed
  state only — the candidate accent in `theme-accent.css` is invisible to
  `kox-bar`. This is the explicit contract line D12 requires.
- A malformed `theme-border` (not `^[0-9a-fA-F]{8}$`) falls through to the
  fallback, never to the default directly.
- `read_accent()`'s current behavior (parse `theme-accent.css`) is the v1
  behavior being amended in Phase 3; until then this contract is
  documented-ahead, not implemented. (Phase 0 implements nothing.)

## C6. Lock probe contract (D6, Q3)

contract:lock-probe — default row in **all** contexts is
file-presence + executability only:

- `~/.config/quickshell/lock.qml` readable + `pam/lock.conf` readable +
  `quickshell` on PATH → PASS row; otherwise FAIL naming the missing item.

The `KOX_LOCK_DRY` config-load probe:

- Runs **only** in `kox doctor`, only when stdout is a TTY, only when
  explicitly requested (`--lock-probe`; `--no-lock-probe` forces the
  presence-only row). Never in update/installer/rollback contexts.
- **No-grab limitation (documented honestly, per D6):** `lock.qml`'s dry
  mode maps a real `Window` (`WindowStaysOnTopHint`, `FramelessWindowHint`,
  lines 480–486) and runs entrance/focus timers. There is **no
  headless/offscreen validation mode in the file today**; a probe
  therefore *does* momentarily surface a window. It is config-load
  validation, not a no-surface guarantee. Timeout-bounded (Phase 2 picks
  the bound; the probe process is killed on expiry and the row reports
  `probe: surfaced-window (timeout-killed)` or `probe: clean-exit`,
  never a silent PASS).
- The probe must never engage `WlSessionLock` (`locked` stays false in
  dry mode — `lock.qml:167`). If Phase 2 cannot guarantee that, the probe
  stays opt-in-only (Q3 ruling already lands here) and the limitation
  above remains the contract text.

## C7. Preview write-ahead ordering + picker flock (D4, D12)

contract:preview-order — write-ahead, strictly ordered:

1. **marker** → `~/.local/state/kox/preview.json` written first
   (committed-theme id, candidate hash, touched paths).
2. **snapshot** → `$XDG_RUNTIME_DIR/kox/preview/` captured second.
3. **mutate** → preview legs applied third (accent/border tier only, D3:
   no gsettings, no wallpaper swap, no committed-state mutation).

Restore/revert clears the **marker last**, after snapshot bytes (or
re-render from committed state, when the runtime snapshot is gone after
reboot) are restored and signals re-fired.

contract:picker-lock — `flock -n` on
`$XDG_RUNTIME_DIR/kox/picker.lock`, held for the whole preview window;
kernel-released on holder death (no stale-lock path). Contention =
preview refuses (exit 2 per C1) and the existing picker proceeds
unpreviewed. Same idiom as `kox-lock`'s `flock -n` guard (fd-held).

Orphan recovery (D4): a marker whose snapshot dir is absent (post-reboot)
is recovered by **re-render from committed state**, never byte-restore.
`kox theme` / `kox doctor` detect orphan markers and offer recovery;
`kox rollback` **refuses** (exit 2) while a preview marker is active (D8).

## C8. Sanctioned exceptions registry format (X3)

contract:exceptions — inside the token file (C2), each exception is a
block with exactly these fields:

```
exception.<name>.owner=<component>
exception.<name>.reason=<one-line reason>
exception.<name>.values=<literal values, comma-joined>
```

Registered at Phase 0 (values re-derived, ground truth §1.3):

| Name | Owner | Reason | Values |
| --- | --- | --- | --- |
| `osd-chase` | `kox-osd` | Key-repeat bursts must chase the latest level per frame; a timed transition would restart on every event | tau_frac 50.0 ms, tau_op 70.0 ms, hide 1600 ms, exponential `1-exp(-dt/tau)` |
| `lock-shake` | Quickshell lockscreen | Communicative failure feedback; decaying horizontal shake | 5 steps × 45 ms, `OutQuad`, amplitudes −8/+7/−5/+3/0 |
| `lock-flash` | Quickshell lockscreen | Communicative failure feedback; fast rise, calm fade | 60 ms up (linear), 460 ms down `OutCubic` |
| `recording-pulse` | Waybar (`custom/recording`) | Infinite status indication, not a state transition | 1 s `ease-in-out` infinite alternate, opacity 1→0.35 |

Contract greps (Phase 1) whitelist these **structurally** via this registry
— no scattered grep exemptions (X3). Adding an exception later is a token-
file edit + registry row, never a grep carve-out.

## C9. Deploy manifest schema (D5, Q2)

contract:manifest — path `~/.local/state/kox/manifest`, plain `key=value`
lines (one per line, no quoting), **written by deploy (`install.sh`), never
by doctor** (D5). Minimum keys:

```
bind_count=<non-negative integer>|UNVERIFIED
bind_count_live=<non-negative integer>|UNVERIFIED
deployed_head=<full git sha>
branch=<main|arch-port>
deployed_at=<epoch seconds>
theme_<name>_sha256=<64-hex>   # one per deployed accent palette (post-v2)
```

Palette hash keys are informational provenance recorded at deploy
time (hash of the deployed file). Skip decisions never trust them:
the themes deploy re-hashes source and destination content on
every run and skips byte-identical files (post-v2 theme fix).

Canonical key is **`bind_count=`** (aligned in Phase 6a, derivation
corrected in Phase 6c; the legacy spelling `binds=` is still accepted
by the checker as a fallback). Semantics are **static-expected**:
`bind_count` is derived at deploy time from the **deployed config
source tree** (`~/.config/hypr/*.lua` as deployed), never from a
live session — derivation forms understood: statement-initial
`safe_bind(` calls (conditional blocks count once each), numeric
`for v = a, b [, step] do` loops (body calls × iteration count),
the `safe_bind` definition itself and its internal `hl.bind`
excluded, and the `hyprland.lua` rescue `pcall(hl.bind, …)` excluded
(temporary guard, removed when the keymap registers). Known literal
dynamic loads (`dofile` of a literal `.config/hypr/*.lua` path,
literal `require("name")`, `hyprland.lua`'s `pcall(require, module)`
loader over its literal module list) are understood because every
`.lua` file in the tree is scanned. Anything else — generic
`for`/`while` loops containing binds, nested blocks inside a numeric
loop, non-statement-initial `safe_bind` uses, other `hl.bind` calls,
unresolvable dynamic loads, missing `bindings.lua`/`hyprland.lua` —
yields `bind_count=UNVERIFIED`: a wrong expected count is worse than
an honest unknown. No session is required, so a TTY install with no
session still produces a real static count. `bind_count_live=` is
captured post-deploy only if a session answers and is
**informational only** — the checker compares live against
`bind_count=` alone and never reads the live field. Only deploy
writes the manifest; doctor/check and installer dry-run never write
it. The checker (Phase 2):

- `bind_count=0` (or a live count of 0) → **FAIL** (exit 3). The `> 0` floor is
  the rescue-bind contract (ground truth §3).
- Live count ≠ manifest count (both integers) → **WARN** (exit stays 0).
- `bind_count=UNVERIFIED` (or legacy `binds=unknown`) → count check
  **SKIP-with-reason** in contract terms; the Phase 2 runner surfaces
  it as WARN (exit stays 0), never as FAIL or PASS-by-default.
- Missing manifest file entirely → SKIP-with-reason `no manifest (pre-v2
  deploy)`; v2 deploys always write one. **Never hardcode a baseline
  count** anywhere (D5); the historical 118 appears in docs only as a
  dated observation (ground truth §3), never in checker code.
- `deployed_head`/`branch` mismatch vs `git rev-parse HEAD` in the repo →
  WARN naming both values (stale-manifest detector; feeds rollback §4.3
  territory in Phase 5).

Manifest writing is Phase 2/6 work (health runner + installer); Phase 0
fixes only the schema and ownership (see `docs/v2-ownership.md`).

## C10. What Phase 0 does not define

Deliberately deferred (not omissions): token-file filename (Phase 1 picks,
records in the file header); check-runner policy-table cell values beyond
severity/depth shape (Phase 2); preview debounce duration (Phase 3,
ground truth §3.3 budget 120–200 ms proposal stands); journal field list
beyond D8's (Phase 5); dry-run walker output format beyond blueprint §5.1's
table (Phase 6). Deferred items are decided in their owning phase and
recorded there; this file is amended by later-phase commits only where a
contract genuinely changes.

---

# K.OX v2.1 — Contracts C11–C18 (Step 0 definitions)

**Status:** defined at v2.1 Step 0 (docs only); implemented in the phases
named per contract. **Authority:** human rulings D1–D15; facts re-derived
in `docs/v2.1-ground-truth.md`. Same greppable convention as C1–C10.

## C11. GUI-first reachability (D14)

contract:gui-first — every v2.1 action is reachable by (a) keybind,
(b) `kox-menu` fuzzy search, and (c) for stateful toggles (caffeine,
sudo warm state), a bar-widget click. **No action may require typing a
shell command.** CLI subcommands may exist underneath (executor reuse),
but the GUI paths are the contract surface and are tested as such
(Phase 4 checklist). An action reachable only by CLI is a contract
violation, however convenient.

## C12. Sudo loop lifecycle (D1-B, D3)

contract:sudo-loop — `kox-sudo` owns exactly one refresh loop:

- **Authenticate once** via `sudo -A -v` (askpass per C14), then refresh
  with background `sudo -n true` at an interval strictly less than the
  effective `timestamp_timeout` (value read at Phase 1; never assumed).
- **Session-liveness self-check:** before every refresh the loop
  verifies `$XDG_RUNTIME_DIR` exists and the Wayland socket
  (`$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY`) is present. Either gone ⇒ exit
  immediately, **without invoking sudo**, removing its state file. The
  loop must not rely on a shutdown hook (none exists in the repo).
- **Login sweep:** a guarded one-shot at session start (autostart
  idiom) removes state whose PID is dead or whose recorded
  `$XDG_SESSION_ID` ≠ current. Idempotent, silent, sudo-free.
- **Durations (D3):** 15 / 30 / 60 min / session / off. Finite =
  loop exits at expiry and the timestamp lapses naturally. **No
  permanent option may be offered in any UI.** "Session" = loop lives
  until the self-check ends it (logout).
- **No privilege grant is ever written to disk** (no NOPASSWD drop-in,
  D1). The only sudoers write permitted in v2.1 is D2's conditional
  `timestamp_type=global` drop-in, as its own visudo-validated,
  atomic, disclosed sub-phase — never bundled with loop code.
- Single instance via `flock -n` (C7 idiom); state file per-boot under
  `$XDG_RUNTIME_DIR/kox/` (ownership O-9).

## C13. Doctor must never invoke sudo

contract:doctor-sudo-free — `kox doctor` (all contexts) **never
executes sudo** (nor doas auth probes): no `sudo -n true`, no
`sudo -n -l`, no timestamp touch of any kind. The privilege row is
composed from binary presence, group membership (`id -nG`), and the
`kox-sudo` state file (warm/cold + expiry, read-only). This *amends*
shipped v2 behaviour (`kox:204,206` currently invokes both) — the
change lands with the v2.1 doctor phase and is called out there, not
silently. Rationale: a diagnostic must never extend a credential
window it is merely reporting on. (Health contexts in
`tests/check.sh` obey the same rule.)

## C14. Askpass fails closed (D6)

contract:askpass — `kox-sudo askpass` runs fuzzel in masked password
mode (`--dmenu --password`) and writes the entered password to stdout
for `sudo -A` to consume. **Fail-closed conditions** (exit non-zero,
no stdout password bytes): no `$WAYLAND_DISPLAY`, fuzzel binary absent,
fuzzel exits non-zero / Esc, empty input. The password must never
appear in argv, environment, state files, or logs (C12's log discipline
applies). sudo's own `-A` behaviour (error when no askpass program
produces output) is the backstop, not the mechanism.

## C15. Menu output is never eval'd (D5)

**C15/C16 satisfaction note (v2.1 Phase 4):** implemented —
`kox-menu` dispatches only via its hardcoded id→argv table after an
exact whole-line match against repo-owned `menu.d/*.txt` rows
(metachar-label fixtures prove no expansion); destructive ids route
through `kox-confirm` (Cancel first, Esc=cancel). Learn-palette
execution runs only the `bindings.lua` literal for the matched row
(JSON args are opaque dispatcher ids on this Hyprland build, so
dispatcher/function binds are view-only — ground truth §16.2).

**D7 progress note (v2.1 Phase 5):** satisfied — install/update run
detached with per-operation logs under `$XDG_RUNTIME_DIR/kox/`,
ongoing/completion mako notifications (explicit expire-time), and
completion actions presented via `makoctl menu fuzzel --dmenu`
(actions attached by `kox-notify-actions`, which stays alive for the
D-Bus activation). Note on numbering: the Phase 5 prompt calls this
"C17"; in this file C17 is the bar-no-polling contract — the progress
behaviour is D7's, recorded here to avoid a silent renumber.

contract:menu-no-eval — `kox-menu` matches fuzzel's stdout line
**exactly, whole-line** against an internal table built solely from
repo-owned data (section definitions, bind registry, curated sets).
The executed argv is constructed by `kox-menu` from the matched table
row. Menu output is never parsed into commands, never `eval`'d, never
sourced, never word-split into argv. An unmatched line (hand-edited,
stale, fuzzed) is a logged no-op. `--only-match` is used where the
table is closed. Learn-palette entries (D8) follow the same rule:
Enter executes the repo-owned argv for the matched bind row.

## C16. Confirm dialogs: Cancel first, never auto-accept

contract:confirm-cancel-first — every confirm for a destructive or
privileged action (install sets, sudo re-lock, update) lists
**Cancel first**; Esc and empty selection mean cancel; there is no
default-yes, no `--auto-select`, no timed auto-accept.
(Non-destructive toggles such as caffeine need no confirm.)
Privileged confirms display the exact command that will run (e.g. the
distro-resolved `pacman -S --needed …` line, D10) — display text only;
execution argv is built by the component (C15), and the two must be
generated from the same data so they cannot diverge.

## C17. No polling bar modules (new modules)

contract:bar-no-polling — new waybar custom modules are
**signal-refreshed only**: `"signal": N` (SIGRTMIN+N) bound to a state
file written by the owning component on change — the
`custom/bluetooth`/`kox-bt-watcher` idiom. New modules must not set a
periodic `interval` poll (a documented startup/fallback interval, like
bluetooth's 5 s, is permitted only if the signal path can miss
first-render). Pre-existing owner-mandated polls (`custom/wifi`/
`custom/battery` 5 s, `custom/recording` 2 s) are grandfathered and
not extended. Rationale: the bar is the always-on surface; polling
taxes the D13 RAM/CPU baseline forever for state that changes on
human timescales.

## C18. Caffeine state and mechanism

**C13 satisfaction note (v2.1 Phase 2, on `arch-port`):** implemented —
`kox doctor`'s `check_privileges` no longer invokes sudo/doas, and
`tests/check.sh` row `20-sudo-safety` inspects files/processes only
(`visudo -cf` on the single drop-in file is the sole external call).
Verified by `tests/sudo-fixtures.sh` doctor scenarios (missing
drop-in WARN, valid PASS, stale-state FAIL, dry-run SKIP).

**C18 satisfaction note (v2.1 Phase 3):** implemented —
`kox-caffeine` (`toggle|on|off|status`) is the sole writer of
`caffeine.state`; the holder (C client or systemd-inhibit fallback)
is spawned/killed in the same action that flips state; widget is
signal 10, signal-refreshed (C17). Suspend suppression while ON is
accepted OQ17 semantics. Fixture-verified (`tests/caffeine-fixtures.sh`,
22/22); live compositor behaviour VERIFIED in Phase 1 (§13.2), widget
render + live bind REBOOT-REQUIRED (deploy/reload).

## C19. Inhibitor client fails closed

contract:inhibitor-fail-closed — if `$WAYLAND_DISPLAY` is unset, or no
inhibition mechanism can be started (C client unbuildable/absent and
no `systemd-inhibit`), `kox-caffeine on` must exit non-zero, leave
state `off`, spawn nothing, and say so on stderr. There is no state
in which the widget could show ON without a live holder: `status`
sweeps `on`-without-holder back to `off` before printing, and the
holder itself exits when its Wayland socket vanishes (C18's
no-orphan rule), which the next `status` then sweeps.

## C20. Terminal-visible privileged operations (v2.2-M amendment to C11)

contract:terminal-visible-ops — initiation of any action never
requires typing a shell command (C11 stands). Privileged
long-running operations (package install, system update, repo-search
install) execute inside a visible terminal window spawned by
`kox-run-visible`; that terminal is itself the confirm surface:
sudo/pacman prompt interactively (no `--noconfirm`, no askpass
detour on this path), output is live, and the window stays open
after completion. Background+notification progress for these paths
is retired (M2). `kox-confirm` (C16) is retained only for
logout/reboot/poweroff. Amendments to C11 are limited to this
surface; all other C11 reachability (keybind/menu/widget) stands.

## C21. Dispatch-level stubbing (harness isolation contract)

contract:dispatch-stubbing — any harness, audit, or fixture that
executes a real repo script MUST stub at the dispatch boundary:
PATH shims for every external actor the script can reach (pacman,
sudo, foot/kitty terminals, hyprctl mutators, fuzzel, notify-send,
and the `kox`/`kox-update-gui`/`kox-install-set` entry points
themselves). Setting `HOME` or other env overrides alone is
explicitly **insufficient** — env-scoping is not isolation (M1
incident: an env-scoped audit briefly started a real `kox update`
because the script resolved a sibling by absolute path, bypassing
PATH). Corollary for shipped scripts: mutating entry points are
resolved by bare name via PATH, never by sibling-absolute path
(`$SELF_DIR/kox` and kin are forbidden outside the askpass
self-reference). Every env var a script honours is exercised both
set and unset by its fixtures (default-path rule). Fixtures must
additionally prove containment: a hostile script attempting
absolute-sibling dispatch is detected, and live KOX-owned trees are
hash-snapshotted before/after suites (zero-residue rule).

contract:caffeine-state — `kox-caffeine` is the sole writer of the
caffeine state file (`$XDG_RUNTIME_DIR/kox/caffeine.state`:
`off|on` + since-epoch; ownership O-8); waybar's `custom/caffeine`
module renders it (C17). The *inhibit mechanism* (held Wayland/D-Bus
inhibitor vs hypridle listener flag-wrap) is fixed by the Phase 1
both-machines probe (`docs/v2.1-blueprint.md` §3.2), not by this
contract; whichever ships must suppress **both** the dim and lock
listeners, and its behaviour toward the suspend listener must be the
recorded Phase 1 decision. Toggling is identical via keybind, menu,
and widget click (C11); toggling off always releases the inhibitor /
clears the flag — there is no state where the widget shows off but an
inhibitor is held (asserted in Phase 3 tests).
