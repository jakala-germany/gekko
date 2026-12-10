#!/bin/bash
# Builds the iOS system runner (XCUITest) into dist/gekko-ios-runner (xctestrun + products), relocatable, and the agent
# into dist/gekko-ios-agent. The same for the Apple TV simulator: dist/gekko-tvos-runner and dist/gekko-tvos-agent.
# With --device it builds only the runner for a physical iPhone, signed for your team, into dist/gekko-ios-device-runner.
#
#   scripts/build-ios-runner.sh                                   simulator runners + agents (what a release ships)
#   scripts/build-ios-runner.sh --device --team TEAMID [--bundle-prefix gekko.teamid] [--udid UDID] [--install]
#
# A device runner is signed, so it cannot be part of a release: build it once per team. The bundle prefix must be one
# your team can register as App IDs (default: gekko.<teamid in lower case>). --install copies it to
# $GEKKO_HOME/runners (default ~/.gekko/runners), where gekko finds it without any setting. --udid builds for that
# connected iPhone and registers it with the team, which a team without devices (a Personal Team) needs first.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# The release version is what Hello answers; it goes into the Info.plist of both products. The release workflow passes
# it as VERSION_NAME; a local build takes the one in gradle.properties.
VERSION="${VERSION_NAME:-$(sed -n 's/^VERSION_NAME=//p' "$ROOT/gradle.properties" | head -n 1)}"
VERSION="${VERSION:-unknown}"

DEVICE=0
TEAM=""
PREFIX=""
UDID=""
INSTALL=0
while [ $# -gt 0 ]; do
  case "$1" in
    --device) DEVICE=1 ;;
    --team) TEAM="${2:?--team needs a team id}"; shift ;;
    --bundle-prefix) PREFIX="${2:?--bundle-prefix needs a value}"; shift ;;
    --udid) UDID="${2:?--udid needs a UDID}"; shift ;;
    --install) INSTALL=1 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
  shift
done

cd "$ROOT/system-runner-ios"
xcodegen generate -q

if [ "$DEVICE" -eq 1 ]; then
  [ -n "$TEAM" ] || { echo "--device needs --team TEAMID (your Apple developer team)" >&2; exit 2; }
  if [ -z "$PREFIX" ]; then
    PREFIX="gekko.$(printf '%s' "$TEAM" | tr '[:upper:]' '[:lower:]')"
  fi
  DESTINATION=(-destination 'generic/platform=iOS')
  if [ -n "$UDID" ]; then
    DESTINATION=(-destination "id=$UDID" -allowProvisioningDeviceRegistration)
  fi
  rm -rf build-device ../dist/gekko-ios-device-runner
  xcodebuild build-for-testing -project GekkoRunner.xcodeproj -scheme GekkoRunner \
    "${DESTINATION[@]}" -derivedDataPath build-device -allowProvisioningUpdates \
    DEVELOPMENT_TEAM="$TEAM" CODE_SIGN_STYLE=Automatic GEKKO_BUNDLE_PREFIX="$PREFIX" GEKKO_VERSION="$VERSION" -quiet
  mkdir -p ../dist/gekko-ios-device-runner
  cp -R build-device/Build/Products/Debug-iphoneos ../dist/gekko-ios-device-runner/
  XCTESTRUN="$(ls build-device/Build/Products/*.xctestrun | head -n 1)"
  cp "$XCTESTRUN" ../dist/gekko-ios-device-runner/GekkoRunner.xctestrun
  cd ..
  if [ "$INSTALL" -eq 1 ]; then
    TARGET="${GEKKO_HOME:-$HOME/.gekko}/runners"
    mkdir -p "$TARGET"
    rm -rf "$TARGET/gekko-ios-device-runner"
    cp -R dist/gekko-ios-device-runner "$TARGET/"
    echo "Installed the device runner to $TARGET/gekko-ios-device-runner"
  fi
  echo "Built dist/gekko-ios-device-runner (bundle prefix $PREFIX, team $TEAM)"
  exit 0
fi

rm -rf build ../dist/gekko-ios-runner
xcodebuild build-for-testing -project GekkoRunner.xcodeproj -scheme GekkoRunner \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build GEKKO_VERSION="$VERSION" -quiet
mkdir -p ../dist/gekko-ios-runner
cp -R build/Build/Products/Debug-iphonesimulator ../dist/gekko-ios-runner/
cp build/Build/Products/*.xctestrun ../dist/gekko-ios-runner/GekkoRunner.xctestrun
(cd ../dist && zip -qr gekko-ios-runner.zip gekko-ios-runner)

# The runner for the Apple TV simulator (it presses the buttons of the remote); inside build/, which is not tracked
rm -rf ../dist/gekko-tvos-runner
xcodebuild build-for-testing -project GekkoRunner.xcodeproj -scheme GekkoRunnerTV \
  -destination 'generic/platform=tvOS Simulator' -derivedDataPath build/tvos GEKKO_VERSION="$VERSION" -quiet
mkdir -p ../dist/gekko-tvos-runner
cp -R build/tvos/Build/Products/Debug-appletvsimulator ../dist/gekko-tvos-runner/
cp build/tvos/Build/Products/*.xctestrun ../dist/gekko-tvos-runner/GekkoRunner.xctestrun
(cd ../dist && zip -qr gekko-tvos-runner.zip gekko-tvos-runner)
cd ..
xcodebuild -scheme GekkoAgent -destination 'generic/platform=iOS Simulator' -derivedDataPath build-agent build -quiet
rm -rf dist/gekko-ios-agent && mkdir -p dist/gekko-ios-agent
cp -R build-agent/Build/Products/Debug-iphonesimulator/PackageFrameworks/GekkoAgent.framework dist/gekko-ios-agent/
scripts/stamp-agent-version.sh dist/gekko-ios-agent/GekkoAgent.framework "$VERSION"
codesign --force --sign - dist/gekko-ios-agent/GekkoAgent.framework
(cd dist && zip -qr gekko-ios-agent.zip gekko-ios-agent)

# The agent for the Apple TV simulator: dyld refuses a library that was built for another platform
xcodebuild -scheme GekkoAgent -destination 'generic/platform=tvOS Simulator' -derivedDataPath build-agent/tvos build -quiet
rm -rf dist/gekko-tvos-agent && mkdir -p dist/gekko-tvos-agent
cp -R build-agent/tvos/Build/Products/Debug-appletvsimulator/PackageFrameworks/GekkoAgent.framework dist/gekko-tvos-agent/
scripts/stamp-agent-version.sh dist/gekko-tvos-agent/GekkoAgent.framework "$VERSION"
codesign --force --sign - dist/gekko-tvos-agent/GekkoAgent.framework
(cd dist && zip -qr gekko-tvos-agent.zip gekko-tvos-agent)
echo "Built dist/gekko-ios-runner, dist/gekko-ios-agent, dist/gekko-tvos-runner and dist/gekko-tvos-agent"
