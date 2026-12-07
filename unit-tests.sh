#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Edwin Pijper. Part of this project; see the LICENSE file.
#
# Unit tests: compiles tests/TestRunner.swift together with the files in Sources/
# (without Sources/main.swift) and runs the result. Needs the Xcode Command Line Tools.
#
#   ./tests/unit-tests.sh              run the tests
#   STRICT=1 ./tests/unit-tests.sh     also treat compiler warnings as errors
set -euo pipefail
cd "$(dirname "$0")/.."
source ./config.env

command -v swiftc >/dev/null || { echo "swiftc not found. Install the Command Line Tools: xcode-select --install" >&2; exit 1; }
[ "$(uname)" = "Darwin" ] || { echo "The unit tests only run on macOS (they use AppKit and IOKit)." >&2; exit 1; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

cp tests/TestRunner.swift "$WORK/main.swift"      # the test runner is the program's entry point

SOURCES=()
for f in "$SOURCE_DIR"/*.swift; do
    [ "$(basename "$f")" = "main.swift" ] || SOURCES+=("$f")
done

FLAGS=()
[ "${STRICT:-0}" = "1" ] && FLAGS+=(-warnings-as-errors)

echo "▶ Compiling the tests"
swiftc ${FLAGS[@]+"${FLAGS[@]}"} -o "$WORK/BatteryAlertTests" "${SOURCES[@]}" "$WORK/main.swift"

echo "▶ Running the tests"
"$WORK/BatteryAlertTests"
