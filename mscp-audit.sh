#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Edwin Pijper. Part of this project; see the LICENSE file.
#
# Checks THIS MAC against a NIST baseline with the macOS Security Compliance Project (mSCP).
#
# Important: mSCP audits the configuration of the Mac (FileVault, firewall, Gatekeeper, password policy, ...),
# not the code of this app. Use it for the build and test machine, or the Macs the app runs on.
# This script only runs mSCP's CHECK mode: it never changes a setting (it never uses --fix).
#
# Needs: macOS, git, Python 3, an internet connection and an administrator password (sudo).
#   ./security/mscp-audit.sh
set -uo pipefail
cd "$(dirname "$0")/.."
source ./security/mscp.env

[ "$(uname)" = "Darwin" ] || { echo "mSCP only runs on macOS." >&2; exit 2; }
REPORT_DIR="${REPORT_DIR:-reports}"
mkdir -p "$REPORT_DIR"
REPORT="$PWD/$REPORT_DIR/mscp-${MSCP_BASELINE}-$(date +%Y%m%d-%H%M%S).txt"

run_check() {   # $1 = compliance script
    echo "▶ Running the compliance check (check only, nothing is changed). sudo asks for your password."
    sudo zsh "$1" --check 2>&1 | tee "$REPORT"
    echo
    echo "Full output saved in $REPORT"
    echo "mSCP also writes its own audit results (org.${MSCP_BASELINE}.audit.plist); see the mSCP wiki on the compliance script."
    echo "Non-compliant items are normal on a personal Mac. Decide per item whether you want to fix it."
}

# Already have a compliance script
if [ -n "$MSCP_COMPLIANCE_SCRIPT" ]; then
    [ -f "$MSCP_COMPLIANCE_SCRIPT" ] || { echo "MSCP_COMPLIANCE_SCRIPT not found: $MSCP_COMPLIANCE_SCRIPT" >&2; exit 2; }
    run_check "$MSCP_COMPLIANCE_SCRIPT"
    exit 0
fi

for tool in git "$MSCP_PYTHON"; do
    command -v "$tool" >/dev/null || { echo "$tool not found. Install it first (xcode-select --install includes git; Python 3 from python.org or Homebrew)." >&2; exit 2; }
done

# ── Which branch? (one per macOS version) ────────────────────
if [ -z "$MSCP_BRANCH" ]; then
    case "$(sw_vers -productVersion | cut -d. -f1)" in
        13) MSCP_BRANCH="ventura" ;;
        14) MSCP_BRANCH="sonoma" ;;
        15) MSCP_BRANCH="sequoia" ;;
        26) MSCP_BRANCH="tahoe" ;;
    esac
fi
if [ -z "$MSCP_BRANCH" ]; then
    echo "The mSCP branch for macOS $(sw_vers -productVersion) is not known to this script." >&2
    echo "Branches in the mSCP repository:" >&2
    git ls-remote --heads "$MSCP_REPO" | sed 's#.*refs/heads/#   #' >&2
    echo "Choose the one for your macOS version and run:  MSCP_BRANCH=<branch> ./security/mscp-audit.sh" >&2
    exit 2
fi

# ── Download or update mSCP ──────────────────────────────────
echo "▶ mSCP branch '$MSCP_BRANCH', baseline '$MSCP_BASELINE', folder $MSCP_DIR"
if [ ! -d "$MSCP_DIR/.git" ]; then
    git clone --quiet --branch "$MSCP_BRANCH" "$MSCP_REPO" "$MSCP_DIR" \
        || { echo "Cloning failed. Does the branch '$MSCP_BRANCH' exist? (git ls-remote --heads $MSCP_REPO)" >&2; exit 2; }
else
    git -C "$MSCP_DIR" fetch --quiet origin
    git -C "$MSCP_DIR" checkout --quiet "$MSCP_BRANCH" || { echo "Branch '$MSCP_BRANCH' not found in $MSCP_DIR" >&2; exit 2; }
    git -C "$MSCP_DIR" pull --quiet --ff-only || echo "(could not update mSCP; using the downloaded version)"
fi

cd "$MSCP_DIR" || exit 2

# ── Python environment ───────────────────────────────────────
if [ -f requirements.txt ]; then
    [ -d .venv ] || "$MSCP_PYTHON" -m venv .venv
    # shellcheck disable=SC1091
    source .venv/bin/activate
    pip install --quiet -r requirements.txt || { echo "Installing the Python requirements of mSCP failed." >&2; exit 2; }
fi

# ── Generate the baseline and the compliance script ──────────
if [ ! -f scripts/generate_baseline.py ]; then
    echo "This version of mSCP has no scripts/generate_baseline.py (newer command line: ./mscp.py)." >&2
    echo "Generate the compliance script yourself, as described in the quick guide:" >&2
    echo "   https://pages.nist.gov/macos_security/welcome/quick-guide" >&2
    echo "then run:  MSCP_COMPLIANCE_SCRIPT=/path/to/${MSCP_BASELINE}_compliance.sh $OLDPWD/security/mscp-audit.sh" >&2
    exit 2
fi

python scripts/generate_baseline.py -k "$MSCP_BASELINE" || { echo "Generating the baseline failed. List the baselines: python scripts/generate_baseline.py -l" >&2; exit 2; }
BASELINE_FILE=""
for candidate in "build/baselines/$MSCP_BASELINE.yaml" "baselines/$MSCP_BASELINE.yaml"; do
    [ -f "$candidate" ] && BASELINE_FILE="$candidate" && break
done
[ -n "$BASELINE_FILE" ] || { echo "Baseline file for $MSCP_BASELINE not found after generating it." >&2; exit 2; }

python scripts/generate_guidance.py -s "$BASELINE_FILE" || { echo "Generating the compliance script failed." >&2; exit 2; }
SCRIPT="$(ls "build/$MSCP_BASELINE/"*_compliance.sh 2>/dev/null | head -1)"
[ -n "$SCRIPT" ] || { echo "Compliance script not found in build/$MSCP_BASELINE/" >&2; exit 2; }

cd - >/dev/null || exit 2
run_check "$MSCP_DIR/$SCRIPT"
