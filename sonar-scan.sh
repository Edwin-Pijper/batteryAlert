#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Edwin Pijper. Part of this project; see the LICENSE file.
#
# Sends the source code to SonarQube for analysis (settings: sonar-project.properties).
#
# Needs:  - a SonarQube server (SonarQube Server Developer Edition or higher analyzes the Swift code;
#           the free Community Build does not analyze Swift)
#         - sonar-scanner:  brew install sonar-scanner
#         - two environment variables (the token is read from the environment, so it never appears in
#           the process list or in the shell history of this script):
#               export SONAR_HOST_URL="https://sonarqube.example.com"
#               export SONAR_TOKEN="..."      # SonarQube: My Account > Security > Generate Tokens
#
#   ./security/sonar-scan.sh
set -euo pipefail
cd "$(dirname "$0")/.."
source ./config.env

: "${SONAR_HOST_URL:?Set SONAR_HOST_URL, for example: export SONAR_HOST_URL=https://sonarqube.example.com}"
: "${SONAR_TOKEN:?Set SONAR_TOKEN (create one in SonarQube: My Account > Security > Generate Tokens)}"
command -v sonar-scanner >/dev/null || { echo "sonar-scanner not found. Install it: brew install sonar-scanner" >&2; exit 1; }

case "$SONAR_HOST_URL" in
    https://*|http://localhost*|http://127.0.0.1*) ;;
    *) echo "Warning: $SONAR_HOST_URL is not https. The token and the source code are sent over an unencrypted connection." >&2 ;;
esac

# SONAR_HOST_URL and SONAR_TOKEN are picked up by sonar-scanner from the environment
sonar-scanner -Dsonar.projectVersion="$VERSION"
echo "✔ Analysis sent. Open the project in SonarQube to see the results: $SONAR_HOST_URL/dashboard?id=BatteryAlert"
