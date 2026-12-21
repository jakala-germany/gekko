#!/bin/bash
# Boots the iPhone and Apple TV simulators that e2e-ios.sh and e2e-tvos.sh pick (a booted one, or the first available
# one) and launches a stock app on each, so the data migration of a fresh simulator and its first app start are done
# before the tests. CI runs it in the background while it builds; on a fresh runner that takes minutes off the first
# test. It never fails: what it could not do, the e2e scripts do again.
# Usage: scripts/warm-simulators.sh    (log it to a file outside the repository: xcodebuild watches the package root)
set -uo pipefail

say() {
  echo "$(date -u +%H:%M:%S) $*"
}

# The UDID of a booted simulator whose name matches $1, or of the first available one: the rule of the e2e scripts
pick() {
  local udid
  udid="$(xcrun simctl list devices booted | grep -E "$1" | sed -n 's/.*(\([0-9A-F-]\{36\}\)) (Booted).*/\1/p' | head -n 1)"
  if [ -z "$udid" ]; then
    udid="$(xcrun simctl list devices available | grep -E "$1" | head -n 1 | sed -n 's/.*(\([0-9A-F-]\{36\}\)).*/\1/p')"
  fi
  echo "$udid"
}

# Boots the simulator named like $1 and launches the app $2 on it
warm() {
  local name="$1" app="$2" udid start
  udid="$(pick "$name")"
  if [ -z "$udid" ]; then
    say "$name: no simulator available, nothing to warm"
    return
  fi
  start=$SECONDS
  say "$name: booting $udid"
  xcrun simctl boot "$udid" 2>/dev/null || true
  if ! xcrun simctl bootstatus "$udid" -b >/dev/null; then
    say "$name: did not boot"
    return
  fi
  say "$name: booted after $((SECONDS - start)) s"
  if xcrun simctl launch "$udid" "$app" >/dev/null; then
    say "$name: launched $app after $((SECONDS - start)) s"
    xcrun simctl terminate "$udid" "$app" >/dev/null 2>&1 || true
  else
    say "$name: could not launch $app"
  fi
}

warm 'iPhone' com.apple.Preferences &
warm 'Apple TV' com.apple.TVSettings &
wait
say "warm-up done"
