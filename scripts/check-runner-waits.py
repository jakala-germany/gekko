#!/usr/bin/env python3
"""Checks that the iOS system runner's touches do not wait for the app to be idle.

Usage: python3 -I scripts/check-runner-waits.py <log of the iOS system runner>

The log is what xcodebuild writes for the runner (/tmp/gekko-ios-runner-<udid>.log). XCUITest logs every touch as an
activity (`t = 1.23s Press ...`) and what it does for it one level deeper; a wait for the app to be idle shows there as
`Wait for <bundle id> to idle`. The runner skips those waits (#75): an app that animates without end never got idle,
and every touch waited a minute. Fails when a touch waited, or when the log has no touch at all, so that a log of a run
that did not touch anything does not pass.
"""
import re
import sys

ACTIVITY = re.compile(r"^\s*t =\s*[0-9.]+s( +)(.*)$")
TOUCHES = ("Tap ", "Double tap ", "Press ", "Swipe ")


def main():
    if len(sys.argv) != 2:
        print(__doc__.strip().splitlines()[2], file=sys.stderr)
        return 2
    touches = 0
    waited = []
    touch = None
    with open(sys.argv[1], encoding="utf-8", errors="replace") as file:
        for line in file:
            match = ACTIVITY.match(line.rstrip("\n"))
            if not match:
                continue
            depth, text = len(match.group(1)), match.group(2)
            if touch is not None and depth <= touch[0]:
                touch = None
            if touch is None and text.startswith(TOUCHES):
                touch = (depth, text)
                touches += 1
            elif touch is not None and text.startswith("Wait for ") and text.endswith(" to idle"):
                waited.append(f"{touch[1][:100]} -> {text}")
    if touches == 0:
        print("check-runner-waits: the runner log has no touch", file=sys.stderr)
        return 1
    if waited:
        print(f"check-runner-waits: {len(waited)} of the runner's touches waited for the app to be idle:", file=sys.stderr)
        for entry in waited[:10]:
            print(f"  {entry}", file=sys.stderr)
        return 1
    print(f"check-runner-waits: none of the runner's {touches} touches waited for the app to be idle")
    return 0


if __name__ == "__main__":
    sys.exit(main())
