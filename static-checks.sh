#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Edwin Pijper. Part of this project; see the LICENSE file.
#
# Source checks: license headers, risky code patterns, shell syntax, project settings, docs.
# Runs on any system with bash (no Swift needed). SwiftLint and ShellCheck are used when installed.
#
#   ./tests/static-checks.sh
set -uo pipefail
cd "$(dirname "$0")/.."

PASS=0; WARN=0; FAIL=0
pass()    { echo "  PASS  $*"; PASS=$((PASS + 1)); }
warn()    { echo "  WARN  $*"; WARN=$((WARN + 1)); }
fail()    { echo "  FAIL  $*"; FAIL=$((FAIL + 1)); }
section() { echo; echo "== $* =="; }

SWIFT_FILES=$(ls Sources/*.swift tests/*.swift 2>/dev/null)
SHELL_FILES=$(ls package.sh diagnose.sh test-all.sh tests/*.sh security/*.sh 2>/dev/null)
# This file contains the search patterns themselves, so it is left out of the pattern searches
SHELL_SCAN_FILES=$(echo "$SHELL_FILES" | grep -v '^tests/static-checks.sh$')

# Prints the lines of the given files that match a pattern, without lines that are only a comment.
code_matches() {   # $1 = extended regex, rest = files
    local pattern="$1"; shift
    grep -nE -- "$pattern" "$@" 2>/dev/null | grep -vE '^[^:]+:[0-9]+:[[:space:]]*(//|#)' || true
}

# ── 1. License headers ───────────────────────────────────────
section "License headers (GPL-3.0-or-later)"
missing=""
for f in $SWIFT_FILES $SHELL_FILES Resources/make_icns.py config.env; do
    [ -f "$f" ] && ! grep -q "SPDX-License-Identifier: GPL-3.0-or-later" "$f" && missing="$missing $f"
done
if [ -z "$missing" ]; then pass "every source file and script has an SPDX license header"
else fail "no SPDX license header in:$missing"; fi

if [ -f LICENSE ]; then
    pass "LICENSE file exists"
    if [ "$(wc -l < LICENSE | tr -d ' ')" -ge 500 ]; then pass "LICENSE contains the full license text"
    else warn "LICENSE holds only the notice. Download the full text: curl -o LICENSE https://www.gnu.org/licenses/gpl-3.0.txt"; fi
else
    fail "LICENSE file is missing"
fi

# ── 2. Risky code ────────────────────────────────────────────
section "Risky code patterns in Sources/"
found="$(code_matches '\bProcess\(\)|NSTask|\bsystem\(|\bpopen\(|NSAppleScript|posix_spawn|\bexecv[pe]?\(' Sources/*.swift)"
if [ -z "$found" ]; then pass "no running of other programs (Process, system, popen, AppleScript)"
else fail "code that starts other programs:"; echo "$found" | sed 's/^/        /'; fi

found="$(code_matches 'URLSession|URLRequest|NSURLConnection|CFNetwork|NWConnection|import Network|\bsocket\(|getaddrinfo' Sources/*.swift)"
if [ -z "$found" ]; then pass "no network code (the app works fully offline)"
else fail "network code found:"; echo "$found" | sed 's/^/        /'; fi

found="$(code_matches 'dlopen|dlsym|\.load\(\)|NSClassFromString|unsafeBitCast' Sources/*.swift)"
if [ -z "$found" ]; then pass "no dynamic loading of code"
else fail "dynamic code loading found:"; echo "$found" | sed 's/^/        /'; fi

# (the address in the standard Apple property list header is only a name, not a connection)
found="$(code_matches 'http://' Sources/*.swift package.sh diagnose.sh config.env | grep -v 'www.apple.com/DTDs/PropertyList' || true)"
if [ -z "$found" ]; then pass "no insecure http:// addresses"
else fail "insecure http:// address:"; echo "$found" | sed 's/^/        /'; fi

found="$(code_matches 'try!|as!' Sources/*.swift)"
if [ -z "$found" ]; then pass "no forced try/cast (try!, as!)"
else warn "forced try/cast can crash the app:"; echo "$found" | sed 's/^/        /'; fi

found="$(grep -nE 'BEGIN (RSA|EC|OPENSSH|DSA)? ?PRIVATE KEY' -r Sources tests security package.sh config.env 2>/dev/null || true)"
if [ -z "$found" ]; then pass "no private keys in the project"
else fail "private key found:"; echo "$found" | sed 's/^/        /'; fi

found="$(code_matches '(password|passwd|api[_-]?key|secret|credential)[[:space:]]*[:=]' Sources/*.swift package.sh config.env)"
if [ -z "$found" ]; then pass "no hard-coded passwords or keys"
else warn "check these lines for hard-coded secrets:"; echo "$found" | sed 's/^/        /'; fi

if grep -q "0o600" Sources/main.swift; then pass "lock file is created with owner-only permissions (0600)"
else warn "lock file permissions (0o600) not found in main.swift"; fi

# ── 3. Shell scripts ─────────────────────────────────────────
section "Shell scripts"
for f in $SHELL_FILES config.env; do
    if bash -n "$f" 2>/dev/null; then pass "$f: syntax ok"; else fail "$f: syntax error"; fi
done
if grep -q "set -euo pipefail" package.sh; then pass "package.sh stops on errors (set -euo pipefail)"
else warn "package.sh does not use set -euo pipefail"; fi
found="$(code_matches 'curl[^|]*\|[[:space:]]*(ba|z)?sh|chmod[[:space:]]+(-R[[:space:]]+)?777|\beval[[:space:]]' $SHELL_SCAN_FILES)"
if [ -z "$found" ]; then pass "no curl|sh, chmod 777 or eval in the scripts"
else fail "risky shell code:"; echo "$found" | sed 's/^/        /'; fi
if command -v shellcheck >/dev/null; then
    if shellcheck -S warning $SHELL_FILES >/dev/null 2>&1; then pass "ShellCheck: no warnings"
    else warn "ShellCheck reports warnings: run  shellcheck -S warning $SHELL_FILES"; fi
else
    echo "  skip  ShellCheck not installed (brew install shellcheck)"
fi

# ── 4. SwiftLint ─────────────────────────────────────────────
section "SwiftLint"
if command -v swiftlint >/dev/null; then
    if swiftlint lint --quiet --strict --config .swiftlint.yml >/dev/null 2>&1; then pass "SwiftLint: no violations"
    else warn "SwiftLint reports violations: run  swiftlint lint --config .swiftlint.yml"; fi
else
    echo "  skip  SwiftLint not installed (brew install swiftlint)"
fi

# ── 5. Project settings ──────────────────────────────────────
section "Project settings (config.env)"
if ( source ./config.env && [ -n "$APP_NAME" ] && [ -n "$EXECUTABLE_NAME" ] && [ -n "$BUNDLE_ID" ] \
     && [ -n "$VERSION" ] && [ -n "$BUILD_NUMBER" ] && [ -n "$MIN_MACOS" ] ); then
    pass "all required variables have a value"
else
    fail "config.env: a required variable is empty"
fi
VERSION_VALUE="$( source ./config.env && echo "$VERSION" )"
BUILD_VALUE="$( source ./config.env && echo "$BUILD_NUMBER" )"
BUNDLE_VALUE="$( source ./config.env && echo "$BUNDLE_ID" )"
if echo "$VERSION_VALUE" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$'; then pass "VERSION $VERSION_VALUE has the form x.y.z"
else fail "VERSION '$VERSION_VALUE' is not of the form x.y.z"; fi
if echo "$BUILD_VALUE" | grep -qE '^[0-9]+$'; then pass "BUILD_NUMBER is a number"
else fail "BUILD_NUMBER '$BUILD_VALUE' is not a number"; fi
if echo "$BUNDLE_VALUE" | grep -qE '^[A-Za-z0-9.-]+$'; then pass "BUNDLE_ID uses only allowed characters"
else fail "BUNDLE_ID '$BUNDLE_VALUE' has characters that are not allowed"; fi
case "$BUNDLE_VALUE" in
    com.example.*) warn "BUNDLE_ID is still the placeholder $BUNDLE_VALUE: use your own before you distribute the app" ;;
    *) pass "BUNDLE_ID is not the placeholder" ;;
esac
if grep -q "Edwin Pijper" config.env LICENSE Sources/*.swift 2>/dev/null; then
    warn "the placeholder 'Edwin Pijper' is still in the project (copyright holder)"
else
    pass "copyright holder filled in"
fi
if grep -q "NSAppTransportSecurity\|NSAllowsArbitraryLoads" package.sh; then fail "package.sh weakens App Transport Security"
else pass "Info.plist template has no App Transport Security exceptions"; fi

# ── 6. Resources and documentation ───────────────────────────
section "Resources and documentation"
if [ -f Resources/AppIcon.icns ] && [ "$(head -c 4 Resources/AppIcon.icns)" = "icns" ]; then pass "AppIcon.icns is a valid icns file"
else fail "Resources/AppIcon.icns is missing or not an icns file"; fi
if [ -f Resources/AppIcon.png ] && [ "$(head -c 8 Resources/AppIcon.png | od -An -c | tr -d ' \n')" = '211PNG\r\n032\n' ]; then pass "AppIcon.png is a PNG file"
else warn "Resources/AppIcon.png is missing or not a PNG"; fi

# Defaults in README must match Config.swift
mismatch=""
for key in $(grep -oE 'static let [A-Za-z]+' Sources/Config.swift | awk '{print $3}'); do
    cfg="$(grep -E "static let $key\b" Sources/Config.swift | sed -E 's/^[^=]*=[[:space:]]*//; s/[[:space:]]*\/\/.*$//; s/[[:space:]]//g')"
    row="$(grep -E "^\| \`$key\` \|" README.md | head -1 | awk -F'|' '{print $3}' | tr -d '` ')"
    if [ -n "$row" ] && [ "$row" != "$cfg" ]; then mismatch="$mismatch $key(README=$row,Config=$cfg)"; fi
done
if [ -z "$mismatch" ]; then pass "default values in the README match Config.swift"
else fail "README and Config.swift differ:$mismatch"; fi

for key in $(grep -oE 'static let [A-Za-z]+' Sources/Config.swift | awk '{print $3}'); do
    [ "$key" = "soundAlarmDefault" ] && key2="soundAlarmDefault" || key2="$key"
    grep -q "\`$key2\`" README.md || warn "setting $key is not described in the README"
done

echo
echo "Result: $PASS passed, $WARN warnings, $FAIL failed"
[ "$FAIL" -eq 0 ]
