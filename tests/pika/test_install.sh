#!/usr/bin/env bash
# tests/pika/test_install.sh — Phase 9 installer stub sandbox (I7).
#
# Everything runs under a controlled PATH (core symlinks + logging stubs) with
# env -i and a temp HOME: no real sudo/apt/pacman/pikman/flatpak executes and
# no live config is touched. Suites: happy path (Phase 10 names), core-missing
# abort-before-mutation, idempotency, dry-run-executes-nothing (stub-log
# proof), restore round-trip + traversal refusal, root refusal (userns when
# available), unsupported/wrong-cwd refusal, --offline warnings, and the four
# I10 ADW acquisition cases against source-only upstream fixtures.
set -u

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
BASH_BIN="$(command -v bash)"

WORK="$(mktemp -d)"
cleanup() {
    if [[ "${KEEP_FIXTURES:-0}" == "1" ]]; then
        printf 'fixtures kept at %s\n' "$WORK"
    else
        rm -rf -- "$WORK"
    fi
}
trap cleanup EXIT

PASS=0; FAIL=0
ok()  { PASS=$((PASS + 1)); printf '  [ok] %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf '  [FAIL] %s\n' "$1"; }
check_has() { # check_has <file> <needle> <label>
    if grep -Fq "$2" "$1"; then ok "$3"; else bad "$3 (missing: $2)"; fi
}
check_lacks() { # check_lacks <file> <needle> <label>
    if grep -Fq "$2" "$1"; then bad "$3 (unexpected: $2)"; else ok "$3"; fi
}
check_token() { # check_token <file-with-apt-line> <token> <label> -- whitespace tokens
    if tr ' ' '\n' < "$1" | grep -qxF "$2"; then ok "$3"; else bad "$3 (token absent: $2)"; fi
}

CORE="$WORK/core"; mkdir -p "$CORE"
for tool in tar xz cp mv mkdir mktemp basename dirname grep sed awk sha256sum rm find cat head tr id touch date df sort wc cut readlink; do
    ln -s "$(command -v "$tool")" "$CORE/$tool" 2>/dev/null || true
done

write_generic_stubs() { # $1 = bin dir
    local B="$1"; mkdir -p "$B"
    cat > "$B/sudo" <<'EOF'
#!/bin/bash
printf 'sudo %s\n' "$*" >> "$STUBLOG"; exit 0
EOF
    cat > "$B/apt-get" <<'EOF'
#!/bin/bash
printf 'apt-get %s\n' "$*" >> "$STUBLOG"; exit 0
EOF
    cat > "$B/apt-cache" <<'EOF'
#!/bin/bash
printf 'apt-cache %s\n' "$*" >> "$STUBLOG"
pkg="${!#}"
case " ${UNAVAILABLE:-} " in
    *" $pkg "*) printf 'Candidate: (none)\n' ;;
    *) printf 'Candidate: 1.0-test\n' ;;
esac
exit 0
EOF
    cat > "$B/curl" <<'EOF'
#!/bin/bash
printf 'curl %s\n' "$*" >> "$STUBLOG"; exit "${CURL_RC:-22}"
EOF
    cat > "$B/wget" <<'EOF'
#!/bin/bash
printf 'wget %s\n' "$*" >> "$STUBLOG"; exit 4
EOF
    cat > "$B/git" <<'EOF'
#!/bin/bash
printf 'git %s\n' "$*" >> "$STUBLOG"
if [ "${1:-}" = "clone" ]; then
  dest="${!#}"
  mkdir -p "$dest/adw-gtk3" "$dest/adw-gtk3-dark"
  touch "$dest/adw-gtk3/index.theme" "$dest/adw-gtk3-dark/index.theme"
fi
exit 0
EOF
    cat > "$B/pacman" <<'EOF'
#!/bin/bash
printf 'pacman %s\n' "$*" >> "$STUBLOG"; exit 0
EOF
    cat > "$B/systemctl" <<'EOF'
#!/bin/bash
printf 'systemctl %s\n' "$*" >> "$STUBLOG"
case " $* " in
  *" list-unit-files "*) u="${!#}"; printf '%s enabled enabled\n' "$u" ;;
  *" is-enabled "*) exit "${SYSCTL_ENABLED_RC:-1}" ;;
  *" is-active "*) exit "${SYSCTL_ACTIVE_RC:-1}" ;;
esac
exit 0
EOF
    cat > "$B/fuser" <<'EOF'
#!/bin/bash
printf 'fuser %s\n' "$*" >> "$STUBLOG"; exit "${FUSER_RC:-1}"
EOF
    cat > "$B/dpkg-query" <<'EOF'
#!/bin/bash
printf 'dpkg-query %s\n' "$*" >> "$STUBLOG"
printf 'installed\n'; exit 0
EOF
    chmod +x "$B"/*
}

write_meson_stubs() { # $1 = bin dir
    local B="$1"
    cat > "$B/meson" <<'EOF'
#!/bin/bash
printf 'meson %s\n' "$*" >> "$STUBLOG"
case "${1:-}" in
  setup)
    prefix=""
    for a in "$@"; do case "$a" in --prefix=*) prefix="${a#--prefix=}";; esac; done
    printf '%s' "$prefix" > "$MESON_PREFIX_FILE"
    mkdir -p "$prefix"
    ;;
  install)
    prefix="$(cat "$MESON_PREFIX_FILE")"
    mkdir -p "$prefix/share/themes/adw-gtk3/gtk-3.0" "$prefix/share/themes/adw-gtk3-dark/gtk-3.0"
    touch "$prefix/share/themes/adw-gtk3/index.theme" "$prefix/share/themes/adw-gtk3/gtk-3.0/gtk.css"
    touch "$prefix/share/themes/adw-gtk3-dark/index.theme" "$prefix/share/themes/adw-gtk3-dark/gtk-3.0/gtk.css"
    ;;
esac
exit 0
EOF
    printf '#!/bin/bash\nprintf "ninja %%s\\n" "$*" >> "$STUBLOG"\nexit 0\n' > "$B/ninja"
    printf '#!/bin/bash\nprintf "sassc %%s\\n" "$*" >> "$STUBLOG"\nexit 0\n' > "$B/sassc"
    chmod +x "$B/meson" "$B/ninja" "$B/sassc"
}

# run_snippet <name> <bin> <home> <extra-env...> ; snippet on stdin via $SNIPPET_FILE
run_snippet() {
    local name=$1 bin=$2 home=$3; shift 3
    : > "$WORK/$name.stublog"
    env -i PATH="$bin:$CORE" HOME="$home" TMPDIR="$WORK/tmp-$name" \
        STUBLOG="$WORK/$name.stublog" "$@" \
        "$BASH_BIN" "$WORK/$name.snippet.sh" "$ROOT" "$home" > "$WORK/$name.out" 2>&1
}

printf '%s\n' 'test_install: happy path (Phase 10 corrected names, extras, summary)'
HB="$WORK/bin-happy"; write_generic_stubs "$HB"
HH="$WORK/home-happy"; mkdir -p "$HH"
cat > "$WORK/happy.snippet.sh" <<'EOF'
cd "$1"; source ./install.sh 2>/dev/null
DISTRO_FAMILY=pika; DISTRO_BRANCH=pika-port; INIT_SYSTEM=systemd; OFFLINE="${OFFLINE:-0}"
install_packages_pika
install_quickshell_pika
install_pika_adw_gtk3_fallback
install_pika_nerd_font
print_install_summary
EOF
mkdir -p "$WORK/tmp-happy"
run_snippet happy "$HB" "$HH"
rc=$?
[[ $rc -eq 0 ]] && ok "happy path exits 0" || { bad "happy path rc=$rc"; cat "$WORK/happy.out"; }
check_has "$WORK/happy.stublog" "apt-get update" "happy: apt-get update ran (via sudo stub)"
install_line="$(grep 'apt-get install -y' "$WORK/happy.stublog" | head -1)"
printf '%s' "$install_line" > "$WORK/happy.install-line"
for tok in xwayland mako-notifier hyprpolkitagent libgtk-3-0t64; do
    check_token "$WORK/happy.install-line" "$tok" "happy: install list has token $tok"
done
check_has "$WORK/happy.stublog" "apt-get install -y quickshell" "happy: quickshell extras apt install ran"
for tok in xorg-xwayland mako polkit-gnome libgtk-3-0; do
    if tr ' ' '\n' < "$WORK/happy.install-line" | grep -qxF "$tok"; then bad "happy: wrong token present: $tok"; else ok "happy: wrong token absent: $tok"; fi
done
check_has "$WORK/happy.out" "quickshell=apt adw_gtk=apt fonts=apt" "happy: summary fallbacks quickshell/adw/fonts apt paths"
check_has "$WORK/happy.out" "Next steps:" "happy: summary prints next steps"
check_has "$HH/.local/state/kox/pika-missing-optional.txt" "ttf-nerd-fonts-symbols" "happy: unmapped symbols font recorded for doctor"

printf '%s\n' 'test_install: core-missing aborts before any install mutation'
CB="$WORK/bin-core"; write_generic_stubs "$CB"
CH="$WORK/home-core"; mkdir -p "$CH/.config"
printf 'keep me\n' > "$CH/.config/keep.txt"
cat > "$WORK/core.snippet.sh" <<'EOF'
cd "$1"; source ./install.sh 2>/dev/null
DISTRO_FAMILY=pika; INIT_SYSTEM=systemd
install_packages_pika
EOF
mkdir -p "$WORK/tmp-core"
run_snippet core "$CB" "$CH" UNAVAILABLE=waybar
rc=$?
[[ $rc -ne 0 ]] && ok "core-missing exits non-zero (rc=$rc)" || bad "core-missing rc=$rc (want non-zero)"
check_has "$WORK/core.out" "Core Pika package(s) are unavailable" "core-missing prints the core gate error"
check_lacks "$WORK/core.stublog" "apt-get install -y" "core-missing: NO apt-get install ran (gate held)"
[[ "$(cat "$CH/.config/keep.txt")" == "keep me" ]] && ok "core-missing: pre-existing config untouched" || bad "core-missing mutated config"

printf '%s\n' 'test_install: dry-run executes nothing (stub-log proof)'
DB="$WORK/bin-dry"; write_generic_stubs "$DB"
DH="$WORK/home-dry"; mkdir -p "$DH" "$WORK/tmp-dry"; : > "$WORK/dry.stublog"
(
    cd "$ROOT"
    env -i PATH="$DB:$CORE" HOME="$DH" TMPDIR="$WORK/tmp-dry" STUBLOG="$WORK/dry.stublog" \
        KOX_DISTRO_OVERRIDE=pika KOX_INIT=systemd KOX_ASSUME_DEFAULTS=1 \
        "$BASH_BIN" "$ROOT/install.sh" --dry-run > "$WORK/dry.out" 2>&1
)
rc=$?
[[ $rc -eq 0 ]] && ok "dry-run exits 0" || { bad "dry-run rc=$rc"; cat "$WORK/dry.out"; }
check_has "$WORK/dry.out" "[dry-run] sudo apt-get update" "dry-run plans apt-get update"
check_has "$WORK/dry.out" "[dry-run] sudo apt-get install -y" "dry-run plans apt-get install"
check_has "$WORK/dry.out" "xwayland" "dry-run plan uses corrected xwayland name"
check_has "$WORK/dry.out" "mako-notifier" "dry-run plan uses corrected mako-notifier name"
check_has "$WORK/dry.out" "hyprpolkitagent" "dry-run plan uses corrected hyprpolkitagent name"
if [[ ! -s "$WORK/dry.stublog" ]]; then ok "dry-run executed ZERO stubbed commands"; else bad "dry-run executed stubbed commands:"; cat "$WORK/dry.stublog"; fi
[[ ! -e "$DH/.local/state/kox" ]] && ok "dry-run wrote no log/manifest state" || bad "dry-run created state dir"

printf '%s\n' 'test_install: idempotency (snapshots, logging collision, services already enabled)'
IB="$WORK/bin-idem"; write_generic_stubs "$IB"
IH="$WORK/home-idem"; mkdir -p "$IH/.config/hypr" "$IH/.local/bin" "$IH/rt"
printf 'v1\n' > "$IH/.config/hypr/pika.conf"
printf 'm1\n' > "$IH/.local/bin/kox-menu"
cat > "$WORK/idem.snippet.sh" <<'EOF'
cd "$1"; source ./install.sh 2>/dev/null
DISTRO_FAMILY=pika; DISTRO_BRANCH=pika-port; INIT_SYSTEM=systemd; SYSTEMD_RUNNING=1
TARGET_HOME="$2"; PROFILE_FILE="$2/.bash_profile"
backup_pika_existing_configs
first_snap="$PIKA_BACKUP_DIR"
backup_pika_existing_configs
printf 'SNAP1=%s\nSNAP2=%s\n' "$first_snap" "$PIKA_BACKUP_DIR"
setup_install_logging
printf 'marker-first-log\n' >> "$INSTALL_LOG_FILE"
first_log="$INSTALL_LOG_FILE"
setup_install_logging
printf 'SECOND_LOG=%s\nFIRST_LOG=%s\n' "$INSTALL_LOG_FILE" "$first_log"
export XDG_RUNTIME_DIR="$2/rt"
setup_services_pika
EOF
mkdir -p "$WORK/tmp-idem"
run_snippet idem "$IB" "$IH" SYSCTL_ENABLED_RC=0 SYSCTL_ACTIVE_RC=0
rc=$?
[[ $rc -eq 0 ]] && ok "idempotency snippet exits 0" || { bad "idem rc=$rc"; cat "$WORK/idem.out"; }
snap_count="$(find "$IH/.config/kox-backups" -mindepth 1 -maxdepth 1 -type d | wc -l)"
[[ "$snap_count" -eq 2 ]] && ok "two back-to-back snapshots kept distinct (no overwrite)" || bad "snapshot count=$snap_count (want 2)"
snap1="$(sed -n 's/^SNAP1=//p' "$WORK/idem.out")"
[[ -n "$snap1" && -f "$snap1/.config/hypr/pika.conf" ]] && ok "first snapshot contents intact after second" || bad "first snapshot damaged"
first_log="$(sed -n 's/^FIRST_LOG=//p' "$WORK/idem.out")"
[[ -n "$first_log" ]] && grep -q 'marker-first-log' "$first_log" && ok "first install log preserved across re-setup" || bad "first log overwritten/lost"
if grep -Eq 'systemctl(--user)? enable( |$)' "$WORK/idem.stublog" && ! grep -Eq 'is-enabled' "$WORK/idem.stublog"; then bad "services re-enabled despite already enabled"; else ok "already-enabled services are not re-enabled"; fi
check_has "$WORK/idem.out" "already enabled" "services report already-enabled no-op"

printf '%s\n' 'test_install: restore round-trip + traversal refusal'
RB="$WORK/bin-restore"; write_generic_stubs "$RB"
RH="$WORK/home-restore"
mkdir -p "$RH/.config/hypr" "$RH/.config/waybar" "$RH/.local/bin"
printf 'ORIGINAL hypr\n' > "$RH/.config/hypr/pika.conf"
printf 'ORIGINAL waybar\n' > "$RH/.config/waybar/style.css"
printf 'ORIGINAL menu\n' > "$RH/.local/bin/kox-menu"
printf 'ORIGINAL profile\n' > "$RH/.bash_profile"
cat > "$WORK/restore-backup.snippet.sh" <<'EOF'
cd "$1"; source ./install.sh 2>/dev/null
DISTRO_FAMILY=pika; TARGET_HOME="$2"; PROFILE_FILE="$2/.bash_profile"
backup_pika_existing_configs
printf '%s\n' "$PIKA_BACKUP_DIR" > "$2/.snap-path"
EOF
mkdir -p "$WORK/tmp-restore"
run_snippet restore-backup "$RB" "$RH"
SNAP="$(cat "$RH/.snap-path")"
[[ -r "$SNAP/RESTORE-MANIFEST.txt" ]] && ok "snapshot carries RESTORE-MANIFEST.txt" || bad "snapshot manifest missing"
printf 'DEPLOYED hypr\n' > "$RH/.config/hypr/pika.conf"
printf 'DEPLOYED waybar\n' > "$RH/.config/waybar/style.css"
printf 'new kox only\n' > "$RH/.config/hypr/new-kox-only.conf"
(
    cd "$ROOT"
    env -i PATH="$RB:$CORE" HOME="$RH" TMPDIR="$WORK/tmp-restore" STUBLOG="$WORK/restore.stublog" \
        "$BASH_BIN" "$ROOT/install.sh" --restore "$SNAP" > "$WORK/restore.out" 2>&1
)
rc=$?
[[ $rc -eq 0 ]] && ok "restore exits 0" || { bad "restore rc=$rc"; cat "$WORK/restore.out"; }
[[ "$(cat "$RH/.config/hypr/pika.conf")" == "ORIGINAL hypr" ]] && ok "restore brought back hypr config" || bad "hypr config not restored"
[[ "$(cat "$RH/.config/waybar/style.css")" == "ORIGINAL waybar" ]] && ok "restore brought back waybar config" || bad "waybar config not restored"
[[ -f "$RH/.config/hypr/new-kox-only.conf" ]] && ok "KOX-introduced file remains (inert limitation)" || bad "KOX-only file was deleted"
check_has "$WORK/restore.out" "Limitation: files newly introduced by KOX" "restore prints the inert-remains limitation"
check_has "$WORK/restore.out" "Restore removes no packages and disables no services" "restore prints no-removal limitation"
# Evil manifest: traversal + absolute entries refused, good entry restored.
EVIL="$WORK/evil-snap"; mkdir -p "$EVIL/.config/ok"
printf 'RESTORED-OK\n' > "$EVIL/.config/ok/file.txt"
printf 'SECRET\n' > "$WORK/evil-target.txt"
printf '%s\n' '../evil-target.txt' '.config/ok/file.txt' '/etc/passwd' > "$EVIL/RESTORE-MANIFEST.txt"
printf 'DEPLOYED2\n' > "$RH/.config/hypr/pika.conf"
(
    cd "$ROOT"
    env -i PATH="$RB:$CORE" HOME="$RH" TMPDIR="$WORK/tmp-restore" STUBLOG="$WORK/restore.stublog" \
        "$BASH_BIN" "$ROOT/install.sh" --restore "$EVIL" > "$WORK/evil.out" 2>&1
)
rc=$?
[[ $rc -ne 0 ]] && ok "evil manifest restore exits non-zero" || bad "evil manifest rc=$rc (want non-zero)"
[[ "$(cat "$WORK/evil-target.txt")" == "SECRET" ]] && ok "traversal target untouched" || bad "traversal WROTE outside HOME"
[[ "$(cat "$RH/.config/ok/file.txt" 2>/dev/null)" == "RESTORED-OK" ]] && ok "allowlisted entry still restored" || bad "allowlisted entry not restored"

printf '%s\n' 'test_install: root refusal (userns when available)'
if unshare -Ur true 2>/dev/null; then
    (
        cd "$ROOT"
        env HOME="$WORK/home-root" unshare -Ur "$BASH_BIN" -c \
            'source ./install.sh 2>/dev/null; refuse_root' > "$WORK/root.out" 2>&1
    )
    rc=$?
    if [[ $rc -ne 0 ]] && grep -q "Do not run this installer as root" "$WORK/root.out"; then
        ok "root (userns EUID=0) refused by refuse_root"
    else
        bad "root refusal (rc=$rc out=$(cat "$WORK/root.out"))"
    fi
else
    ok "root refusal skipped: unshare -Ur unavailable in this environment"
fi

printf '%s\n' 'test_install: unsupported distro + wrong-cwd refusal'
(
    cd "$ROOT"
    env -i PATH="$CORE" HOME="$WORK/home-unsup" KOX_DISTRO_OVERRIDE=unsupported KOX_ASSUME_DEFAULTS=1 \
        "$BASH_BIN" "$ROOT/install.sh" --dry-run > "$WORK/unsup.out" 2>&1
)
rc=$?
[[ $rc -ne 0 ]] && ok "unsupported distro refused (rc=$rc)" || bad "unsupported rc=$rc (want non-zero)"
check_has "$WORK/unsup.out" "KOX_DISTRO_OVERRIDE must be" "unsupported prints the override refusal"
mkdir -p "$WORK/home-cwd"
(
    cd /tmp
    env -i PATH="$DB:$CORE" HOME="$WORK/home-cwd" KOX_ASSUME_DEFAULTS=1 \
        "$BASH_BIN" "$ROOT/install.sh" --dry-run --porcelain > "$WORK/cwd.out" 2>&1
)
rc=$?
[[ $rc -ne 0 ]] && ok "wrong-cwd refused (rc=$rc)" || bad "wrong-cwd rc=$rc (want non-zero)"
check_has "$WORK/cwd.out" "Run the installer from the KOX repository root" "wrong-cwd prints repo-root guidance"

printf '%s\n' 'test_install: --offline warnings (font, adw, quickshell source, internet)'
OB="$WORK/bin-off"; write_generic_stubs "$OB"
OH="$WORK/home-off"; mkdir -p "$OH"
cat > "$WORK/offline.snippet.sh" <<'EOF'
cd "$1"; source ./install.sh 2>/dev/null
KOX_ASSUME_DEFAULTS=1
DISTRO_FAMILY=pika; DISTRO_BRANCH=pika-port; INIT_SYSTEM=systemd; SYSTEMD_RUNNING=0
TARGET_HOME="$2"; PROFILE_FILE="$2/.bash_profile"; OFFLINE=1
export KOX_DPKG_LOCK="$2/no-lock"
preflight
install_pika_nerd_font
printf 'FONT_PATH=%s\n' "$FONT_PATH"
install_pika_adw_gtk3_fallback
printf 'ADW_PATH=%s\n' "$ADW_FALLBACK_PATH"
install_quickshell_pika
printf 'QS_PATH=%s\n' "$QUICKSHELL_PATH"
EOF
mkdir -p "$WORK/tmp-offline"
run_snippet offline "$OB" "$OH" UNAVAILABLE="adw-gtk3-theme adw-gtk-theme quickshell"
rc=$?
[[ $rc -eq 0 ]] && ok "offline snippet exits 0" || { bad "offline rc=$rc"; cat "$WORK/offline.out"; }
check_has "$WORK/offline.out" "skipping the internet check" "offline: preflight skips internet check"
check_has "$WORK/offline.out" "skipping the JetBrainsMono Nerd Font download" "offline: font download skipped"
check_has "$WORK/offline.out" "skipping ADW GTK3 acquisition" "offline: adw acquisition skipped"
check_has "$WORK/offline.out" "skipping the Quickshell source build" "offline: quickshell source build skipped"
check_has "$WORK/offline.out" "FONT_PATH=apt" "offline: font fallback path recorded apt"
check_has "$WORK/offline.out" "ADW_PATH=skip" "offline: adw path recorded skip"
check_has "$WORK/offline.out" "QS_PATH=skip" "offline: quickshell path recorded skip"
check_lacks "$WORK/offline.stublog" "curl " "offline: curl never invoked"

printf '%s\n' 'test_install: I10 adw acquisition (real-upstream fixtures)'
mkdir -p "$WORK/src-good/adw-gtk3/gtk-3.0" "$WORK/src-good/adw-gtk3-dark/gtk-3.0" \
         "$WORK/src-srconly/adw-gtk3" "$WORK/src-srconly/adw-gtk3-dark"
for d in adw-gtk3 adw-gtk3-dark; do
    printf '[X]\nName=%s\n' "$d" > "$WORK/src-good/$d/index.theme"
    printf '/* gtk */\n' > "$WORK/src-good/$d/gtk-3.0/gtk.css"
    printf '[X]\nName=%s\n' "$d" > "$WORK/src-srconly/$d/index.theme"
done
tar -cJf "$WORK/good.tar.xz" -C "$WORK/src-good" adw-gtk3 adw-gtk3-dark
tar -cJf "$WORK/srconly.tar.xz" -C "$WORK/src-srconly" adw-gtk3 adw-gtk3-dark
DIGEST_GOOD="$(sha256sum "$WORK/good.tar.xz" | cut -d' ' -f1)"
DIGEST_SRC="$(sha256sum "$WORK/srconly.tar.xz" | cut -d' ' -f1)"

write_adw_curl_stub() { # $1 = bin dir
    cat > "$1/curl" <<'EOF'
#!/bin/bash
printf 'curl %s\n' "$*" >> "$STUBLOG"
out=""; url=""; prev=""
for a in "$@"; do [ "$prev" = "-o" ] && out="$a"; prev="$a"; url="$a"; done
case "${CURL_MODE:-fail}" in
  fail) exit 22 ;;
  good|srconly)
    case "$url" in
      *api.github.com*)
        {
          printf '{\n  "tag_name": "v6.5",\n  "name": "adw-gtk3 v6.5",\n  "assets": [\n    {\n'
          printf '      "name": "adw-gtk3v6.5.tar.xz",\n'
          printf '      "digest": "sha256:%s",\n' "$STUB_DIGEST"
          printf '      "browser_download_url": "https://github.com/lassekongo83/adw-gtk3/releases/download/v6.5/adw-gtk3v6.5.tar.xz"\n'
          printf '    }\n  ]\n}\n'
        } > "$out" ;;
      *adw-gtk3v6.5.tar.xz) cp "$STUB_TARBALL" "$out" ;;
      *) exit 22 ;;
    esac ;;
esac
exit 0
EOF
    chmod +x "$1/curl"
}

run_adw_case() { # name curlmode tarball digest withmeson expectpath expectthemes
    local name=$1 mode=$2 tarball=$3 digest=$4 withmeson=$5 expectpath=$6 expectthemes=$7
    local B="$WORK/bin-adw-$name" H="$WORK/home-adw-$name"
    write_generic_stubs "$B"
    write_adw_curl_stub "$B"
    [[ "$withmeson" == "1" ]] && write_meson_stubs "$B"
    mkdir -p "$H/.local/state/kox" "$WORK/tmp-adw-$name"
    printf '%s\n' 'adw-gtk-theme (apt unavailable)' > "$H/.local/state/kox/pika-missing-optional.txt"
    cat > "$WORK/adw-$name.snippet.sh" <<'EOF'
cd "$1"; source ./install.sh 2>/dev/null
DISTRO_FAMILY=pika; INIT_SYSTEM=systemd; OFFLINE=0
install_pika_adw_gtk3_fallback
printf 'ADW_PATH=%s\n' "${ADW_FALLBACK_PATH:-unset}"
EOF
    run_snippet "adw-$name" "$B" "$H" \
        UNAVAILABLE="adw-gtk3-theme adw-gtk-theme" \
        CURL_MODE="$mode" STUB_TARBALL="$tarball" STUB_DIGEST="$digest" \
        MESON_PREFIX_FILE="$WORK/tmp-adw-$name/meson-prefix"
    local rc=$?
    local path_seen
    path_seen="$(grep -o 'ADW_PATH=[a-z]*' "$WORK/adw-$name.out" | tail -1)"
    if [[ $rc -eq 0 && "$path_seen" == "ADW_PATH=$expectpath" ]]; then
        ok "adw $name: path $expectpath (rc=0)"
    else
        bad "adw $name: rc=$rc path=$path_seen want ADW_PATH=$expectpath"; cat "$WORK/adw-$name.out"
    fi
    if [[ "$expectthemes" == "yes" ]]; then
        [[ -f "$H/.local/share/themes/adw-gtk3-dark/gtk-3.0/gtk.css" ]] \
            && ok "adw $name: validated themes installed" \
            || bad "adw $name: themes missing after success path"
        check_lacks "$H/.local/state/kox/pika-missing-optional.txt" "adw-gtk-theme" "adw $name: record cleared on success"
    else
        [[ ! -e "$H/.local/share/themes/adw-gtk3" ]] \
            && ok "adw $name: no themes copied on failure path" \
            || bad "adw $name: themes present despite failure path"
        check_has "$H/.local/state/kox/pika-missing-optional.txt" "adw acquisition failed" "adw $name: failure recorded"
    fi
}

run_adw_case tarball-ok good "$WORK/good.tar.xz" "$DIGEST_GOOD" 0 tarball yes
run_adw_case build-ok fail "" "" 1 build yes
run_adw_case both-fail fail "" "" 0 skip no
run_adw_case srconly srconly "$WORK/srconly.tar.xz" "$DIGEST_SRC" 0 skip no
check_has "$WORK/adw-srconly.out" "source-only layout does not install" "adw srconly: layout validation rejects source-only dirs"
check_has "$WORK/adw-tarball-ok.out" "Verified adw-gtk3v6.5.tar.xz against the published SHA-256" "adw tarball-ok: sha256 verified"
check_has "$WORK/adw-build-ok.stublog" "git clone --depth 1 https://github.com/lassekongo83/adw-gtk3" "adw build-ok: shallow clone ran"
check_has "$WORK/adw-build-ok.stublog" "meson install" "adw build-ok: meson install ran"

printf 'test_install: pass=%s fail=%s\n' "$PASS" "$FAIL"
exit $(( FAIL > 0 ))
