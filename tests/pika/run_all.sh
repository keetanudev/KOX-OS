#!/usr/bin/env bash
# tests/pika/run_all.sh — Phase 6 theoretical harness orchestrator.
#
# Runs the three fixture suites, bash -n on every touched script, and
# shellcheck when it is installed (reported honestly when absent). No sudo,
# no network, no real package managers: every suite is sandbox-PATH based.
set -u

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
FAIL=0

for suite in test_detect test_update_dryrun test_pkgmap test_pkgmap_verified test_package_sets_guard test_evidence test_pika_config test_install; do
    printf '\n===== tests/pika/%s.sh =====\n' "$suite"
    if ! bash "$ROOT/tests/pika/$suite.sh"; then
        printf 'SUITE FAIL: %s\n' "$suite"
        FAIL=1
    fi
done

printf '\n===== bash -n (every touched script) =====\n'
SYNTAX_FILES=(
    lib/distro.sh
    .local/bin/kox
    install.sh
    tests/pika/run_all.sh
    tests/pika/test_detect.sh
    tests/pika/test_update_dryrun.sh
    tests/pika/test_pkgmap.sh
    tests/pika/test_pkgmap_verified.sh
    tests/pika/test_package_sets_guard.sh
    tests/pika/test_evidence.sh
    tests/pika/test_pika_config.sh
    tests/pika/test_install.sh
    .local/bin/kox-install-set
    scripts/pika-evidence.sh
    tests/pika/fixtures/bin-pikman-yes/pikman
    tests/pika/fixtures/bin-pikman-no/pikman
    docs/audit/capture-golden.sh
)
ERRF="$(mktemp)"
trap 'rm -f -- "$ERRF"' EXIT
for f in "${SYNTAX_FILES[@]}"; do
    if bash -n "$ROOT/$f" 2>"$ERRF"; then
        printf '  [ok] bash -n %s\n' "$f"
    else
        printf '  [FAIL] bash -n %s\n' "$f"
        cat "$ERRF"
        FAIL=1
    fi
done
rm -f -- "$ERRF"
trap - EXIT

printf '\n===== shellcheck =====\n'
if command -v shellcheck >/dev/null 2>&1; then
    printf 'shellcheck: %s\n' "$(command -v shellcheck)"
    if shellcheck "${SYNTAX_FILES[@]/#/$ROOT/}"; then
        printf '  [ok] shellcheck clean on touched scripts\n'
    else
        printf '  [FAIL] shellcheck reported issues (see above)\n'
        FAIL=1
    fi
else
    printf '  [skip] shellcheck NOT INSTALLED on this host; not run (install it to enable this gate)\n'
fi

printf '\nrun_all: %s\n' "$FAIL"
if [[ $FAIL -eq 0 ]]; then
    printf 'RESULT: PASS\n'
else
    printf 'RESULT: FAIL\n'
fi
exit "$FAIL"
