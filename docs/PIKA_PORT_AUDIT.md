# Pika Port — Phase 0 Audit

- **Date:** 2026-12-31
- **Audited ref:** `arch-port` HEAD `a367af9cc346e37cdb7c520bc9f072b6638f55eb`
  (`git pull --ff-only` reported *Already up to date*; remote reachable.)
- **Working repo:** `/home/ved/KOX-OS` (the harness's default working directory
  `~/Documents/Default Project` is empty and is **not** the KOX repo).
- **Remote:** `origin  https://github.com/keetanudev/KOX-OS.git` (fetch+push; no push performed).
- **Host doing the audit:** ved's Arch box, `ID=arch`, no `/etc/artix-release`,
  real `/usr/bin/{pacman,sudo,git,hyprctl}` present. No real `sudo`/`pacman` was
  run during the audit; the golden trace below used PATH mocks.

This audit grounds the `pika-port` work. Everything here is read-only evidence
except the throwaway mock run under `/tmp/opencode/kox-golden`.

---

## 1. Located entry points

| Item | Path | Evidence |
|---|---|---|
| `kox` CLI entrypoint | `.local/bin/kox` (915 lines, bash, `set -u` only) | also symlink `.local/bin/k-ox -> kox` |
| `update` subcommand | `cmd_update()` in `.local/bin/kox` lines **568–684**; dispatched at line 896 | `update) cmd_update "$@"` |
| `doctor` subcommand | `cmd_doctor()` lines **239–258**; dispatched at line 908 | runs 4 checks only |
| Rich doctor runner | `tests/check.sh doctor` (842 lines, 20 rows) rendered by `.local/bin/kox-doctor-gui` | separate surface from `kox doctor` |
| Installer | `install.sh` (2424 lines, `set -Eeuo pipefail`); entry guard at lines 2421–2424 | `main()` at 2384 |
| Installer package step | `install_packages()` lines **688–738**; pacman at **696** | preflight pacman requirement line **641** |
| Shared lib dir (pre-existing) | `.local/share/kox/lib/{changes,rollback}.sh` | **no top-level `lib/` exists yet** |
| Package map dir (new) | `packages/` does **not** exist yet | created in Phase 4 |

`kox-update-gui` is only a terminal wrapper: `exec kox-run-visible "Update" "$KOX_BIN" update`,
so it inherits any change to `cmd_update`. No other code calls `detect_distro`
or the branch constants (repo-wide grep).

---

## 2. Verbatim: current pacman invocation

`.local/bin/kox`, inside `cmd_update()` (line 633–638):

```bash
    printf '\n  %sUpdating System Packages...%s\n' "$BOLD$CYAN" "$RESET"
    if ! sudo pacman -Syu --noconfirm; then
        printf '\n  %skox:%s system update failed; dotfiles not updated.\n' \
            "$RED" "$RESET" >&2
        return 1
    fi
```

Pre-flight hard requirement (lines 584–588) — note it requires `pacman`
**before** distro detection:

```bash
    if ! command -v pacman >/dev/null 2>&1; then
        printf '\n  %skox:%s pacman is required for updates.\n' \
            "$RED" "$RESET" >&2
        return 1
    fi
```

Installer pacman calls (`install.sh`):

- line 641: `command -v pacman ... || die "pacman is required but was not found."`
- line 696: `sudo pacman -S --needed --noconfirm "${PACKAGES[@]}"`
- line 725: `pacman -Q "$required"` (critical-session verification)
- line 747: `pacman -Q "$pkg"` (optional AUR-theme detection)
- line 1968: `sudo pacman -S --needed --noconfirm plymouth` (already gated Arch-only)

`scripts/remove-plymouth.sh` also calls `pacman -Q` / `pacman -Rns` but is a
standalone Arch-only removal helper outside the update/install path.

---

## 3. Verbatim: branch + git-pull logic (what branch/remote it targets today)

Branch constants (`.local/bin/kox` lines 16–20):

```bash
# One tree, two lines: `main` is Artix/OpenRC, `arch-port` is Arch/CachyOS
# with systemd. `kox update` must pull the branch that matches the running
# distro; pulling the other one would deploy the wrong service model.
KOX_BRANCH_ARTIX="main"
KOX_BRANCH_ARCH="arch-port"
```

Distro → branch selection (lines 611–619):

```bash
    case $distro in
        artix) branch=$KOX_BRANCH_ARTIX ;;
        arch) branch=$KOX_BRANCH_ARCH ;;
        *)
            printf '\n  %skox:%s unsupported distribution: %s. Nothing was changed.\n' \
                "$RED" "$RESET" "$distro" >&2
            return 1
            ;;
    esac
```

So **today: Artix → `main`, Arch/CachyOS → `arch-port`**, remote **`origin`**
(hard-coded in the fetch/pull commands). The full git sequence in
`cmd_update` is:

1. dirty guard: `git -C "$repo" status --porcelain` (line 624); abort if non-empty.
2. package update (pacman, above).
3. if local branch exists: `git -C "$repo" show-ref --verify --quiet refs/heads/$branch`
   then `git -C "$repo" checkout "$branch"` (lines 644–649).
4. else first use: `git -C "$repo" fetch origin "$branch"` then
   `git -C "$repo" checkout -b "$branch" --track "origin/$branch"` (651–652).
5. **`git -C "$repo" pull --ff-only origin "$branch"`** (line 658); failure
   prints `dotfiles update failed.` and returns 1 **before** `install.sh`.
6. `KOX_ASSUME_DEFAULTS=1 bash "$repo/install.sh"` (lines 668–669).
7. `verify_animations || true` (advisory; may run `hyprctl reload`).

`KOX_REPO` defaults to `$HOME/KOX-OS` (line 13).

### Pre-refactor golden command trace (captured, not hand-written)

A sandbox run of the **original** `.local/bin/kox update` with
`PATH=<mock sudo/pacman/git>:$PATH`, `KOX_REPO=<throwaway git repo>`,
`HOME=<empty fake home>`, no `HYPRLAND_INSTANCE_SIGNATURE`, exited **0** and
produced exactly this ordered external-command sequence (repo path normalized
to `$KOX_REPO`). This is the Phase 0 "golden output" the Phase 6 arch dry-run
is compared against. Full stdout/stderr and the reproducible capture script are
alongside this file:

- `docs/audit/golden-arch-update.commands.txt` — the 6-line golden sequence
- `docs/audit/golden-arch-update.stdout.txt`
- `docs/audit/golden-arch-update.stderr.txt`
- `docs/audit/capture-golden.sh` — reproduces the trace in `/tmp/opencode`

```text
git -C $KOX_REPO status --porcelain
sudo pacman -Syu --noconfirm
git -C $KOX_REPO show-ref --verify --quiet refs/heads/arch-port
git -C $KOX_REPO checkout arch-port
git -C $KOX_REPO pull --ff-only origin arch-port
bash $KOX_REPO/install.sh
```

---

## 4. Verbatim: existing os-release / distro check

`.local/bin/kox` `detect_distro()` lines 91–114:

```bash
# --- distribution detection ------------------------------------------------
# Mirrors install.sh's detect_platform: Artix ships /etc/artix-release, while
# Arch and CachyOS are identified through /etc/os-release. CachyOS sets
# ID=cachyos with ID_LIKE=arch, so both fields are matched defensively.
# Prints "artix" or "arch"; returns non-zero for anything else.
detect_distro() {
    if [[ -e /etc/artix-release ]]; then
        printf 'artix\n'
        return 0
    fi
    [[ -r /etc/os-release ]] || return 1

    local distro
    distro=$(
        # shellcheck disable=SC1091
        . /etc/os-release 2>/dev/null || exit 1
        case "${ID:-} ${ID_LIKE:-}" in
            *artix*) printf 'artix\n' ;;
            *arch*|*cachyos*) printf 'arch\n' ;;
            *) exit 1 ;;
        esac
    ) || return 1
    printf '%s\n' "$distro"
}
```

`install.sh` `detect_platform()` lines 472–547 uses the same markers but sets
`DISTRO_FAMILY`/`INIT_SYSTEM` and **dies on anything not Artix/Arch/CachyOS**
(lines 489–495):

```bash
    case "${DISTRO_ID} ${DISTRO_LIKE}" in
        *artix*) DISTRO_FAMILY=artix ;;
        *arch*|*cachyos*) DISTRO_FAMILY=arch ;;
        *)
            die "K.OX supports Artix Linux (OpenRC) and Arch Linux (systemd); detected: ${PRETTY_NAME:-unknown}."
            ;;
    esac
```

It then enforces Arch↔systemd and Artix↔OpenRC pairings (534–539). The two
detectors are deliberately duplicated ("Mirrors ..."). Phase 2 introduces the
shared `lib/distro.sh` for the CLI; Phase 4 extends `install.sh`'s own detector
in the same mirroring style (so the existing installer fixtures that copy
`install.sh` without the new `lib/` keep working).

---

## 5. Full Arch package list found in `install.sh`

Sourcing `install.sh` in a subshell (its bottom guard prevents `main`) yields
`PACKAGES_COMMON=57`, `PACKAGES_OPENRC=8`, `PACKAGES_SYSTEMD=0`,
`PACKAGES_AUR_GTK=7`; plus the literal `plymouth` install. These are the rows
`packages/pika.map` must cover (Phase 6 `test_pkgmap.sh` re-extracts the arrays
the same way).

### PACKAGES_COMMON (57) — the systemd/Arch install set

```text
hyprland hyprpaper hyprlock hypridle xorg-xwayland
waybar foot firefox fuzzel mako quickshell
python python-gobject python-cairo gtk3 gtk-layer-shell dconf
pipewire pipewire-pulse pipewire-alsa wireplumber libpulse
networkmanager wpa_supplicant
bluez bluez-utils blueman
power-profiles-daemon upower udiskie brightnessctl
dbus polkit polkit-gnome xdg-desktop-portal xdg-desktop-portal-gtk xdg-desktop-portal-hyprland
jq ffmpeg fastfetch grim slurp hyprpicker wl-clipboard cliphist libnotify xdg-utils git
playerctl wf-recorder nautilus micro btop
adw-gtk-theme
ttf-jetbrains-mono-nerd ttf-nerd-fonts-symbols noto-fonts
```

### PACKAGES_OPENRC (8) — Artix-only init splits

```text
pipewire-openrc wireplumber-openrc networkmanager-openrc bluez-openrc
power-profiles-daemon-openrc dbus-openrc elogind elogind-openrc
```

### PACKAGES_AUR_GTK (7) — installed best-effort via yay/paru, never fatal

```text
nordic-theme orchis-theme-git materia-gtk-theme ant-dracula-gtk-theme
catppuccin-gtk-theme-mocha everforest-gtk-theme-git tokyonight-gtk-theme-git
```

### Other package-bearing surfaces (NOT in the `install.sh` array)

- `plymouth` — literal at line 1968, already Arch/systemd-gated.
- `.local/share/kox/package-sets/*.txt` — optional sets installed by the
  **separate** `kox-install-set` GUI, which itself hard-codes
  `pacman -Si` (line 44) and `sudo pacman -S --needed` (line 94). These are
  **out of the Phase 4 scope** (Phase 4 names `install.sh` only) and are logged
  as open question Q4.

---

## 6. Structural observations / discrepancies (no STOP condition triggered)

The four Phase-0 targets all exist and match the mission's mental model. The
following differences are real but do **not** meet the STOP bar ("materially
different structure" that prevents the specified phases); each is handled
inside its named phase and listed in the final report's open questions.

1. **`kox doctor` has no package-manager row today.** `cmd_doctor` runs exactly
   PipeWire, Bluetooth, Waybar, Privileges. The only PM "check" in the CLI is
   the `command -v pacman` preflight inside `cmd_update`. Phase 5 therefore
   **adds** a minimal distro-aware `Packages` row rather than editing an
   existing one; the other four checks are untouched. The 20-row
   `tests/check.sh doctor` matrix has no PM row either and is left unchanged
   (full Pika doctor matrix deferred).
2. **`papirus-icon-theme` and `sddm` are not referenced anywhere in the tree**
   (repo-wide case-insensitive grep, excluding `.git`). The current autologin
   path is TTY1 getty via a guarded `~/.bash_profile` block
   (`ensure_autologin_block`/`emit_autologin_block`, lines 1502–1575), **not**
   SDDM. Phase 4 still adds seeded rows for both (marked optional /
   verify-on-target) because the mission names them, but they are not packages
   the Arch installer currently installs.
3. **Debian's real `/etc/os-release` sets `ID=debian` with empty `ID_LIKE`.**
   The Phase 6 requirement "debian + pikman → pika" cannot be met by matching
   `ID_LIKE` alone. The Phase 2 detector therefore treats a `debian` **token in
   `ID` or `ID_LIKE`** plus `pikman` on PATH as the pika heuristic (still never
   classifies a stock Debian without pikman as pika). This is a documented,
   test-driven clarification of the spec wording.
4. **No top-level `lib/` or `packages/` directory exists yet**; both are
   explicitly created by Phases 2 and 4. The pre-existing
   `.local/share/kox/lib/` is a different directory (rollback/changes engines)
   and is left as-is.
5. **Backup location differs from the Phase 4 target.** The current
   `backup_existing_configs()` (lines 783–829) copies the whole `~/.config` to
   `~/.config-backup-<epoch>` (home dir). Phase 4 additionally writes the
   requested relative-path snapshot under
   `~/.config/kox-backups/<timestamp>/` on Pika; the existing whole-tree backup
   is retained for all distros (extra safety net; no deletion).
6. **`shellcheck` is not installed** on the audit host (`command -v shellcheck`
   empty). Phase 6 will run `bash -n` on every touched script and report
   shellcheck as unavailable rather than installing anything.
7. **Host is a live Hyprland/Waybar session** (`kox doctor` reports Waybar
   pid 804, PipeWire/Bluetooth active). All Phase 6 tests therefore run under
   temp `HOME`/`XDG_CACHE_HOME` and sandbox PATH so they cannot observe or
   perturb the live session.

### Structure verdict

No STOP condition from the Phase 0 list is met: entrypoint, update, installer,
doctor, pacman call, package list, git logic and os-release check were all
located and extracted. Proceeding to Phases 1–7 as approved.
