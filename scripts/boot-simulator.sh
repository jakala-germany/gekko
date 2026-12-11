#!/bin/bash
# Prints the UDID of a booted simulator whose name matches $1 (iPhone, Apple TV), or boots the first available one and
# prints its UDID. Does not wait for the boot to finish (xcrun simctl bootstatus UDID -b does), so CI can boot the
# simulator while it builds. Used by e2e-ios.sh, e2e-tvos.sh and CI.
set -euo pipefail

NAME="${1:?usage: boot-simulator.sh <name pattern, e.g. iPhone>}"
UDID="$(xcrun simctl list devices booted | grep -E "$NAME" | sed -n 's/.*(\([0-9A-F-]\{36\}\)) (Booted).*/\1/p' | head -n 1 || true)"
if [ -z "$UDID" ]; then
  UDID="$(xcrun simctl list devices available | grep -E "$NAME" | head -n 1 | sed -n 's/.*(\([0-9A-F-]\{36\}\)).*/\1/p' || true)"
  [ -n "$UDID" ] || { echo "no $NAME simulator available${2:+ ($2)}" >&2; exit 1; }
  xcrun simctl boot "$UDID" >&2
fi
echo "$UDID"
