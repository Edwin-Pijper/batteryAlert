#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Edwin Pijper. Part of this project; see the LICENSE file.
#
# Security checks on the BUILT app (macOS only). Read-only: nothing is changed.
# Every check shows the NIST SP 800-53 Rev. 5 control it supports (a self-assessment, not a certification).
#
#   ./security/app-security-check.sh                     checks build/BatteryAlert.app
#   ./security/app-security-check.sh path/to/Some.app    checks another app
set -uo pipefail
cd "$(dirname "$0")/.."
source ./config.env

[ "$(uname)" = "Darwin" ] || { echo "This check only runs on macOS." >&2; exit 2; }
APP="${1:-$BUILD_DIR/$APP_NAME.app}"
[ -d "$APP" ] || { echo "App not found: $APP. Build it first: ./package.sh --app-only" >&2; exit 2; }

BIN="$APP/Contents/MacOS/$EXECUTABLE_NAME"
PLIST="$APP/Contents/Info.plist"
REPORT_DIR="${REPORT_DIR:-reports}"
mkdir -p "$REPORT_DIR"
REPORT="$REPORT_DIR/app-security-$(date +%Y%m%d-%H%M%S).txt"

PASS=0; WARN=0; FAIL=0
pass() { echo "  PASS  [$1] $2"; PASS=$((PASS + 1)); }
warn() { echo "  WARN  [$1] $2"; WARN=$((WARN + 1)); }
fail() { echo "  FAIL  [$1] $2"; FAIL=$((FAIL + 1)); }
info() { echo "  info  $*"; }
section() { echo; echo "== $* =="; }
plist_get() { /usr/libexec/PlistBuddy -c "Print :$1" "$PLIST" 2>/dev/null; }

{
echo "App security check: $APP"
echo "Date: $(date)   macOS: $(sw_vers -productVersion)   Architecture: $(uname -m)"

# ── Code signature ───────────────────────────────────────────
section "Code signature and integrity"
if codesign --verify --deep --strict "$APP" 2>/dev/null; then
    pass "SI-7, CM-14" "the code signature is valid and the app has not been modified"
else
    fail "SI-7, CM-14" "the code signature is invalid or missing (codesign --verify failed)"
fi

SIGINFO="$(codesign -dvv "$APP" 2>&1)"
if echo "$SIGINFO" | grep -q "Signature=adhoc"; then
    warn "CM-14" "ad-hoc signature: fine on the Mac that built it; other Macs show a Gatekeeper warning (use a Developer ID, see README)"
elif echo "$SIGINFO" | grep -q "Authority=Developer ID Application"; then
    pass "CM-14" "signed with a Developer ID certificate"
else
    warn "CM-14" "signed with another certificate: $(echo "$SIGINFO" | grep '^Authority=' | head -1)"
fi

if echo "$SIGINFO" | grep -Eq 'flags=0x[0-9a-f]+\([^)]*runtime'; then
    pass "SI-7" "hardened runtime is enabled"
else
    warn "SI-7" "hardened runtime is not enabled (needed for notarization; package.sh turns it on with a Developer ID)"
fi

if spctl --assess --type execute "$APP" >/dev/null 2>&1; then
    pass "CM-14" "Gatekeeper accepts the app"
else
    warn "CM-14" "Gatekeeper rejects the app (expected for an ad-hoc signed app)"
fi

if xcrun stapler validate "$APP" >/dev/null 2>&1; then
    pass "SI-7" "the app is notarized (ticket attached)"
else
    warn "SI-7" "the app is not notarized (needs an Apple Developer account, see README)"
fi

# ── Least privilege and functionality ────────────────────────
section "Least privilege and functionality"
ENT="$(codesign -d --entitlements :- "$APP" 2>/dev/null | tr -d '\0')"
if [ -z "$(echo "$ENT" | tr -d '[:space:]')" ]; then
    pass "AC-6, CM-7" "the app requests no special entitlements"
else
    info "entitlements: $(echo "$ENT" | grep -o 'com\.apple\.[A-Za-z0-9._-]*' | tr '\n' ' ')"
    if echo "$ENT" | grep -Eq 'get-task-allow|allow-unsigned-executable-memory|disable-library-validation|allow-jit|allow-dyld-environment-variables|disable-executable-page-protection|cs\.debugger'; then
        fail "AC-6, CM-7" "the app has an entitlement that weakens the hardened runtime"
    else
        pass "AC-6, CM-7" "no entitlement that weakens the hardened runtime"
    fi
fi

FIRST_ARCH="$(lipo -archs "$BIN" 2>/dev/null | awk '{print $1}')"
LIBS="$(otool -arch "$FIRST_ARCH" -L "$BIN" 2>/dev/null | tail -n +2)"
if echo "$LIBS" | grep -Eq 'CFNetwork|Network\.framework|NetworkExtension|WebKit|JavaScriptCore'; then
    fail "CM-7, SC-7" "the app links against network or web frameworks"
else
    pass "CM-7, SC-7" "the app links against no network or web framework"
fi
if nm -arch "$FIRST_ARCH" -u "$BIN" 2>/dev/null | grep -Eq '_(socket|connect|getaddrinfo|sendto|recvfrom)$|NSURLSession|NSURLConnection'; then
    fail "CM-7, SC-7" "the program uses networking functions"
else
    pass "CM-7, SC-7" "the program uses no networking functions (works fully offline)"
fi
EMBEDDED="$(find "$APP/Contents" \( -name '*.dylib' -o -name '*.framework' -o -name '*.xpc' \) 2>/dev/null | head -5)"
if [ -z "$EMBEDDED" ]; then pass "CM-7, SR-4" "no embedded third-party libraries"
else warn "CM-7, SR-4" "embedded libraries (check where they come from): $EMBEDDED"; fi

# ── Info.plist ───────────────────────────────────────────────
section "Info.plist"
BUNDLE_ID_VALUE="$(plist_get CFBundleIdentifier)"
case "$BUNDLE_ID_VALUE" in
    com.example.*) warn "CM-8" "bundle identifier is still the placeholder: $BUNDLE_ID_VALUE" ;;
    "") fail "CM-8" "bundle identifier is missing" ;;
    *) pass "CM-8" "bundle identifier: $BUNDLE_ID_VALUE" ;;
esac
if plist_get NSAppTransportSecurity >/dev/null; then fail "SC-8" "Info.plist has App Transport Security exceptions"
else pass "SC-8" "no App Transport Security exceptions"; fi
USAGE="$(plutil -p "$PLIST" 2>/dev/null | grep -o 'NS[A-Za-z]*UsageDescription' | tr '\n' ' ')"
if [ -z "$USAGE" ]; then pass "AC-6" "the app asks for no access to camera, microphone, contacts, location or files"
else warn "AC-6" "the app declares privacy access: $USAGE"; fi
[ -n "$(plist_get LSMinimumSystemVersion)" ] && info "minimum macOS: $(plist_get LSMinimumSystemVersion)"
info "menu bar only (LSUIElement): $(plist_get LSUIElement)"

# ── Files ────────────────────────────────────────────────────
section "Files in the app"
WRITABLE="$(find "$APP" ! -type l -perm -0002 2>/dev/null | head -5)"
if [ -z "$WRITABLE" ]; then pass "AC-3, CM-5" "no file in the app can be changed by every user"
else fail "AC-3, CM-5" "world-writable files in the app: $WRITABLE"; fi
if [ -f "$APP/Contents/Resources/LICENSE" ] && [ "$(wc -l < "$APP/Contents/Resources/LICENSE" | tr -d ' ')" -ge 500 ]; then
    pass "CM-10" "the full GPLv3 license text is inside the app"
else
    warn "CM-10" "the full GPLv3 license text is not inside the app (curl -o LICENSE https://www.gnu.org/licenses/gpl-3.0.txt, then rebuild)"
fi
info "architectures: $(lipo -archs "$BIN" 2>/dev/null)"
info "SHA-256 of the program: $(shasum -a 256 "$BIN" | awk '{print $1}')"
if xattr -p com.apple.quarantine "$APP" >/dev/null 2>&1; then info "the app has the quarantine flag (downloaded from the internet)"; fi
info "the app writes only: its preferences, ~/Library/Logs/$APP_NAME.log and a lock file in the temporary folder"

echo
echo "Result: $PASS passed, $WARN warnings, $FAIL failed"
echo "Report saved in $REPORT"
} 2>&1 | tee "$REPORT"

# Exit code of the checks (the subshell above ran inside a pipe)
grep -q "^Result: .* 0 failed$" "$REPORT"
