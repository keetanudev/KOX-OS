# Pika Port — What Changed, Decisions, and On-Hardware Testing

- **Branch:** `pika-port` (pushed: `origin/pika-port`; Phase 10 @ `12b6170`, Phase 9 on top)
- **Base:** `arch-port` at `a367af9cc346e37cdb7c520bc9f072b6638f55eb`
- **Commits:** Phase 0 `e6acb79` · Phase 1 branch created from `a367af9` (no commit) ·
  Phase 2 `51db450` · Phase 3 `1f4012c` · Phase 4 `e4f5bc4` · Phase 5 `817bbfe` · Phase 6 `5006f60` ·
  Phase 7 `ff2f97d` · Phase 8 F1 `efffae3` F2 `28c289d` F3 `3f79231` F4 `6471c43` F6 `250d6ea` F5 `cb76392` F8 `71d1eee` ·
  Phase 10 H1 `c0dbf60` H2 `5b99d55` H3 `c09bee2` H4 `a952001` H5 `12b6170` ·
  Phase 9 I10 `4a2405c` I1 `38a4209` I2 `a6c33ac` I3 `3cb62a7` I4 `b493adc` I5 `1b5f0db` I6 `75e324a` I7 `d17b3e5`
- **Audit:** `docs/PIKA_PORT_AUDIT.md` (+ golden evidence in `docs/audit/`)
- **Safety:** all verification here was theoretical (fixtures + PATH mocks + dry-run).
  A claim is **VERIFIED** only where its command + output are shown in the port report /
  `bash tests/pika/run_all.sh`. Everything needing Pika hardware is **UNVERIFIED**.

## What changed and why

| Phase | Change |
|---|---|
| 0 | Audit of `arch-port`: located `.local/bin/kox` (`cmd_update`, `cmd_doctor`), `install.sh`, the exact `sudo pacman -Syu --noconfirm`, the 57+8+7 package arrays (+ literal `plymouth`), artix→`main` / arch→`arch-port` mapping, the ff-only pull flow, and the os-release detector. Captured a mocked pre-refactor golden trace. |
| 2 | New shared `lib/distro.sh`: `kox_detect_distro()` (pika\|arch\|artix\|unsupported) + `kox_update_branch()` (pika→pika-port, arch→arch-port, artix→main). Env-overridable fixtures, mtime cache, side-effect-free sourcing. |
| 3 | `kox update` is distro-aware: pikman (probed flag) or apt-get fallback on Pika; byte-identical pacman on Arch/Artix; exit 1 on unsupported (never apt). Added `--dry-run` / `KOX_UPDATE_DRY_RUN=1` ([dry-run] plan, executes nothing, exit 0). |
| 4 | `packages/pika.map` (arch\|deb\|tier\|note, 80 rows) + `install.sh` Pika path: `apt-get update` → `apt-cache policy` checks → `apt-get install -y` (core missing fails loudly; optional missing warns + is recorded for doctor). Quickshell apt→source→skip tree; JetBrains Mono apt + Nerd Font download fallback; existence-verified service enables; relative-path config snapshot before deploy; Arch-only AUR/plymouth steps skipped. |
| 5 | `kox doctor` gains one distro-aware `Packages` row (pacman on Arch/Artix; pikman/apt-get on Pika). All other checks unchanged. **The full Pika doctor matrix is DEFERRED** (see Open questions). |
| 6 | `tests/pika/` harness: os-release/artix fixtures, flag/no-flag mock pikman, detection + cache tests, update dry-run tests incl. byte-exact arch golden diff, package-map completeness tests, `run_all.sh` (suites + `bash -n` + shellcheck-if-present). |

## Decision log

1. **pikman for update, apt-get for install.** `kox update` prefers the distro's own
   tool (`pikman upgrade`, flag probed from `pikman upgrade --help` in the order
   `-y`, `--yes`, `--assume-yes`; no invented flag when unadvertised). **Phase 8 F1:
   pikman is invoked bare, never via sudo** — Pika's wiki states sudo is not required
   for pikman and should not be invoked with it because pikman self-authenticates
   (https://wiki.pika-os.com/en/custom-utils-wiki/pikman-manager-cli). sudo remains
   on the apt-get fallback below and on all arch/artix paths. `install.sh`
   deliberately uses apt-get because `apt-get install -y` + `apt-cache policy` give a
   deterministic non-interactive contract that pikman's install path has not been
   verified to offer. When pikman is absent on a pika-detected system, update falls
   back to `apt-get update && apt-get full-upgrade -y` with a printed notice (Q1).
2. **Detection order + Debian heuristic.** artix-release marker → pika token in
   ID/ID_LIKE → Debian-family token + pikman on PATH → artix → arch/cachyos →
   unsupported. The spec's "ID_LIKE contains debian" is implemented as a debian
   *token in ID or ID_LIKE* because a real Debian os-release leaves ID_LIKE empty
   (`ID=debian`); a stock Debian/Ubuntu box without pikman is never classified pika.
   Pika's exact os-release ID remains UNVERIFIED; the pikman heuristic covers it.
3. **Cache design.** `${XDG_CACHE_HOME:-$HOME/.cache}/kox/distro` stores
   `"<distro> <os-release-mtime> <pikman-present:0|1>"` (Phase 8 F3), written
   atomically (temp + mv), re-detected on any component change, on miss, or on an
   unparseable/old-format cache line. `KOX_DISTRO_OVERRIDE` bypasses the cache entirely.
   Remaining by-design limitation: a same-mtime os-release *content* change alone is
   still served from cache (mtime is the change signal). Installing/removing pikman
   now invalidates immediately via the third component — pinned by the toggle test.
4. **Fast-forward only, abort before deploy.** Preserved from the audit exactly:
   dirty-tree guard → package upgrade → checkout/fetch branch → `git pull --ff-only
   origin <branch>` → `install.sh`. Any pull failure aborts before `install.sh`;
   exit codes propagate; output style unchanged. In `--dry-run` the read-only
   `pikman upgrade --help` probe still runs (so the plan shows the real flag) while
   every state-changing command is only printed; `verify_animations` (which can
   `hyprctl reload`) is skipped in dry-run.
5. **Backups: snapshot + whole-tree.** On Pika, before deploy overwrites anything,
   `backup_pika_existing_configs()` copies each to-be-overwritten `.config` entry,
   `.local/bin` entry, and `.bash_profile` to `~/.config/kox-backups/<timestamp>/`
   preserving relative paths (collision-suffixed). The pre-existing whole-`~/.config`
   backup to `~/.config-backup-<epoch>` still runs on every distro as a second net.
   Nothing is deleted without one of these backups; re-runs are idempotent
   (apt-get already-installed, font/service presence checks, timestamped snapshots).
6. **Quickshell never fails the install.** apt candidate → install; else source-build
   only if *all* listed build deps resolve (labelled UNVERIFIED, `quickshells/quickshell`
   CMake flow); else warn + skip. The chosen path is always labelled in output.
7. **Doctor minimalism.** Phase 5 adds only the Packages row. The 20-row
   `tests/check.sh doctor` matrix is untouched; authoring Pika rows for it is deferred (Q9).
8. **Seeded extras & SDDM.** `papirus-icon-theme`/`sddm` do not exist anywhere in the
   current tree (current login is TTY1 autologin, not SDDM), so their rows are extras:
   papirus = optional (installs if apt offers it), sddm = skip (mapped, never
   auto-installed) pending ved's display-manager intent (Q6). `base-devel` maps to
   `build-essential` as a skip row used only by the Quickshell source path.
9. **Out of scope, deliberately:** `.local/share/kox/package-sets/*` +
   `kox-install-set` still hard-code pacman (`pacman -Si`, `sudo pacman -S --needed`).
   Porting that GUI is a follow-up (Q4). Phase 8 F6 adds a Flatpak refresh step
   (`pikman --flatpak update`, probed flag, bare) after the pikman upgrade; its
   failure warns and continues — it never aborts the dotfiles pull.

**Phase 8 F2 symbols-font audit (2026-12-31):** grepped waybar/quickshell/fuzzel
(plus hypr/mako/foot configs, pickers, and `kox-panel`) for font-family references.
Every hit names `JetBrainsMono Nerd Font` (waybar `style.css`, quickshell `lock.qml`,
fuzzel inis, hyprlock, mako, foot, `kox-panel`); **no config references
`Symbols Nerd Font` or any Symbols-only family**. Conclusion per the F2 rule:
JetBrainsMono Nerd Font alone suffices, so the fallback keeps fetching only
`JetBrainsMono.tar.xz` and does **not** add the `NerdFontsSymbolsOnly.tar.xz`
download. The `ttf-nerd-fonts-symbols` map row stays optional/unmapped (warns +
recorded) and is documented as not-referenced rather than needed.

**Phase 8 F4 ADW fallback (superseded by Phase 9 I10):** verified neither
`adw-gtk3-theme` nor `adw-gtk-theme` exists in Debian Sid. The original F4
clone-copy path was wrong — upstream `lasseKongo83/adw-gtk3` is source-only.
**I10 replaces it:** prefer the latest-release tarball
(`adw-gtk3v*.tar.xz` via the GitHub releases API, SHA-256-verified when a digest
is published), extract + validate (`index.theme` **and** `gtk-3.0/gtk.css` per
theme dir); on tarball failure fall back to a shallow-clone Meson build
(`meson`+`ninja`+`sassc`) copying the *built* dirs under the same validation;
else warn + skip + record. User-level only, no gsettings changes. The map row
is `skip` for apt with an acquisition note (see `docs/PIKA_INSTALL.md` in I8).

## VERIFIED vs UNVERIFIED

| Claim | Status | Evidence |
|---|---|---|
| Detection for pikaos/pika/debian/arch/ubuntu (+cachyos, artix) fixtures, incl. debian+pikman→pika, plain ubuntu→unsupported, artix marker precedence, override bypass | **VERIFIED** | `bash tests/pika/run_all.sh` → test_detect 18/0 |
| Cache miss→write, same-mtime hit, mtime-change re-detect, garbage-token rejection, pikman-toggle invalidation, old-format rejection, side-effect-free sourcing, branch map | **VERIFIED** | test_detect cache + toggle traces |
| Pika dry-run plans: `-y` probed / bare+notice / apt-get fallback; pikman upgrade + `--flatpak update` + `pull origin pika-port` + `install.sh`, no pacman, no sudo-pikman; mocks prove neither executed | **VERIFIED** | test_update_dryrun pika cases (38/0 suite) |
| Arch dry-run plan byte-identical to Phase 0 golden; artix pacman + `main`; unsupported exits 1 with empty plan; env trigger; install stub never ran | **VERIFIED** | test_update_dryrun golden `diff` + marker absence |
| pika.map completeness (73 audited packages), 4-field shape, no unmappable core, seeded + H1/H3 corrected mappings, verify-on-target notes | **VERIFIED** | test_pkgmap 41/0 |
| Every core deb token doc-verified in `PIKA_VERIFIED_NAMES.md`; same-name core tokens carry `verified-same` (29) | **VERIFIED** | test_pkgmap_verified 5/0 |
| `bash -n` clean on all 17 touched scripts | **VERIFIED** | run_all syntax section |
| shellcheck gate | **UNVERIFIED (not run)** | shellcheck not installed on the dev host; run_all reports `[skip]` honestly |
| install.sh Pika logic (apt selection/dedupe, core-missing gate rc=1, optional record file, snapshot contents, service enables + missing-unit warn, Quickshell apt/source/skip branches) | **VERIFIED (stubbed)** | committed `tests/pika/test_install.sh` (72/0) + earlier sandbox runs |
| Phase 9 installer finalization: preflight gates, tee log + JSON manifest, fixed order, installer dry-run plan, guarded restore, summary | **VERIFIED (stubbed)** | test_install 72/0 (happy/core-gate/idempotency/dry-run/restore/root/unsupported/offline cases) |
| I10 ADW acquisition: tarball sha-verified success, build fallback, both-fail skip+record, source-only layout rejection | **VERIFIED (stubbed)** | test_install adw cases against real-upstream source-only fixtures |
| `kox-install-set` Pika guard (no pacman on Pika; arch pass-through unchanged) | **VERIFIED (stubbed)** | test_package_sets_guard 4/0 |
| PikaOS 4 os-release `ID=pika`, codename `nest` | **VERIFIED (source)** | issue #2772 body fetched 2026-12-31 (see Phase 8 facts) |
| `pikman upgrade` flag names/behaviour on hardware; whether pikman covers Flatpaks | **UNVERIFIED** | needs hardware `pikman upgrade --help` via evidence file |
| Deb names vs Sid (all 63) | **VERIFIED (source)** | Madison sweep in `docs/PIKA_VERIFIED_NAMES.md` |
| Pika-repo availability of those names on target | **UNVERIFIED** | needs `apt-cache policy` on target (evidence file) |
| Quickshell apt candidate / source-build deps + upstream build commands on target | **UNVERIFIED** | needs target build attempt; tree labels path |
| Nerd Font tarball URL/contents; service unit names + enable semantics; bluetooth AutoEnable on Debian layout | **UNVERIFIED** | needs target install + `systemctl status` |
| Deployed Hyprland session actually boots/games well on Pika; TTY1 autologin vs Pika's display manager/session defaults | **UNVERIFIED** | needs login test on hardware |
| Full Pika doctor matrix | **NOT IMPLEMENTED (deferred)** | only the Packages row exists (Phase 5) |

## Exact on-hardware test commands for ved

The `pika-port` branch is pushed (`origin/pika-port`). The canonical hardware
runbook is `docs/PIKA_INSTALL.md` (pull the existing `~/KOX-OS` clone
ff-only; the Phase 10 `/var/tmp` staging copy is not the update path).
Reference command sequence:

```bash
# --- on PikaOS hardware (existing clone) ---
cd ~/KOX-OS
git fetch origin && git checkout pika-port && git pull --ff-only
# fresh machine instead: git clone -b pika-port https://github.com/keetanudev/KOX-OS.git ~/KOX-OS

# 1. Ground truth about the target (paste back into the port thread):
bash scripts/pika-evidence.sh               # writes ~/kox-pika-evidence.txt (read-only, no sudo)
cat ~/kox-pika-evidence.txt                 # then paste this file back
cat /etc/os-release
command -v pikman apt-get apt-cache systemctl
pikman upgrade --help 2>&1 | head -40        # does it advertise -y/--yes/--assume-yes?
pikman --flatpak update --help 2>&1 | head -40

# 2. Theoretical harness (no sudo, no network, stubs only):
bash tests/pika/run_all.sh                  # expect RESULT: PASS (shellcheck may skip)

# 3. Dry-run update plans (execute nothing):
bash .local/bin/kox update --dry-run        # expect pikman/apt plan + pull origin pika-port, NO pacman
KOX_DISTRO_OVERRIDE=unsupported bash .local/bin/kox update --dry-run; echo "rc=$?"   # expect rc=1

# 4. Which core packages does apt actually offer? (read-only)
sudo apt-get update
awk -F'|' '$3=="core"{print $2}' packages/pika.map | tr ' ' '\n' | sort -u | while read -r p; do
  printf '%-28s ' "$p"; apt-cache policy "$p" | awk '/Candidate:/{print $2}'
done
apt-cache policy quickshell                 # candidate? (none)? -> selects apt vs source path

# 5. Installer dry-run (executes nothing), then the real Pika install:
bash install.sh --dry-run
./install.sh                                # watch for the labelled Quickshell path + snapshot path

# 6. Post-install checks:
ls -la ~/.config/kox-backups/ ~/.config-backup-* 2>/dev/null
cat ~/.local/state/kox/pika-missing-optional.txt 2>/dev/null   # recorded optional gaps for doctor
bash .local/bin/kox doctor                  # expect a Packages row (pikman/apt-get)
systemctl is-enabled NetworkManager bluetooth; systemctl --user is-enabled pipewire.service pipewire-pulse.service wireplumber.service
fc-list | grep -i jetbrains | head
bash .local/bin/kox update --dry-run        # re-check the plan after install
bash .local/bin/kox update                  # real update when ready (pikman path)
```

Notes: step 5's `./install.sh` is the first *real* execution of the Pika path — read the
printed Quickshell path label and the `~/.config/kox-backups/<timestamp>/` snapshot line
before letting it deploy over Pika's preconfigured Hyprland. If a core package shows
`Candidate: (none)` in step 4, fix `packages/pika.map` first; the installer will (by
design) fail loudly on core gaps instead of guessing.

## Rollback

Code rollback only (deployed configs/backups are never auto-deleted):

```bash
cd ~/KOX-OS
git checkout arch-port
git branch -D pika-port            # delete the local port branch
# if you pushed it: git push origin --delete pika-port
```

To restore pre-KOX Pika configuration afterwards, copy back from the newest
`~/.config/kox-backups/<timestamp>/` snapshot (relative paths preserved) and/or the
whole-tree `~/.config-backup-<epoch>/` backup from the same run, then re-run the
Pika-default restore for your session.

## Phase 8 pre-flight addendum (F1–F9)

Locked answers applied (no re-approval needed):

- **Q1:** keep the apt-get fallback when pikman is absent (loud notice + recorded).
- **Q3:** primary detection is a `pika` token in `ID`/`ID_LIKE`; the Debian+pikman
  heuristic is the fallback. `lib/distro.sh` already orders it this way (artix marker →
  pika token → debian+pikman → artix/arch).
- **Q4:** package-sets GUI stays pacman-only this phase, now **guarded on Pika**.
- **Q6:** sddm stays `skip`; papirus stays `optional`.
- **Q8:** Quickshell apt branch expected to win (Sid `0.3.2-1`); source/skip remain fallbacks.
- **Q9:** full doctor matrix stays deferred until hardware evidence.
- **Q10:** firefox (not `-esr`), cliphist, `gir1.2-gtklayershell-0.1` confirmed in Sid.

Changes:

- **F1 (no sudo for pikman):** `kox update` runs bare `pikman upgrade [flag]`; sudo
  remains on the apt-get fallback and all arch/artix paths. Rationale (Pika wiki):
  pikman self-authenticates and sudo should not wrap it.
- **F2 (fonts):** audit found only `JetBrainsMono Nerd Font` references (9 files),
  zero Symbols-only families, so no `NerdFontsSymbolsOnly` fetch is added.
- **F3 (cache):** cache line is now three fields
  `"<distro> <mtime> <pikman-present:0|1>"`; any component change or old/garbage
  format re-detects.
- **F4/I10 (ADW theme):** both `adw-gtk3-theme` and `adw-gtk-theme` are absent from
  Debian Sid (Madison empty). Acquisition is tarball-first
  (`adw-gtk3v*.tar.xz`, validated), then a Meson source build, else warn+skip+record
  — no gsettings changes (see the I10 note above).
- **F5 (guard + facts):** `kox-install-set` exits 1 with
  `not ported to Pika yet ...` before any pacman call on Pika
  (`KOX_DISTRO_OVERRIDE=pika`, pika os-release token, or debian+pikman). **Known
  limitation:** the package-sets GUI and `.local/share/kox/package-sets/*` remain
  pacman-only (Arch/Artix); an apt/pikman port is deferred. Covered by
  `tests/pika/test_package_sets_guard.sh`.
- **F6 (Flatpak):** after the pikman upgrade, bare
  `pikman --flatpak update [flag]` runs (Flatpak uses `update`, not `upgrade`); its
  failure only warns and the dotfiles pull still proceeds. The apt-get fallback path
  loudly skips Flatpak (no pikman).
- **F7 (shellcheck):** not installed on the dev host; `tests/pika/run_all.sh` reports
  the skip honestly. No blanket disables were added.
- **F8 (evidence):** `scripts/pika-evidence.sh` is a read-only, sudo-free collector
  that writes `~/kox-pika-evidence.txt` (override with `KOX_PIKA_EVIDENCE_OUT`); it
  records os-release, pikman version + upgrade/flatpak help, apt-cache policy for the
  16 named packages, system + user unit-file listings, and Nerd-font matches, then
  prints a summary. Verified under stubs (`test_evidence.sh`, 39 checks) and against
  the dev host's real read-only tooling with output redirected to `/tmp`.
- **Phase 10 H5 (GTK theme):** no static `gtk-theme-name` setting ships in the pika
  configs (`gtk-3.0/settings.ini` is written by the picker at apply time); the picker
  default `cachy-dark` already resolves to `adw-gtk3-dark`. **Divergence (pika-port
  only):** the seven kox-theme entries whose Arch GTK themes are absent from Sid
  (Ant-Dracula/Nordic/Orchis/Materia/catppuccin-mocha/Tokyonight/Everforest) now also
  resolve to `adw-gtk3-dark` (installed by the F4 fallback), keeping their accent,
  wallpaper, and border identity. Arch/Artix theme tables untouched. Recorded as open
  question: whether per-theme GTK identity should return if Sid gains those themes.

### Upstream source facts (cited; re-checked from this environment where noted)

PikaOS 4 identity — the issue quotes the real `/etc/os-release`:

```text
PRETTY_NAME="PikaOS 4"
NAME="PikaOS"
VERSION_ID="4"
VERSION_CODENAME=nest
ID=pika
ID_LIKE=debian
DEBIAN_CODENAME=sid
```

Source: https://github.com/AvengeMedia/DankMaterialShell/issues/2772 (the repo now
redirects to https://github.com/duxlabs-dev/dux-shell/issues/2772; fetched 2026-12-31,
content confirmed). This validates the primary `ID=pika` detector.

Debian Sid package facts re-queried via the plain Madison text API
(`https://qa.debian.org/madison.php?package=<name>&text=on`, 2026-12-31;
`packages.debian.org` itself was behind a JS challenge for the agent fetch):

| Package | Sid version returned |
|---|---|
| `quickshell` | `0.3.2-1` (also forky; trixie-backports `0.3.0-1~bpo13+1`) |
| `cliphist` | `0.5.0-1` |
| `gir1.2-gtklayershell-0.1` | `0.10.1-1` |
| `firefox` | `162.0.2-1` (amd64/arm64/i386/…; `162.0-1` armhf) |
| `fastfetch` | `2.71.0+dfsg-1` |
| `wf-recorder` | `0.6.0-1.1` |
| `xdg-desktop-portal-hyprland` | `1.5.0-2` |
| `adw-gtk3-theme` | **no package** (empty Madison result) |
| `adw-gtk-theme` | **no package** (empty Madison result) |

Pikman no-sudo + Flatpak-separate behaviour is per the Pika wiki
https://wiki.pika-os.com/en/custom-utils-wiki/pikman-manager-cli (the agent's fetch
returned no body, so this remains a human-supplied/locked source fact; confirm the
exact flags on hardware with `pikman upgrade --help` and `pikman --flatpak update --help`).

## Phase 9 installer finalization (I1–I10)

Phase 9 was skipped before the first hardware run; Phase 10 landed directly on
Phase 8. This section is created by the Phase 9 run (no earlier Phase 9 existed).

- **I10 ADW acquisition (done first, coupled to H5):** the F4 clone-copy could not
  install a working theme because upstream `lasseKongo83/adw-gtk3` is source-only.
  Acquisition is now tarball-first — resolve the latest GitHub release
  (https://github.com/lassekongo83/adw-gtk3/releases/latest; asset
  `adw-gtk3v*.tar.xz`, currently v6.5 per the release page linked from the repo
  README at https://github.com/lassekongo83/adw-gtk3), verify the published
  SHA-256 digest when present, extract, and validate every theme dir
  (`index.theme` **and** `gtk-3.0/gtk.css`). Tarball failure falls back to a
  shallow-clone Meson build (`meson`+`ninja`+`sassc`) copying the *built* dirs
  under the same validation; otherwise warn + skip + record. No gsettings.
- **I1 gates:** non-root, sudo present, repo-root cwd, distro+branch printed,
  Pika dpkg-lock probe (early refusal), <2 GiB free-space warning, `--offline`.
  All availability resolution still precedes installs (core gate preserved).
- **I2 journal:** real runs tee to `~/.local/state/kox/install-<UTC>.log` with a
  JSON manifest (installed/skipped/failed, fallbacks, backups, distro, branch,
  git commit); `die`/ERR record failures and print log+manifest paths.
- **I3 order:** gates → availability → packages → timestamped backup → dotfiles
  → services → optional extras → summary; collision-safe snapshots/logs.
- **I4 dry-run:** `--dry-run`/`KOX_INSTALL_DRY_RUN=1` prints `[dry-run]` package
  plan lines and executes nothing (legacy tree-plan format unchanged).
- **I5 restore:** `--restore <dir>` / `--restore-latest` copy recorded snapshot
  targets back under allowlisted roots only (traversal/absolute refused);
  KOX-introduced files remain inert; no package/service reversal.
- **I6 summary:** counts, chosen fallbacks, backup/log pointers, next steps.
- **I7 tests:** `tests/pika/test_install.sh` (72 checks) wired into `run_all.sh`.
- **I8 docs:** `docs/PIKA_INSTALL.md` is the hardware runbook (canonical
  `git pull --ff-only` on the existing clone; `/var/tmp/kox-hotfix-phase10`
  staging is superseded — optional Pika-side cleanup `rm -rf` that path).

**Row-count bookkeeping (73 Arch rows → 63 verified deb names):** the map has
80 data rows = 73 audited Arch packages (57 common + 8 OpenRC + 7 AUR themes +
literal `plymouth`) + 7 seeded extras (`base-devel`, `pavucontrol`, `curl`,
`wget`, `papirus-icon-theme`, `noto-fonts-emoji`, `sddm`). 20 rows are `skip`
(8 OpenRC splits, 7 AUR themes, `plymouth`, Quickshell decision-tree row, seeded
`sddm`/`base-devel`, and the ADW apt row) and never apt-install. The remaining
60 core/optional rows expand multi-token splits (`gtk3`, `gtk-layer-shell`,
`dconf`, `libnotify`: +4 tokens), drop the token-less symbols row, and dedupe
`bluez` (from `bluez` + `bluez-utils`) to **62 unique deb tokens** (45 core).
`docs/PIKA_VERIFIED_NAMES.md` lists those 62 plus the absent `adw-gtk3-theme`
row = **63 rows**.

## Open questions (need ved / hardware answers)

> Phase 8 status: Q1/Q3/Q4/Q6/Q8/Q9/Q10 are **locked** (see addendum). Q2 and Q5 are
> partly resolved by F6/F3; remaining hardware unknowns are renumbered at the end.

1. ~~pikman absent fallback?~~ **LOCKED Q1:** keep apt-get fallback with loud notice.
2. **pikman on hardware (still open):** exact `pikman upgrade --help` and
   `pikman --flatpak update --help` flags? F1/F6 assume self-auth + bare invocation and
   probe flags; Flatpak step now exists (F6) but its real output is UNVERIFIED.
3. ~~Pika os-release ID?~~ **LOCKED Q3:** `ID=pika`, codename `nest`, `ID_LIKE=debian`,
   `DEBIAN_CODENAME=sid` (source-confirmed via issue #2772).
4. ~~package-sets guard?~~ **LOCKED Q4:** guard added (F5); full apt/pikman port deferred.
5. ~~cache pikman component?~~ **DONE F3:** cache now includes `pikman-present`.
6. ~~sddm/papirus?~~ **LOCKED Q6:** sddm skip, papirus optional.
7. **Symbols font (resolved by F2 audit):** no config references Symbols-only families;
   JetBrainsMono Nerd alone is referenced. Re-open only if a glyph shows as a box on hardware.
8. **Quickshell source path (still open):** apt `0.3.2-1` expected to win; if the source
   fallback is ever needed, verify the build deps + `quickshells/quickshell` CMake flow.
9. **Full Pika doctor matrix (deferred, LOCKED Q9):** author Pika variants only after
   hardware evidence (services, portals, fonts, missing-optional record, flatpak state).
10. ~~Debian names?~~ **LOCKED Q10 + Madison-confirmed:** firefox (not -esr), cliphist
    `0.5.0-1`, `gir1.2-gtklayershell-0.1` `0.10.1-1`; `hyprpicker` still worth an
    `apt-cache policy` eyeball on target.
11. **NEW (Phase 8):** does `pikman --flatpak update` exist with that exact argv on the
    shipped pikman version, and does it self-authenticate without sudo? (Wiki says yes;
    UNVERIFIED on hardware.)
12. **NEW (Phase 8):** ADW git fallback theme dir layout after clone — does upstream
    still ship `adw-gtk3/` + `adw-gtk3-dark/` with `index.theme` at the repo root? The
    installer copies every root dir containing `index.theme`, so layout drift degrades
    to a warn rather than failing, but confirm on target.
13. **NEW (Phase 8):** real `apt-cache policy` output for the full core list and the
    F8 evidence file — paste `~/kox-pika-evidence.txt` back after the first hardware run.
