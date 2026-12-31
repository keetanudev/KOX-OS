# Pika Port — What Changed, Decisions, and On-Hardware Testing

- **Branch:** `pika-port` (local only in this port; **not pushed** — pushing is ved's call)
- **Base:** `arch-port` at `a367af9cc346e37cdb7c520bc9f072b6638f55eb`
- **Commits:** Phase 0 `e6acb79` · Phase 1 branch created from `a367af9` (no commit) ·
  Phase 2 `51db450` · Phase 3 `1f4012c` · Phase 4 `e4f5bc4` · Phase 5 `817bbfe` · Phase 6 `5006f60`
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

**Phase 8 F4 ADW fallback:** verified neither `adw-gtk3-theme` nor `adw-gtk-theme`
exists in Debian Sid. The `adw-gtk-theme` map row is now
`adw-gtk3-theme|optional` with a fallback note: when apt offers neither name,
`install_pika_adw_gtk3_fallback()` shallow-clones
https://github.com/lassekongo83/adw-gtk3 and copies its theme dirs (those with
`index.theme`) into `~/.local/share/themes` — user-level only, no gsettings
changes. Clone/copy failure warns, records `adw-gtk-theme (apt unavailable; git
fallback failed)` in the missing-optional record, and continues; success clears
the adw line from that record. Re-runs skip the clone when the themes exist.

## VERIFIED vs UNVERIFIED

| Claim | Status | Evidence |
|---|---|---|
| Detection for pikaos/pika/debian/arch/ubuntu (+cachyos, artix) fixtures, incl. debian+pikman→pika, plain ubuntu→unsupported, artix marker precedence, override bypass | **VERIFIED** | `bash tests/pika/run_all.sh` → test_detect 16/0 |
| Cache miss→write, same-mtime hit, mtime-change re-detect, garbage-token rejection, side-effect-free sourcing, branch map | **VERIFIED** | test_detect cache trace `d1=arch h1=0 … d3=pika h3=0` |
| Pika dry-run plans: `-y` probed / bare+notice / apt-get fallback; contains pikman upgrade + `pull origin pika-port` + `install.sh`, no pacman; mock proves upgrade never executed | **VERIFIED** | test_update_dryrun pika cases (27/0 suite) |
| Arch dry-run plan byte-identical to Phase 0 golden; artix pacman + `main`; unsupported exits 1 with empty plan; env trigger; install stub never ran | **VERIFIED** | test_update_dryrun golden `diff` + marker absence |
| pika.map completeness (73 audited packages), 4-field shape, no unmappable core, seeded mappings, verify-on-target notes | **VERIFIED** | test_pkgmap 36/0 |
| `bash -n` clean on all 10 touched scripts | **VERIFIED** | run_all syntax section |
| shellcheck gate | **UNVERIFIED (not run)** | shellcheck not installed on the dev host; run_all reports `[skip]` honestly |
| install.sh Pika logic (apt selection/dedupe, core-missing gate rc=1, optional record file, snapshot contents, service enables + missing-unit warn, Quickshell apt/source/skip branches) | **VERIFIED (stubbed)** | Phase 4 sandbox runs with stubbed sudo/apt-cache/systemctl (outputs in port report; not part of committed harness) |
| Pika's exact os-release ID; `pikman upgrade` flag names/behaviour; whether pikman covers Flatpaks | **UNVERIFIED** | needs hardware: `cat /etc/os-release`, `pikman upgrade --help` |
| apt availability + exact names on target (hypr* stack, `xdg-desktop-portal-hyprland`, gir typelib names, firefox vs firefox-esr, adw-gtk-theme, cliphist, …) | **UNVERIFIED** | needs `apt-cache policy` on target (commands below) |
| Quickshell apt candidate / source-build deps + upstream build commands on target | **UNVERIFIED** | needs target build attempt; tree labels path |
| Nerd Font tarball URL/contents; service unit names + enable semantics; bluetooth AutoEnable on Debian layout | **UNVERIFIED** | needs target install + `systemctl status` |
| Deployed Hyprland session actually boots/games well on Pika; TTY1 autologin vs Pika's display manager/session defaults | **UNVERIFIED** | needs login test on hardware |
| Full Pika doctor matrix | **NOT IMPLEMENTED (deferred)** | only the Packages row exists (Phase 5) |

## Exact on-hardware test commands for ved

The `pika-port` branch currently exists only on the dev Arch box (this port never
pushed). First publish it yourself, then clone on the Pika machine:

```bash
# --- on the dev Arch box (ved only; the port agent did not push) ---
cd ~/KOX-OS
git push -u origin pika-port
git remote -v   # origin = https://github.com/keetanudev/KOX-OS.git

# --- on PikaOS hardware ---
git clone -b pika-port https://github.com/keetanudev/KOX-OS.git ~/KOX-OS
cd ~/KOX-OS

# 1. Ground truth about the target (paste back into the port thread):
cat /etc/os-release
command -v pikman apt-get apt-cache systemctl
pikman upgrade --help 2>&1 | head -40        # does it advertise -y/--yes/--assume-yes?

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

# 5. Installer dry-run (file plan only), then the real Pika install:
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

## Open questions (need ved / hardware answers)

1. **pikman absent on a pika-detected system:** update falls back to apt-get
   (`update && full-upgrade -y`) with a notice. Intended, or should it hard-fail?
2. **pikman on hardware:** exact `pikman upgrade --help` flags? Does `pikman upgrade`
   also update Flatpaks (currently no flatpak step exists)?
3. **Pika os-release ID:** `pika`, `pikaos`, something else? (Name-match + pikman
   heuristic cover all three; confirm with `cat /etc/os-release`.)
4. **`kox-install-set` / package-sets** still assume pacman. Port that GUI to
   apt/pikman as a follow-up, or leave Arch-only with a clear distro guard?
5. **Cache limitation:** distro cache keys on os-release mtime only. Acceptable, or
   should pikman presence join the key (e.g. clear cache when pikman appears)?
6. **sddm/papirus intent:** sddm is mapped-but-skipped (KOX today uses TTY1 autologin);
   papirus is optional-auto-install. Confirm both against Pika's session defaults.
7. **`ttf-nerd-fonts-symbols`** is optional/unmapped (warns, recorded). Is the
   JetBrainsMono Nerd download enough glyph coverage, or is a Debian symbols font needed?
8. **Quickshell source path:** if apt has no candidate on target, do the listed build
   deps + `quickshells/quickshell` CMake flow build cleanly? (Currently UNVERIFIED.)
9. **Full Pika doctor matrix (deferred):** which of the 20 `tests/check.sh` rows need
   Pika variants (services, portals, fonts, missing-optional record, …) and in which phase?
10. **Unconfirmed Debian names to eyeball in step 4:** `gir1.2-gtklayershell-0.1`,
    `adw-gtk-theme`, `firefox` (vs `-esr`), `cliphist`, `hyprpicker`, `wf-recorder`.
