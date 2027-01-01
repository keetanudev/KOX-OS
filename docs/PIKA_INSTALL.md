# Pika Install Runbook (Phase 9)

Canonical update path for an existing PikaOS machine, the install sequence,
triage for the failures we have actually hit, and restore/rollback. Read with
`docs/PIKA_PORT.md` (decisions + VERIFIED/UNVERIFIED) and
`docs/PIKA_VERIFIED_NAMES.md` (every Debian name checked against Sid).

## Update / clone (canonical)

On the Pika machine, update the **existing** `~/KOX-OS` clone — do not use the
Phase 10 staged copy under `/var/tmp/kox-hotfix-phase10/` as the source of truth:

```bash
cd ~/KOX-OS
git fetch origin
git checkout pika-port
git pull --ff-only
```

Fresh clone instead (new machine):

```bash
git clone -b pika-port https://github.com/keetanudev/KOX-OS.git ~/KOX-OS
cd ~/KOX-OS
```

Optional cleanup of the Phase 10 staging directory, from the Pika side after
confirming the pull above worked:

```bash
rm -rf /var/tmp/kox-hotfix-phase10
```

## First run sequence

```bash
cd ~/KOX-OS

# 0. Evidence first (read-only, no sudo): paste ~/kox-pika-evidence.txt back.
bash scripts/pika-evidence.sh

# 1. Theoretical harness (fixtures + stubs only; no sudo/package manager).
bash tests/pika/run_all.sh

# 2. Installer dry-run (executes nothing, writes no log/state):
bash install.sh --dry-run
#    equivalent: KOX_INSTALL_DRY_RUN=1 ./install.sh

# 3. Offline variant if you want zero network extras (font/theme downloads
#    and source clones are skipped with warnings; apt still installs):
./install.sh --offline     # or KOX_OFFLINE=1 ./install.sh

# 4. Real install (interactive fresh-install prompt; from a terminal):
./install.sh

# 5. Verify:
bash .local/bin/kox doctor
bash .local/bin/kox update --dry-run
ls ~/.local/state/kox/     # install-<UTC>.log + install-<UTC>.json manifest
```

Stage order in a real run (I1–I3/I6): preflight gates (non-root, repo-root cwd,
sudo present, distro+branch printed, dpkg-lock probe, <2 GiB free-space warning)
→ package availability resolution → packages → timestamped config backup →
dotfiles deploy → shell/groups/system files → services (each unit verified to
exist first) → optional extras (Quickshell decision tree, ADW acquisition,
Nerd Font, Ndot font) → verify → manifest + summary. Non-zero exit only on
core failure (preflight gate, core package unavailable, apt transaction).

## What gets recorded where

| Artifact | Path |
|---|---|
| Tee log (real runs only) | `~/.local/state/kox/install-<UTC>.log` |
| Machine manifest (JSON: installed/skipped/failed, fallbacks, backups, distro, branch, git commit) | `~/.local/state/kox/install-<UTC>.json` |
| Pika config snapshot + `RESTORE-MANIFEST.txt` | `~/.config/kox-backups/<timestamp>/` |
| Whole-tree backup (every distro) | `~/.config-backup-<epoch>/` |
| Pika optional-package gaps (for doctor) | `~/.local/state/kox/pika-missing-optional.txt` |

Re-runs are idempotent: snapshots/logs get collision suffixes instead of
overwriting earlier ones, already-enabled services no-op, and the font/theme
acquisitions skip when their output is already in place and valid.

## Triage table

| Symptom | Meaning / check |
|---|---|
| `Core Pika package(s) are unavailable… Nothing was deployed yet.` | The I1/Phase-4 core gate working as designed. The message names the missing packages; compare against `docs/PIKA_VERIFIED_NAMES.md` and `apt-cache policy <name>` from the evidence file. Fix the map row or enable the providing repo, then re-run. Nothing was installed pre-gate. |
| `The dpkg lock is held…` | Another apt/pikman/dpkg process is running. Wait for it to finish, then re-run. Nothing else was attempted. |
| `Less than 2GB free…` | Warning only. Free space or expect the apt transaction to possibly fail; re-running after freeing space is safe (idempotent). |
| `Run the installer from the KOX repository root…` | `cd ~/KOX-OS` first. The gate accepts any cwd carrying `install.sh` + `.config/` + `.local/bin/`. |
| `Quickshell path: source build…` / `skip` | apt had no `quickshell` candidate. Source build needs meson deps resolvable and network (skipped under `--offline`). Skip is non-fatal: panels/lock degrade. Fallback chosen is recorded in the manifest (`fallbacks.quickshell`). |
| `ADW GTK3 acquisition failed…` | Both tarball and build paths failed (see log). Theme setting falls back to system default; record line `adw-gtk-theme (apt unavailable; adw acquisition failed)` lands in `pika-missing-optional.txt`. Check network/DNS to GitHub, then re-run. |
| `Rejected theme dir … missing gtk-3.0/gtk.css` | Source-only layout correctly refused (the Phase 10 bug). Should not happen for the release tarball or a real build; treat as a bug report with the log attached. |
| `pikman upgrade advertises no -y…` | The probed help advertised no assume-yes flag on this pikman build; the upgrade may prompt interactively. Flag support remains UNVERIFIED until the evidence file shows real `--help` output. |
| `not ported to Pika yet` from `kox-install-set` | Expected guard: package sets are pacman-only this phase. Install set members manually with apt-get. |
| Installer exits non-zero mid-run | The `[ FAIL ] Unexpected error on line …` line plus `Install log:` / `Install manifest:` paths are printed (ERR trap). Attach both files when reporting. Core failures are the only intended non-zero exits; optional extras warn and continue. |

## Restore / rollback

```bash
cd ~/KOX-OS
bash install.sh --restore ~/.config/kox-backups/<timestamp>   # explicit snapshot
bash install.sh --restore-latest                              # newest restorable snapshot
```

Restore semantics (printed by the tool itself):

- Only paths recorded in the snapshot’s `RESTORE-MANIFEST.txt` **and** under
  `.config/`, `.local/bin/`, or `.bash_profile` are copied back. Absolute,
  traversal (`../`), and out-of-root entries are refused (non-zero exit).
- **Limitation:** files newly introduced by KOX that were not in the snapshot
  remain in place but inert (unreferenced after restore). Restore removes no
  packages and disables no services.
- Snapshots taken before Phase 9 have no `RESTORE-MANIFEST.txt` and are refused
  by `--restore`; fall back to the whole-tree `~/.config-backup-<epoch>/` copy
  by hand (it contains `config/`, `bash_profile`, `local-bin/`).
- Code rollback: `git checkout arch-port && git branch -D pika-port`
  (add `git push origin --delete pika-port` only if you also want the remote
  branch gone). Config rollback afterwards is the restore above.

## Known limitations

- **package-sets GUI guarded/unported:** `kox-install-set` and
  `.local/share/kox/package-sets/*` remain pacman-only (Arch/Artix). On Pika the
  installer GUI exits with a clear “not ported to Pika yet” message before any
  pacman call; porting it to apt/pikman is deferred.
- **Restore semantics:** as above — snapshot-scoped, inert leftovers, no package
  or service reversal.
- **pikman `-y` unverified:** `kox update` probes `pikman upgrade --help` (and the
  flatpak equivalent) at runtime and never invents a flag; until the evidence
  file shows real help output, treat non-interactive pikman upgrades as
  UNVERIFIED. Flatpak refresh failure never aborts the dotfiles pull.
- **ADW acquisition:** tarball-first (SHA-256 checked when published), then a
  Meson source build; both need network unless the theme is already installed.
  `--offline` skips acquisition with a warning and records the skip.
- **Doctor:** `kox doctor` has the distro-aware `Packages` row only; the full
  Pika doctor matrix stays deferred until hardware evidence exists.
