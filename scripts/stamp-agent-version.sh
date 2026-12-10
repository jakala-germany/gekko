#!/bin/bash
# Writes the release version into the Info.plist of a built GekkoAgent.framework: GekkoVersion (what Hello answers) gets
# the full version, CFBundleShortVersionString and CFBundleVersion its numeric part (1.8.0 of 1.8.0-SNAPSHOT), the only
# form Apple accepts there. Run it before signing the framework.
#
#   scripts/stamp-agent-version.sh path/to/GekkoAgent.framework VERSION
set -euo pipefail
FRAMEWORK="${1:?needs the path of GekkoAgent.framework}"
VERSION="${2:?needs the version}"
PLIST="$FRAMEWORK/Info.plist"

NUMERIC="${VERSION%%-*}"
if ! [[ "$NUMERIC" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]]; then
  NUMERIC="0.0.0"
fi

plutil -replace GekkoVersion -string "$VERSION" "$PLIST"
plutil -replace CFBundleShortVersionString -string "$NUMERIC" "$PLIST"
plutil -replace CFBundleVersion -string "$NUMERIC" "$PLIST"
