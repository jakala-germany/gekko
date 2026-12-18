#!/bin/bash
# Runs examples/sample-tests on an iOS simulator with the freshly built CLI; used by CI, works locally too.
# Needs: ./gradlew :cli:linkReleaseExecutableMacosArm64, ./scripts/build-ios-runner.sh, ./scripts/build-sample-ios.sh
set -euo pipefail
cd "$(dirname "$0")/.."

GEKKO="${GEKKO:-cli/build/bin/macosArm64/${GEKKO_BUILD:-release}Executable/gekko.kexe}"
GEKKO="$(cd "$(dirname "$GEKKO")" && pwd)/$(basename "$GEKKO")"
OUT=build/e2e
rm -rf "$OUT" && mkdir -p "$OUT"

# A booted iPhone simulator, or the first available iPhone
UDID="$(xcrun simctl list devices booted | grep -E 'iPhone' | sed -n 's/.*(\([0-9A-F-]\{36\}\)) (Booted).*/\1/p' | head -n 1 || true)"
if [ -z "$UDID" ]; then
  UDID="$(xcrun simctl list devices available | grep -E 'iPhone' | head -n 1 | sed -n 's/.*(\([0-9A-F-]\{36\}\)).*/\1/p')"
  [ -n "$UDID" ] || { echo "no iPhone simulator available" >&2; exit 1; }
  xcrun simctl boot "$UDID"
fi
xcrun simctl bootstatus "$UDID" -b

"$GEKKO" --version
"$GEKKO" install sample-ios/build/Sample.app --project examples/sample-tests --platform ios -s "$UDID"
status=0
"$GEKKO" run --project examples/sample-tests --platform ios -s "$UDID" --exclude-tags broken,android-only,web-only,location,tv \
  --junit "$OUT/junit.xml" --output "$OUT/results" 2>&1 | tee "$OUT/run.log" || status=$?
# What XCUITest did for every touch of the system runner, kept with the results also when a test failed
cp "/tmp/gekko-ios-runner-$UDID.log" "$OUT/runner.log" 2>/dev/null || true
[ "$status" -eq 0 ] || exit "$status"

# XCUITest waits after a touch until the app reports that it handled it; the runner cuts that wait to half a second
xcrun simctl spawn "$UDID" log show --last 30m --style compact --predicate 'process == "testmanagerd"' \
  > "$OUT/testmanagerd.log" 2>/dev/null || true
if ! grep -q "implicit confirmation interval 0.5" "$OUT/testmanagerd.log"; then
  echo "the system runner must cut the confirmation of its touches to 0.5 s (testmanagerd's log does not say so)" >&2
  exit 1
fi

# XCUITest waits before and after a touch until the app is idle, which an app that animates without end never is: the
# runner skips those waits, so none of its touches in the run (one test touches a screen that pulses forever) waited
python3 -I scripts/check-runner-waits.py "$OUT/runner.log"

# A drag moves the list exactly as far as the finger, a fast swipe flings it, a slow one does not
./scripts/check-touches.sh "$OUT/run.log"

# iOS has no back key: pressing it fails with exit 1 and says so. The in-app agent hands the key to the system runner,
# which refuses it as well
"$GEKKO" launch --project examples/sample-tests --platform ios -s "$UDID"
status=0
refusal="$("$GEKKO" press-key back --project examples/sample-tests --platform ios -s "$UDID" 2>&1)" || status=$?
if [ "$status" -ne 1 ] || ! grep -qi "no back key" <<<"$refusal"; then
  echo "pressing back on iOS must fail with exit 1 and say there is no back key, got $status: $refusal" >&2
  exit 1
fi

# The in-app agent and the system runner call every element by the same role (a client cannot choose which of them reads
# the screen): compare both trees of the main screen and of a sheet with one of each kind of control
DEVICE=(--project examples/sample-tests --platform ios -s "$UDID")
read_trees() {
  "$GEKKO" tree --json "${DEVICE[@]}" > "$OUT/$1-agent.json"
  "$GEKKO" tree --json --system "${DEVICE[@]}" > "$OUT/$1-runner.json"
}
"$GEKKO" assert --id sample.controls "${DEVICE[@]}"
read_trees main
python3 -I scripts/check-roles.py "$OUT/main-agent.json" "$OUT/main-runner.json" \
  sample.name=TextField sample.password=SecureTextField sample.greet=Button sample.list=ScrollView sample.time=DatePicker
"$GEKKO" tap --id sample.controls "${DEVICE[@]}"
"$GEKKO" assert --id sample.controls.done "${DEVICE[@]}"
read_trees controls
python3 -I scripts/check-roles.py "$OUT/controls-agent.json" "$OUT/controls-runner.json" \
  Controls=NavigationBar sample.controls.header=Text sample.controls.notes=TextView sample.controls.slider=Slider \
  sample.controls.stepper=Stepper sample.controls.done=Button "Search?=SearchField" \
  "sample.controls.switch?=Switch"
"$GEKKO" tap --id sample.controls.done "${DEVICE[@]}"

# A screen of UIKit views. The agent reads a table row as a cell, as the system runner does, and sends the accessibility
# label and value of a button that shows another title. Both say which row and which of two plain buttons that keep
# their choice in their accessibility value is selected, and that the others are not. A tap on a bar button acts once. A touch at a point (tapAt, which
# clients other than the CLI send) reaches what a finger there would: the action of a bar button made from an image,
# which draws it with a button nothing listens to, and the button of an overlay rather than the smaller button below it
"$GEKKO" tap --id sample.uikit "${DEVICE[@]}"
"$GEKKO" assert --id sample.uikit.result --text "Result: none" "${DEVICE[@]}"
read_trees uikit
python3 -I scripts/check-roles.py "$OUT/uikit-agent.json" "$OUT/uikit-runner.json" \
  sample.uikit.row.1=Cell sample.uikit.labelled=Button sample.uikit.search=TextField sample.uikit.searchbar=SearchField
expect_field() {
  local got reader
  for reader in ${4:-agent}; do
    got="$(python3 -I scripts/node-of.py "$OUT/uikit-$reader.json" "$1" "$2")"
    if [ "$got" != "$3" ]; then
      echo "the $reader must give $1 the $2 \"$3\", got \"$got\" (see $OUT/uikit-$reader.json)" >&2
      exit 1
    fi
  done
}
expect_field sample.uikit.labelled description "Go further"
expect_field sample.uikit.labelled value "3 of 5"
expect_field sample.uikit.row.1 selected false "agent runner"
expect_field sample.uikit.day selected true "agent runner"
expect_field sample.uikit.week selected false "agent runner"
expect_field sample.uikit.week value Off "agent runner"
expect_field sample.uikit.labelled selected "" "agent runner"
"$GEKKO" tap --id sample.uikit.settings "${DEVICE[@]}"
"$GEKKO" assert --id sample.uikit.result --text "Result: settings 1" "${DEVICE[@]}"
tap_at() {
  read -r x y <<<"$(python3 -I scripts/node-of.py "$OUT/uikit-agent.json" "$1" center)"
  python3 -I scripts/agent-call.py "$UDID" "{\"type\": \"tapAt\", \"x\": $x, \"y\": $y}"
}
tap_at sample.uikit.settings
"$GEKKO" assert --id sample.uikit.result --text "Result: settings 2" "${DEVICE[@]}"
"$GEKKO" tap --id sample.uikit.overlay.open "${DEVICE[@]}"
"$GEKKO" assert --id sample.uikit.overlay "${DEVICE[@]}"
tap_at sample.uikit.behind
"$GEKKO" assert --id sample.uikit.result --text "Result: overlay closed" "${DEVICE[@]}"
"$GEKKO" tap --id sample.uikit.close "${DEVICE[@]}"

# A permission prompt covers the app, which stays active below it, so its agent cannot see the prompt: gekko asks the
# system runner, reads the prompt, does not tap through it to the app, and a plain tap answers it. A prompt that stays up
# (a check below failed) blocks the next run, so it is answered whatever happens.
trap '"$GEKKO" tap --text "Don’t Allow" --timeout 500 "${DEVICE[@]}" >/dev/null 2>&1 || true' EXIT
"$GEKKO" launch --fresh "${DEVICE[@]}"
"$GEKKO" tap --id sample.permission "${DEVICE[@]}"
"$GEKKO" tree --json "${DEVICE[@]}" > "$OUT/alert.json"
if ! grep -Eq '"role": ?"Alert"' "$OUT/alert.json"; then
  echo "the tree while a permission prompt is up must be the prompt (role Alert), see $OUT/alert.json" >&2
  exit 1
fi
status=0
blocked="$("$GEKKO" tap --id sample.greet --timeout 1000 "${DEVICE[@]}" 2>&1)" || status=$?
if [ "$status" -ne 1 ] || ! grep -q "system alert" <<<"$blocked"; then
  echo "a tap on the app below a prompt must fail with exit 1 and name the alert, got $status: $blocked" >&2
  exit 1
fi
"$GEKKO" tap --text "Allow While Using App" "${DEVICE[@]}"
"$GEKKO" assert --id sample.permission.result --text "Location: allowed" "${DEVICE[@]}"

status=0
"$GEKKO" run --project examples/sample-tests --platform ios -s "$UDID" --tags broken --exclude-tags tv --output "$OUT/failing" || status=$?
if [ "$status" -ne 1 ]; then
  echo "a failing test must exit with 1, got $status" >&2
  exit 1
fi
echo "iOS end to end passed"
