#!/usr/bin/env bash
# tests/install-gui-fixtures.sh — sandbox fixtures for v2.1 Phase 5.
#
# Stub pacman/sudo/fuzzel(queue)/notify-send/makoctl/kox on PATH.
# Real kox-confirm, kox-view-log, kox-install-set, kox-update-gui,
# kox-notify-actions (via KOX_NOTIFY_HELPER stub) are exercised.
# NO live package operation of any kind.
set -u

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d /tmp/kox-install-gui-fixtures.XXXXXX)"
PASS=0; FAIL=0
ok()  { PASS=$((PASS + 1)); printf '  [ok] %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf '  [FAIL] %s\n' "$1"; }

STUB="$WORK/stub-bin"
mkdir -p "$STUB" "$WORK/sets" "$WORK/menu.d" "$WORK/runtime"
cp "$ROOT/.local/share/kox/package-sets/"*.txt "$WORK/sets/"
cp "$ROOT/.local/share/kox/menu.d/"*.txt "$WORK/menu.d/"
printf 'ffmpeg\nnotherpkg\nmpv\n' > "$WORK/sets/badset.txt"
printf 'notherpkg\n' > "$WORK/unavailable.txt"

cat > "$STUB/pacman" <<'EOF'
#!/usr/bin/env bash
printf 'pacman:%s\n' "$*" >> "$KOX_STUB_LOG"
case "$1" in
  -Si) grep -qx "$2" "$KOX_STUB_UNAVAILABLE" 2>/dev/null && exit 1 || exit 0 ;;
  -S)  exit 0 ;;
  *)   exit 0 ;;
esac
EOF
cat > "$STUB/sudo" <<'EOF'
#!/usr/bin/env bash
printf 'sudo:%s askpass=%s\n' "$*" "${SUDO_ASKPASS:-<unset>}" >> "$KOX_STUB_LOG"
exit 0
EOF
cat > "$STUB/fuzzel" <<'EOF'
#!/usr/bin/env bash
printf 'fuzzel-args:%s\n' "$*" >> "$KOX_STUB_LOG"
printf -- '===CALL===\n' >> "$KOX_STUB_FUZZEL_IN"
cat >> "$KOX_STUB_FUZZEL_IN"
[[ -s "$KOX_STUB_QUEUE" ]] || exit 1
head -1 "$KOX_STUB_QUEUE"
tail -n +2 "$KOX_STUB_QUEUE" > "$KOX_STUB_QUEUE.tmp" && mv "$KOX_STUB_QUEUE.tmp" "$KOX_STUB_QUEUE"
EOF
cat > "$STUB/notify-send" <<'EOF'
#!/usr/bin/env bash
printf 'notify-send:%s\n' "$*" >> "$KOX_STUB_LOG"
[[ "$*" == *" -p "* ]] && printf '42\n'
exit 0
EOF
cat > "$STUB/makoctl" <<'EOF'
#!/usr/bin/env bash
printf 'makoctl:%s\n' "$*" >> "$KOX_STUB_LOG"
exit 0
EOF
cat > "$STUB/kox" <<'EOF'
#!/usr/bin/env bash
printf 'kox:%s\n' "$*" >> "$KOX_STUB_LOG"
printf '\033[1mUpdating System Packages...\033[0m\n'
printf 'Updating K.OX Dotfiles (arch-port)...\n'
printf 'Applying the updated dotfiles...\n'
printf '  [ok] done\n'
[[ -e "$KOX_STUB_KOXFAIL" ]] && exit 3
exit 0
EOF
cat > "$STUB/notify-helper" <<'EOF'
#!/usr/bin/env bash
printf 'notify-helper:%s\n' "$*" >> "$KOX_STUB_LOG"
cat "$KOX_STUB_NOTIFY_KEY" 2>/dev/null || printf 'dismiss\n'
EOF
chmod +x "$STUB"/pacman "$STUB"/sudo "$STUB"/fuzzel "$STUB"/notify-send \
         "$STUB"/makoctl "$STUB"/kox "$STUB"/notify-helper

export KOX_STUB_LOG="$WORK/stub.log"
export KOX_STUB_UNAVAILABLE="$WORK/unavailable.txt"
export KOX_STUB_QUEUE="$WORK/fuzzel-queue"
export KOX_STUB_FUZZEL_IN="$WORK/fuzzel-in"
export KOX_STUB_NOTIFY_KEY="$WORK/notify-key"
export KOX_STUB_KOXFAIL="$WORK/kox-fail"
: > "$KOX_STUB_LOG"; : > "$KOX_STUB_QUEUE"; printf 'dismiss\n' > "$KOX_STUB_NOTIFY_KEY"

cleanup() {
    if [[ "${KEEP_FIXTURES:-0}" == "1" ]]; then
        printf 'fixtures kept at %s\n' "$WORK"
    else
        rm -rf "$WORK"
    fi
}
trap cleanup EXIT

base_env() {
    env PATH="$STUB:$ROOT/.local/bin:$PATH" \
        WAYLAND_DISPLAY=wayland-fake \
        KOX_PACKAGE_SETS_DIR="$WORK/sets" \
        KOX_MENU_DATA_DIR="$WORK/menu.d" \
        KOX_RUNTIME_DIR="$WORK/runtime" \
        KOX_NOTIFY_HELPER="$STUB/notify-helper" \
        KOX_BIN="$STUB/kox" \
        "$@"
}
run_install() { base_env "$ROOT/.local/bin/kox-install-set" "$@"; }
run_menu()    { base_env "$ROOT/.local/bin/kox-menu" "$@"; }
queue()       { printf '%s\n' "$@" > "$KOX_STUB_QUEUE"; }
wait_log() { # wait_log <pattern> — poll stub log up to ~5s
    local i=0
    while (( i < 50 )); do
        grep -Fq "$1" "$KOX_STUB_LOG" && return 0
        sleep 0.1; i=$((i + 1))
    done
    return 1
}

printf 'install/update GUI fixtures (sandbox, stubbed pacman)\n'

# ---- list + preview labelling ---------------------------------------------
out="$(run_install list)"
[[ "$out" == *"Media codecs|install.media"* ]] \
    && ok "list: set labels+ids from menu data" || bad "list output"

queue 'ffmpeg (official)'
run_install preview media >/dev/null 2>&1
grep -Fq 'ffmpeg (official)' "$KOX_STUB_FUZZEL_IN" \
    && grep -Fq 'spotify (AUR — manual install)' "$KOX_STUB_FUZZEL_IN" \
    && grep -Fq 'Install Media codecs…' "$KOX_STUB_FUZZEL_IN" \
    && ok "preview: official + AUR labelled + Install entry" \
    || bad "preview labelling"
grep -Fq 'sudo:' "$KOX_STUB_LOG" \
    && bad "preview: selecting a package must not install" \
    || ok "preview: package selection is view-only"

# ---- install happy path: confirm shows exact command, spawn, progress -----
queue 'Install Media codecs…' \
      'Confirm Install Media codecs (5): pacman -S --needed ffmpeg mpv vlc yt-dlp mediainfo'
run_install preview media >/dev/null 2>&1
wait_log 'sudo:-A pacman -S --needed --noconfirm ffmpeg mpv vlc yt-dlp mediainfo' \
    && ok "install: sudo -A pacman spawned with exact package list" \
    || bad "install: sudo spawn (tail: $(tail -3 "$KOX_STUB_LOG" | tr '\n' ';'))"
sleep 0.5
grep -Fq 'askpass=' "$KOX_STUB_LOG" && ! grep -Fq 'askpass=<unset>' "$KOX_STUB_LOG" \
    && ok "install: SUDO_ASKPASS wired (kox-sudo askpass)" || bad "install: askpass env"
grep -Fq 'notify-send:-t 0 -p Installing Media codecs' "$KOX_STUB_LOG" \
    && ok "progress: ongoing notification with explicit expire-time" \
    || bad "progress: ongoing notification"
wait_log 'makoctl:menu fuzzel --dmenu' \
    && ok "progress: completion actions via makoctl menu fuzzel" \
    || bad "progress: makoctl menu"
grep -Fq 'notify-helper:Installed Media codecs' "$KOX_STUB_LOG" \
    && ok "progress: completion notification sent" || bad "progress: completion notify"
for aur in spotify inter-font visual-studio-code-bin; do
    grep -Fq "sudo:.*$aur" "$KOX_STUB_LOG" 2>/dev/null || true
done
if grep -E 'sudo:.*(spotify|inter-font|visual-studio-code-bin)' "$KOX_STUB_LOG" >/dev/null; then
    bad "AUR: never in the sudo pacman command"
else
    ok "AUR: never in the sudo pacman command"
fi
ls "$WORK"/runtime/install-media-*.log >/dev/null 2>&1 \
    && ok "install: log file created in runtime dir" || bad "install: log file"

# ---- cancel path ------------------------------------------------------------
queue 'Install Media codecs…' 'Cancel'
before="$(grep -c 'sudo:' "$KOX_STUB_LOG")"
run_install preview media >/dev/null 2>&1
sleep 0.5
after="$(grep -c 'sudo:' "$KOX_STUB_LOG")"
[[ "$before" -eq "$after" ]] \
    && ok "confirm: Cancel = no spawn" || bad "confirm: Cancel no-op"

# ---- unavailable package excluded with WARN ----------------------------------
queue 'Confirm Install badset (2): pacman -S --needed ffmpeg mpv'
run_install install badset >/dev/null 2>$WORK/stderr.txt
grep -Fq 'WARN unavailable package skipped: notherpkg' "$WORK/stderr.txt" \
    && ok "verify: unavailable pkg warned+skipped" || bad "verify: WARN skip ($(cat "$WORK/stderr.txt"))"
wait_log 'sudo:-A pacman -S --needed --noconfirm ffmpeg mpv' \
    && ok "verify: command excludes unavailable pkg" || bad "verify: excluded command"
sleep 0.5

# ---- log viewer -----------------------------------------------------------------
printf 'line one\nline two ERROR here\n' > "$WORK/sample.log"
queue 'line two ERROR here'
base_env "$ROOT/.local/bin/kox-view-log" "$WORK/sample.log" >/dev/null 2>&1
grep -Fq 'line one' "$KOX_STUB_FUZZEL_IN" \
    && grep -Fq 'notify-send:KOX log line two ERROR here' "$KOX_STUB_LOG" \
    && ok "view-log: lines rendered, selection -> mako detail" \
    || bad "view-log render/detail"
base_env "$ROOT/.local/bin/kox-view-log" "$WORK/nope.log" >/dev/null 2>&1; [[ $? -eq 1 ]] \
    && ok "view-log: missing file -> exit 1" || bad "view-log missing file"

# ---- update GUI: wraps kox update, summary parsed --------------------------------
printf 'summary\n' > "$KOX_STUB_NOTIFY_KEY"
queue 'Updating System Packages...'
base_env "$ROOT/.local/bin/kox-update-gui" >/dev/null 2>&1
grep -Fq 'kox:update' "$KOX_STUB_LOG" \
    && ok "update-gui: wraps real kox update (stubbed binary)" || bad "update-gui wrap"
ls "$WORK"/runtime/update-*.summary.txt >/dev/null 2>&1 \
    && grep -Fq 'Updating System Packages' "$WORK"/runtime/update-*.summary.txt \
    && ok "update-gui: summary parsed from log markers" || bad "update-gui summary parse"
grep -Fq 'Updating System Packages' "$KOX_STUB_FUZZEL_IN" \
    && ok "update-gui: View summary renders parsed summary" || bad "update-gui summary view"
printf 'dismiss\n' > "$KOX_STUB_NOTIFY_KEY"
touch "$KOX_STUB_KOXFAIL"
queue ''
base_env "$ROOT/.local/bin/kox-update-gui" >/dev/null 2>&1
rm -f "$KOX_STUB_KOXFAIL"
grep -Fq 'notify-helper:Update failed' "$KOX_STUB_LOG" \
    && ok "update-gui: failed update -> failure notification" || bad "update-gui failure path"

# ---- menu integration --------------------------------------------------------------
queue 'Install › Media codecs'
run_menu root >/dev/null 2>&1
grep -Fq 'System › Update KOX' "$KOX_STUB_FUZZEL_IN" \
    && grep -Fq 'Install › Fonts & icons' "$KOX_STUB_FUZZEL_IN" \
    && ok "menu root: Install section + Update row present" || bad "menu root install rows"
queue ''
run_menu exec system.update >/dev/null 2>&1
grep -Fq 'kox:update' "$KOX_STUB_LOG" \
    && ok "menu exec system.update -> kox-update-gui runs kox update" || bad "exec system.update"

# ---- set data sanity (stubbed pacman -Si over every official pkg) -------------------
allok=1
for f in "$WORK"/sets/*.txt; do
    case "$f" in *.aur.txt|*/badset.txt) continue ;; esac
    while IFS= read -r p; do
        [[ -n "$p" ]] || continue
        "$STUB/pacman" -Si "$p" >/dev/null 2>&1 || allok=0
    done < "$f"
done
[[ $allok -eq 1 ]] && ok "set data: every official package passes pacman -Si (stubbed)" \
    || bad "set data pacman -Si"

printf '\ninstall/update GUI fixtures: %s passed, %s failed\n' "$PASS" "$FAIL"
(( FAIL == 0 ))
