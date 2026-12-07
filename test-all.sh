#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Edwin Pijper. Part of this project; see the LICENSE file.
#
# Runs the tests and checks.
#
#   ./test-all.sh               static checks + unit tests
#   ./test-all.sh --security    ... + build the app and run the app security check
#   ./test-all.sh --mscp        ... + audit this Mac against a NIST baseline (mSCP, asks for sudo)
#   ./test-all.sh --sonar       ... + send the code to SonarQube
#   ./test-all.sh --all         everything above
set -uo pipefail
cd "$(dirname "$0")"

RUN_SECURITY=0; RUN_MSCP=0; RUN_SONAR=0
for arg in "$@"; do
    case "$arg" in
        --security) RUN_SECURITY=1 ;;
        --mscp)     RUN_MSCP=1 ;;
        --sonar)    RUN_SONAR=1 ;;
        --all)      RUN_SECURITY=1; RUN_MSCP=1; RUN_SONAR=1 ;;
        -h|--help)  sed -n '5,11p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "Unknown option: $arg (try --help)" >&2; exit 1 ;;
    esac
done

STATUS=0
SUMMARY=""
step() {   # $1 = title, rest = command
    local title="$1"; shift
    echo; echo "════ $title ════"
    if "$@"; then SUMMARY="$SUMMARY\n  ✔ $title"; else SUMMARY="$SUMMARY\n  ✘ $title"; STATUS=1; fi
}

step "Static checks" bash tests/static-checks.sh

if [ "$(uname)" = "Darwin" ]; then
    step "Unit tests" bash tests/unit-tests.sh
else
    SUMMARY="$SUMMARY\n  - Unit tests skipped (macOS only)"
fi

if [ "$RUN_SECURITY" -eq 1 ]; then
    step "Build the app" ./package.sh --app-only
    step "App security check" bash security/app-security-check.sh
fi
[ "$RUN_MSCP" -eq 1 ]  && step "NIST baseline audit of this Mac (mSCP)" bash security/mscp-audit.sh
[ "$RUN_SONAR" -eq 1 ] && step "SonarQube analysis" bash security/sonar-scan.sh

echo; echo "════ Summary ════"
printf "%b\n" "$SUMMARY"
exit $STATUS
