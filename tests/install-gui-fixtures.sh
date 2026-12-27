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
cat > "$STUB/yay" <<'EOF'
#!/usr/bin/env bash
printf 'yay:%s\n' "$*" >> "$KOX_STUB_LOG"
printf '%s\n' 'aur/firefox-bin 1.0-1 Some Firefox' 'aur/firefox-nightly-bin 2.0-1 Nightly' 'extra/firefox 3.0-1 Official'
EOF
chmod +x "$STUB/yay"
cat > "$STUB/foot" <<'EOF'
#!/usr/bin/env bash
printf 'foot:%s
' "$*" >> "$KOX_STUB_LOG"
exit 0
EOF
chmod +x "$STUB/foot"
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

# ---- install happy path (M2): visible terminal, interactive pacman --------
queue 'Install Media codecs…'
run_install preview media >/dev/null 2>&1
wait_log 'foot:--app-id=kox-term --title=KOX: Install Media codecs sh -c sudo pacman -S --needed ffmpeg mpv vlc yt-dlp mediainfo' \
    && ok "install: terminal spawned with interactive sudo pacman (exact list)" \
    || bad "install: terminal spawn (tail: $(tail -3 "$KOX_STUB_LOG" | tr '\n' ';'))"
if grep -E 'foot:.*--noconfirm' "$KOX_STUB_LOG" >/dev/null; then
    bad "install: --noconfirm must NOT be used (interactive terminal)"
else
    ok "install: no --noconfirm (pacman prompts in terminal)"
fi
grep -Fq 'Press Enter to close' "$KOX_STUB_LOG" \
    && ok "install: stay-open wrapper present" || bad "install: stay-open wrapper"
if grep -qE 'notify-send:|makoctl:' "$KOX_STUB_LOG"; then
    bad "install: no mako notifications on the terminal path"
else
    ok "install: no notification calls on the terminal path"
fi
if grep -E 'foot:.*(spotify|inter-font|visual-studio-code-bin)' "$KOX_STUB_LOG" >/dev/null; then
    bad "AUR: never in the terminal pacman command"
else
    ok "AUR: never in the terminal pacman command"
fi

# ---- cancel path: Esc at preview spawns nothing ------------------------------
queue ''
before="$(grep -c 'foot:' "$KOX_STUB_LOG")"
run_install preview media >/dev/null 2>&1
sleep 0.3
after="$(grep -c 'foot:' "$KOX_STUB_LOG")"
[[ "$before" -eq "$after" ]] \
    && ok "preview Esc: no terminal spawn" || bad "preview Esc no-op"

# ---- unavailable package excluded with WARN ----------------------------------
run_install install badset >/dev/null 2>$WORK/stderr.txt
grep -Fq 'WARN unavailable package skipped: notherpkg' "$WORK/stderr.txt" \
    && ok "verify: unavailable pkg warned+skipped" || bad "verify: WARN skip ($(cat "$WORK/stderr.txt"))"
wait_log 'foot:--app-id=kox-term --title=KOX: Install badset sh -c sudo pacman -S --needed ffmpeg mpv' \
    && ok "verify: terminal command excludes unavailable pkg" || bad "verify: excluded command"
sleep 0.3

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

# ---- update GUI (M2): visible terminal, kox update speaks ---------------------
# Reset notification counters are irrelevant now: assert terminal spawn
# and ZERO notify-send/makoctl calls attributable to the update path by
# checking the foot line and that no new notify lines appeared.
n_notify_before="$(grep -c 'notify-send:' "$KOX_STUB_LOG" || true)"
base_env "$ROOT/.local/bin/kox-update-gui" >/dev/null 2>&1
grep -Eq 'foot:.*kox update' "$KOX_STUB_LOG" || wait_log 'foot:--app-id=kox-term --title=KOX: Update sh -c' \
    && ok "update-gui: spawns terminal running kox update" || bad "update-gui terminal spawn"
n_notify_after="$(grep -c 'notify-send:' "$KOX_STUB_LOG" || true)"
[[ "$n_notify_before" -eq "$n_notify_after" ]] \
    && ok "update-gui: no notification flow (terminal is the surface)" \
    || bad "update-gui notification-free"

# ---- AUR search (yay): query -> results -> terminal install -------------------
queue 'fire' 'firefox-bin'
base_env "$ROOT/.local/bin/kox-aur-search" >/dev/null 2>&1
wait_log 'yay:-Ss --singlelineresults -- fire' \
    && ok "aur-search: yay -Ss queried with typed term" || bad "aur-search query (tail: $(tail -3 "$KOX_STUB_LOG" | tr '\n' ';'))"
sleep 0.3
grep -Fq 'firefox-bin' "$KOX_STUB_FUZZEL_IN" \
    && ok "aur-search: results parsed to bare names" || bad "aur-search parse"
grep -Fq 'foot:--app-id=kox-term --title=KOX: Install AUR firefox-bin sh -c yay -S --needed firefox-bin' "$KOX_STUB_LOG" \
    && ok "aur-search: selection -> terminal yay install" || bad "aur-search terminal install"

# ---- menu integration --------------------------------------------------------------
queue 'Search everything…' ''
run_menu root >/dev/null 2>&1
grep -Fq 'Setup › Update KOX' "$KOX_STUB_FUZZEL_IN" \
    && grep -Fq 'Install › Fonts & icons' "$KOX_STUB_FUZZEL_IN" \
    && grep -Fq 'Apps' "$KOX_STUB_FUZZEL_IN" \
    && ok "menu root tree + flat search: Install/Setup rows present" || bad "menu root install rows"
queue ''
run_menu exec system.update >/dev/null 2>&1
grep -Eq 'foot:.*kox update' "$KOX_STUB_LOG" \
    && ok "menu exec system.update -> terminal kox update" || bad "exec system.update"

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
