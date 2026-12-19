# Changelog

## [Snapshot]

[Snapshot]: https://github.com/jakala-germany/gekko/compare/1.10.0...HEAD

**New**

- Upcoming additions go here

**Changed**

- A step while the app is in the background (after `home`, `back` from its last screen, another app in front) goes to the
  system runner at once instead of after a second of waiting for the app to come back. Needs the agent of this release.
- Every test starts about 0.1 s sooner: the CLI looks for the agent and the app in front every 20 ms after a start.

## [1.10.0]

[1.10.0]: https://github.com/jakala-germany/gekko/compare/1.9.0...1.10.0

**Changed**

- iOS system runner: a touch no longer waits for the app to be idle ([#75](https://github.com/jakala-germany/gekko/issues/75)). XCUITest waits before and after every touch until the app is idle, its animations included, for up to a minute; once an app started a UIView animation that repeats without end (a pulsing "live" dot) after the runner's first touch, every later touch of the runner took 61 s with Xcode 27.2. The runner skips both waits with XCUITest's own interaction options, which also makes a swipe about 2 s faster (the wait after it lasted until the list stopped moving); where those options are missing, the waits are cut to 2 s while the touch is made. Typing and keys wait as before

## [1.9.0]

[1.9.0]: https://github.com/jakala-germany/gekko/compare/1.8.1...1.9.0

**New**

- Android: the agent works in a build that is not debuggable, e.g. an internal build with R8 for testers. `run-as` is refused there, so the CLI hands the agent its key and the network mocks of a start through a provider of the agent (`adb shell content call`) instead; only adb (shell) and root may call it (it asks for `DUMP` and checks the uid of the caller). A debuggable build goes on with `run-as`. The agent and the CLI have to be of this release or newer for a build that is not debuggable

**Changed**

- The Gradle plugin no longer warns about a listed variant that is not debuggable
- The web bridge writes every operation that takes a second or more to its log (`web/logs/<session>.log` in the gekko home), with what Playwright did meanwhile; one that still runs after 5 s is written while it runs, so a hung one shows too. The texts of a request (what is typed, a URL) are left out
- The run log says how long each part of a fresh start and of the end of a test took, e.g. `(fresh start 6632ms: clear 2100 [terminate 300, wipe 200, keychain 1200, privacy 400], launch 900, agent 3200, foreground 400)` and `(test end 2400ms: mocks 50, quit 2200, settings 150)`; a part that took no time is left out
- A fresh start on an iOS simulator is faster: it does not terminate the app again when gekko stopped it at the end of the previous test and nothing started it since, it resets the app data, the keychain and the permissions at the same time, and it stops the app by ending its process instead of asking `simctl terminate`, which hung for 30 s and more on a freshly booted simulator (on CI, the first test of a run failed with `xcrun did not finish within 30s`)
- `gekko run` starts the XCUITest system runner of an iPhone simulator when the run begins, so the tests no longer wait half a minute for it when they first need it; on an Apple TV it still starts when a test needs it. The run log says how long the setup took (`(setup 8123ms: device 310, project 20, install 41000, tests 33, system runner 167)`) and `gekko install` how long the install took

**Fixed**

- The Android system runner stamps every touch with the time it was planned for instead of the time it was sent, so a fast swipe flings also on a busy machine; on a CI emulator a thread that woke up late made it a slow one now and then

## [1.8.1]

[1.8.1]: https://github.com/jakala-germany/gekko/compare/1.8.0...1.8.1

**Fixed**

- iOS and tvOS in-app agents and system runners of a release answer `hello` with the version of the release ([#67](https://github.com/jakala-germany/gekko/issues/67)); the agent framework also carries its numeric part as `CFBundleShortVersionString` and `CFBundleVersion`. Those of 1.8.0 and earlier say `1.0.0-SNAPSHOT`: the release build ignored the version it was given and took the one of `gradle.properties`. The release now checks the version of these products before it publishes them

## [1.8.0]

[1.8.0]: https://github.com/jakala-germany/gekko/compare/1.7.0...1.8.0

**New**

- iPhones on a USB cable are supported (`-s <UDID>`, `--devices`, `gekko devices` lists them as `ios <UDID> (physical)`): gekko installs, launches, screenshots and sets dark mode and location through `xcrun devicectl` (Xcode 27, iOS 17 or later) and reaches the agent and the XCUITest runner through usbmuxd, so nothing listens on the network. The app links the `GekkoAgent` package in its debug build (a signed build cannot get the agent injected); a fresh start reinstalls `ios.deviceApp` (or `--app`, which also takes an `.ipa`); the runner is built for the team with `scripts/build-ios-runner.sh --device --team TEAMID --install`. `--record` and `setPermissions` are not available on an iPhone. `scripts/e2e-ios-device.sh` tries the sample tests on a phone
- New settings `ios.deviceApp` and `ios.deviceRunnerDir` (`GEKKO_IOS_DEVICE_RUNNER_DIR`)

**Changed**

- `setLocation` ends the simulated position when the test ends on iOS simulators too (it used to stay set)
- A system runner that does not start now shows the tail of its log in the error

**Fixed**

- iOS in-app agent and system runner: a button next to a selected button is `selected: false`, as a tab or a segment that is not selected ([#61](https://github.com/jakala-germany/gekko/issues/61)). A choice made of plain buttons (a custom segmented switch) marks only the chosen one with the selected trait, so the others had no `selected` at all, and a selector `selected: false` found none of them
- iOS in-app agent: a row of a UIKit table is `selected` as its cell is (`false` when it is not), as the system runner reads it. It had no `selected`
- iOS in-app agent: `typeFocused` and `pressKey` find the text field that has the focus also when the view that UIKit made first responder lies deeper in the field than right below it, as in the field of a search bar, and pass over a search bar, which says it is first responder while its field is (before iOS 26 the field sits inside of it). They failed with "The focused element does not take text"
- iOS in-app agent: a tap on a text field asks it again for the focus when it refuses it or gives it up right away, as the field of a search controller does while the screen it is on still comes up. The tap succeeded and nothing had the focus. The iOS sample app gets a search controller, two buttons that keep their choice in their accessibility value and table rows with a disclosure indicator for the end-to-end tests, with the search bar below the title on every iOS
- Web: a test no longer fails at its start with "Failed to connect to 127.0.0.1:<port>" when the port of the web bridge refuses a connection for a moment (seen on Windows). The request that asks the running bridge for its state at the start of a test is sent again a few times, as every other request already was
- A first request to an agent or a system runner that opens its session is sent again a few times when the port refuses the connection for a moment, as every later request already was. A check whether one runs at all still answers at once

## [1.7.0]

[1.7.0]: https://github.com/jakala-germany/gekko/compare/1.6.0...1.7.0

**Changed**

- tvOS in-app agent: the full-screen keyboard that a `type` opens now hides the app below it in the tree, as for VoiceOver and XCUITest (it is modal for accessibility, see below), so a step after the `type` that looks for an element of the app does not find it while the keyboard is up. Close the keyboard first with `pressKey: menu`, as a person does with the remote

**Fixed**

- iOS in-app agent: a row of a UIKit table (iOS 18 and later) was one element whose text joins the texts of its cell, with nothing below it, so a selector on one text or image of the row found nothing. The row is now a `Cell` with the cell's own texts and images below it, as XCUITest reads it, and it can be tapped (`click`). The iOS sample app gets a screen of UIKit views (`sample.uikit`) for the end-to-end tests
- iOS in-app agent: a view that is modal for accessibility (`accessibilityViewIsModal`, such as a full-screen sheet of the app's own that stays in the window) did not hide what lies below it, so a selector matched an element of the covered screen. Its siblings are now left out of the tree, as for VoiceOver and XCUITest
- iOS in-app agent: what XCUITest reads below an element through UIKit's automation elements is now read the same way: the texts and the switch of a SwiftUI row that VoiceOver reads as one element, and all the views of a cell that hands VoiceOver only some of them (a swiped cell of SwipeCellKit offers only its actions, so its texts were missing from the tree)
- iOS in-app agent: sends the accessibility label and the value of an element apart (`description`, `value`), as the system runner does since 1.6.0, so a client that reads them gets them from both
- iOS in-app agent: `type` and `typeFocused` ask the delegate of a UIKit field before they insert the text (`textField(_:shouldChangeCharactersIn:replacementString:)`, `textView(_:shouldChangeTextIn:replacementText:)`), as the keyboard does for every key: an app that keeps what was typed there (a search screen) did not see the text, and searched for nothing. A delegate that says no gets nothing inserted
- iOS in-app agent: `pressKey: enter` in a UIKit text field asks its delegate `textFieldShouldReturn` and then sends `editingDidEndOnExit`, as the return key does. It inserted a "\n", which reaches neither, so a search screen did not search
- iOS in-app agent: a tap on a control that acts on `primaryActionTriggered` (a bar button, a button made from a UIAction) made it act twice on iOS 27, which sends that event along with `touchUpInside`: a bar button that pushes a screen pushed it twice. A control now gets `touchUpInside` when it listens to it, and `primaryActionTriggered` otherwise
- iOS in-app agent: a touch at a point (`tapAt`, which clients other than the CLI send) went to the smallest element there that could be operated: a button of the screen below a sheet of the app's own, or the button that a bar button made from an image draws it with, which nothing listens to (the answer was `ok` and nothing happened, or "Tap was not handled"). It now goes to what UIKit's hit-testing finds there and passes over a control without a target-action or UIAction for a touch, and a tap on such a control falls back to accessibility activation. `scripts/agent-call.py` sends the end-to-end tests' commands that the CLI does not send on iOS
- iOS system runner: a touch could take 5 s longer than it should: XCUITest waits after every touch until the app reports that it handled it, and some launches of an app never report it, so a snackbar that the next step should reach was gone by then. The runner cuts the wait to 0.5 s with XCUITest's own override (where that is missing it waits as before)

## [1.6.0]

[1.6.0]: https://github.com/jakala-germany/gekko/compare/1.5.0...1.6.0

**New**

- `gekko tree --format idb` prints an iOS tree in the shape of idb's accessibility tree (`COMPLETE` format: `type`, `label`, `identifier`, `value`, `frame`, `traits`, `children`), read with the system runner, so a script or tool written for idb reads gekko's tree as it is
- The iOS system runner sends the accessibility label and value of an element apart (`description`, `value`); `UiNode` has an optional `value`
- `gekko tree --format adb` prints an Android tree as the XML of `adb shell uiautomator dump` (byte for byte on Android 16), read with the system runner, so a script or tool written for the dump reads gekko's tree as it is; the app needs no gekko agent for it
- Protocol: the command `uiDump` and its answer (`DumpNode`: the values the dump writes); only the Android system runner serves it

**Fixed**

- iOS in-app agent: a row of a UIKit table (iOS 18 and later) and a bar button were in the tree twice, the second time as a child of the first with the same role and text, so a selector on that text matched two elements. A child that only repeats its parent (same role, text, id and state, inside its frame) is now one element with it, as for VoiceOver and XCUITest
- iOS in-app agent: the cells of a collection view (a UIKit collection view, a SwiftUI `List`) were in the order the collection view reuses them, not in the order they are on screen: after scrolling back, a lower row came before a higher one, and `index` picked another element than the one on screen. They are now in reading order (rows from the top, in a row from the leading edge, in a column of a row from the top), also in a section that scrolls sideways, as for VoiceOver and XCUITest. An order an app sets itself (`accessibilityElements` of the collection view) is read the same way

## [1.5.0]

[1.5.0]: https://github.com/jakala-germany/gekko/compare/1.4.0...1.5.0

**New**

- The iOS and tvOS system runner answers the new command `systemAlert` with `{"type": "systemAlert", "present": true}` while a system alert is on screen, from `springboard.alerts.firstMatch.exists` ([#51](https://github.com/jakala-germany/gekko/issues/51)): a client that talks the protocol itself asks it before it trusts the agent's `appInForeground: true`, which an alert over an active app does not change. No change of the protocol version: every other server answers `unsupported` and leaves the command out of the list in `hello`
- `gekko tree --system` prints the tree the system runner reads instead of the in-app agent's, to compare them. `scripts/e2e-ios.sh` does that for the sample app (`scripts/check-roles.py`) and fails when the two give an element different roles

**Changed**

- iOS: a system alert over an app that stays active is no longer tapped through ([#51](https://github.com/jakala-germany/gekko/issues/51)). The prompt of SpringBoard (a permission) covers the app, which stays `active` below it, so its agent answered `foreground` with `appInForeground: true` and the CLI kept asking it: `gekko tree` showed the app and not the prompt, a tap on the prompt's button went to the app below it and the prompt stayed up. Before a command that reads the screen or touches it (a tree, a tap, a key, a scroll, a swipe, ...) the CLI now asks the system runner `systemAlert` and sends the command to the runner while an alert is up, so `tap: { text: Allow }` answers the prompt without `system: true`. This starts the system runner with the first such command of a run (once per simulator, usually 10-30 s; it keeps running afterwards). A step that wants an element of the app while an alert is up fails and names the alert (`Element not found: ... The system alert "..." is in front of the app (buttons: Don’t Allow, Allow); answer it first, e.g. tap: { text: "Don’t Allow" }`), as does an `assertVisible` that times out: a test that passed by tapping through the prompt has to answer it first. A runner of an older release answers `unsupported` and a command then stays with the agent as before: `gekko uninstall` replaces it
- The CLI sends a request to the in-app agent, the system runner or the web bridge again (up to 3 times, after 0.1, 0.2 and 0.4 s) when the connection is refused for a moment, as seen once on Windows (`Failed to connect to InetSocketAddress(127.0.0.1:...)` in a web step); a refused connection never carried the request, so it cannot run twice. Any other failure is not repeated, and a server that is not running is still found out at once
- iOS: the in-app agent and the system runner give the same element the same `role` ([#45](https://github.com/jakala-germany/gekko/issues/45), [#44](https://github.com/jakala-germany/gekko/issues/44)), so a client does not depend on which of them reads the screen. Both use the names of the XCUITest element types (`SearchField`, `TextView`, `NavigationBar`, `Slider`, `Icon`, ...; `Text` for a text and `View` for anything else). The agent no longer sends the name of a (private) class such as `UIKitNavigationBar` or `_UIFloatingBarContainerView`, a search field is no longer a `TextField` and a multi-line text view is a `TextView`, and a heading is `Text` instead of `Header`; a row of a table or collection is a `Cell` and the bar of iOS 26 and later a `Toolbar`. The runner names every XCUITest element type, so an icon of the home screen is `Icon` and no longer `Element44`; `Element<n>` is left for a type that a later Xcode adds
- Web: a `fill` waits up to 10 s instead of 2 s for the element to be editable and stable, so a browser that is slow to start while others run no longer fails it
- Web: a `goto` is tried again (up to 3 times, 0.5 s apart) when the page fails with `net::ERR_NO_BUFFER_SPACE`, a transient error of Windows that ran out of socket buffers; any other error is not repeated

## [1.4.0]

[1.4.0]: https://github.com/jakala-germany/gekko/compare/1.3.0...1.4.0

**New**

- TV support, on Android TV / Google TV and Apple TV simulators ([#38](https://github.com/jakala-germany/gekko/issues/38)): gekko recognises a TV by itself (the leanback or television feature of an Android device, the tvOS runtime of a simulator; `gekko devices` marks it `tv`) and tests it with the remote instead of touches. `pressKey` takes the buttons `up`, `down`, `left`, `right`, `select`, `playPause` and `menu` (Android key codes through the system runner, because an app cannot inject key events into its own window; `XCUIRemote` on tvOS, where `back` is the menu button), the new step `assertFocused: { id: home.teaser, index: 1 }` waits until that element has the focus (the index is counted first, so it is the second teaser; the failure says where the focus is), and `pressKey: { key: down, until: { id: row.sports }, max: 15 }` presses until it has, failing as soon as a press did not move the focus (`focus stuck on row.news after 4 presses`: a focus trap or the end of a row). `assertFocused` and `until` work on every platform that reports the focus. A TV has no touch: `tap`, `doubleTap`, `longPress`, `scroll`, `scrollUntilVisible`, `swipe` and `drag` fail with a message that points to `pressKey`, and `type` only types into a field that already has the focus. With `--heal` a model proposes a `focus` instead of a tap on a TV. The iOS agent, the iOS system runner and the sample app are built for the tvOS simulator too: new release assets `gekko-tvos-agent.zip` and `gekko-tvos-runner.zip`, installed by `scripts/install.sh` next to the iOS ones, with `ios.tvosAgentFramework`, `ios.tvosRunnerDir`, `GEKKO_TVOS_AGENT` and `GEKKO_TVOS_RUNNER_DIR` (`ios.agentFramework: installed` serves both). No change of the protocol: the buttons are names of `pressKey`. The sample apps get a TV screen, `scripts/e2e-android-tv.sh` and `scripts/e2e-tvos.sh` run the TV tests
- Touches at a point and a drag, on Android, iOS and the web ([#34](https://github.com/jakala-germany/gekko/issues/34)): `longPress: { point: "25%,75%" }` holds a spot of the screen (or, with an `id` or a `text`, a spot of that element: `50%,50%` is its center) for a map, a chart or a canvas that has nothing to select inside, and the new `drag` step (`{ drag: { start: "50%,80%", end: "50%,30%" } }`, or `from: <selector>` for the start) moves the content under the start to the end and lets go without momentum, so nothing keeps scrolling: scroll by an exact distance, move a slider, reorder a list. The finger goes the touch slop beyond the end and rests there, so the content ends where the finger does: exact to the pixel on Android, through the agent and the runner, and to the point on iOS, through the agent and the system runner (the runner drags at XCUITest's slow speed: every other speed that was tried flung the content on by up to 490 points after a drag of more than 100 points). The protocol gets the commands `longPressAt` and `drag` (no change of the protocol version: a server that does not know them answers `unsupported`, and a client reads a version from 1.4.0 on as "has them")
- `system: true` on `swipe` and `drag` makes a real touch of the system runner instead of the in-app agent's, also on top of system UI ([#34](https://github.com/jakala-germany/gekko/issues/34))
- `scripts/e2e-android.sh` fails when the system runner is slow: a sample test forces it to hold three long presses of 900 ms and to swipe and drag, and the script checks its time ([#31](https://github.com/jakala-germany/gekko/issues/31)). The end-to-end gesture tests only ever reached the agent before, which is how the slow runner went unnoticed
- The sample apps show how far their list is scrolled (`sample.list.offset`, "Scroll: 240"), and `scripts/e2e-android.sh` and `scripts/e2e-ios.sh` check with `scripts/check-touches.sh` what the touch tests log ([#34](https://github.com/jakala-germany/gekko/issues/34)): a drag of 10 percent of the screen followed by one of 20 percent moves the list 3 times as far in all (a finger that loses the touch slop does not), and a fast swipe flings it at least 1.5 times as far as a slow one of the same length, each through the agent and through the system runner
- Typing into the field that has the focus, on Android, iOS and the web ([#32](https://github.com/jakala-germany/gekko/issues/32)): the new step `typeFocused: { value: "Ada" }` (also `gekko type-focused "Ada"`) types at the cursor of the field a tap put the focus into, the way a keyboard does, so it adds to the text where `type` finds a field and replaces its text. It waits for a field that takes text to get the focus (the step timeout), and fails when none does or when the field does not change; `system: true` types through the system runner. The protocol gets the command `typeFocused`, the node field `focused` (true on the element that has the input focus, left out otherwise; `gekko tree` prints it; the iOS system runner leaves it out, because asking for the focus takes 0.2 to 0.5 s) and the list `commands` in the answer to `hello`, which names the commands a server serves (a server older than 1.4.0 leaves it out, which a client reads as the set of 1.3.0). No change of the protocol version: a server that does not know the command answers `unsupported`, and an older client ignores the new fields. The sample apps get a password field (`sample.password`) and a readout of how long what was typed into it is (`sample.password.length`), since its text is never readable
- Pressing keys through the agents and the runners, on Android, iOS and the web ([#33](https://github.com/jakala-germany/gekko/issues/33)): the `pressKey` step takes `times` and `system` (`pressKey: { key: backspace, times: 2 }`; the plain `pressKey: enter` works as before), also as `gekko press-key backspace --times 2`. `enter`, `backspace` (erases to the left) and `tab` go to the field that has the input focus (the step waits for one and fails when none gets it), `back` and `home` to the app or the system, and the iOS simulators get `enter`, `backspace`, `tab` and `home` (`back` does not exist there and fails with the server's message). The in-app agent presses what it can inside its own windows and the system runner presses everything else, so the CLI no longer sends keys over `adb shell input keyevent` (it still closes the keyboard that way). With the keyboard up, the first `back` on Android closes it, as on a phone; on Android 13 and newer apps take back through callbacks that a key event does not reach, so the system runner presses it there. The protocol gets the command `pressKey` (`key`, `times`, `timeoutMs`): no change of the protocol version, a server that does not know it answers `unsupported`, and a client finds out from `commands` in `hello`. The key to erase to the left is called `backspace`, as it is on the web, where `delete` stays the forward delete; on Android and iOS `delete` is not a key. The sample apps greet when return is pressed in the name field
- Windows x64: the CLI runs on Windows 10 and newer for Android (`adb`), the web (Playwright) and `--heal` (`claude`, `opencode` and `api` through `curl.exe`); release asset `gekko-windows-x64.exe`. State lives in `%USERPROFILE%\.gekko`; the token, the mock files and the private temp folders get an ACL that names only the current user. iOS stays macOS only
- `scripts/install.ps1` installs the Windows binary and the Android runner to `~\.gekko\bin` (added to the user `PATH`) and removes them again with `-Uninstall`; `scripts/install.sh` hands over to it in Git Bash
- The CLI starts every program without a shell and without `perl`: the time limit, the standard input and the working directory are part of the call. Heal prompts reach `claude` and `opencode` on their standard input, and the web bridge is started detached by the CLI itself
- `gradlew.bat`, `.gitattributes` (LF everywhere) and a Windows job in CI that tests the Windows binary and, after a merge, runs the web sample tests

**Security**

- The CLI and the servers it talks to authenticate each other (protocol 2). Until now the servers checked the CLI (the iOS servers and the web bridge with a token that the CLI sent in clear text, Android by the uid of the caller) but the CLI believed any answer, so a program that listened on the port or the socket first (an app on the device, another process or user of the machine) could fail tests, return a fake tree or collect the token. Now every request and every answer is signed with HMAC-SHA256 over a nonce, the endpoint, the session of the server and the body, the key never goes over the connection, and an answer that is not signed for its request stops the run with an error that names the port. Android servers get their own key, derived from the token: the agent reads it from the private directory of the app (written with `run-as`) and the runner gets it as an argument of `am instrument`
- Text from the app under test (ids, texts, error messages, the console of a page) can no longer carry escape sequences into your terminal: the CLI turns every control character into a visible escape (`\u001b`) before it prints it or writes `tree.txt`, `console.txt`, `failure.json`, the heal report or the JUnit files, so `cat tree.txt` after a failed run is safe
- The Gradle plugin warns about a listed variant that is not debuggable: the agent only gets its key through `run-as`

**Changed**

- **Breaking:** the wire protocol is version 2. Update the CLI, the gekko Gradle plugin (or the agent dependency) and the iOS agent together; the Android and iOS system runners and the web bridge are replaced by the CLI itself, a bridge that is still running from an older gekko is ended and restarted. A CLI and a server of different protocols refuse each other with an error that says what to update
- Android: the agent only answers in a debuggable build (it gets its key through `run-as`); `gekko launch` and `gekko run` fail with a clear message for a build that is not debuggable
- Paths inside gekko use `/` on every host and `--project` and the test paths accept `\`; an absolute path may start with a drive letter
- A test whose app process is gone right after its start (on Android the late end of the `pm clear` before it killed the new process, so the agent never answered) starts the app once more instead of failing with "In-process agent did not respond"
- iOS simulators: `simctl terminate` gets 30 seconds and one more try instead of 300 seconds, so a call that hangs on a freshly booted simulator no longer fails the first test of a run
- Android: the system runner holds a `longPress` for `holdMs` and makes `swipe` and `scroll` in a fraction of a second ([#31](https://github.com/jakala-germany/gekko/issues/31)). It stepped through `UiDevice.swipe`, which waits for a frame of the runner's own process (it draws nothing) after every step, so a step took far longer than the 5 ms it was meant to: a long press of 700 ms lasted several seconds (17.8 s on one emulator) and a swipe moved too slowly to fling. The runner now injects the touches with event times of its own, and a `scroll` through it moves the content by its distance and stops (the finger no longer loses the touch slop). A `swipe` through the runner now flings as it does through the agent, so a test that swiped through it may scroll further than before
- `swipe` honours `durationMs` on every platform ([#34](https://github.com/jakala-germany/gekko/issues/34)): the Android agent moves once per frame over the duration, the Android runner (see above) and the iOS runner take as long as asked, and a short swipe flings while a long one barely moves the content past the finger. The iOS agent cannot make a fling (it set the scroll offset, whatever the duration), so on iOS a `swipe` is now a real touch of the system runner and takes about a second more
- `scrollUntilVisible` drags instead of swiping ([#34](https://github.com/jakala-germany/gekko/issues/34)): it moves the list by half a viewport per step and lets go, so a fling can no longer carry it past the element, and its nudge near a sticky bar is exact. A fling used to cover more ground on Android, so a very long list may need a higher `maxScrolls`. The web still turns the mouse wheel

**Fixed**

- Panes: run without `--project` (or with `--project ./x` or `x/`), gekko named every pane with its folder in front (`panes/sample`), so `gekko check` and `gekko run` did not find `sample`
- `scripts/install.ps1` could not be parsed by PowerShell (`$architecture:` in a message)

## [1.3.0]

[1.3.0]: https://github.com/jakala-germany/gekko/compare/1.2.0...1.3.0

**New**

- Panes: the screens of the app as page objects. A pane is a YAML file in `panes/` (`panesDir` renames the folder; its path is its name, `panes/checkout/payment.yaml` is `checkout/payment`) with named `elements` (one selector, or one per platform with `{ android, ios, web }`), an `identity` (the elements that prove the screen is shown) and `actions` (named steps with `params`). Steps refer to elements with `tap: auth/login.submit` or `{ element: auth/login.submit, index: 2 }` (the keys of the step are added to the element's, the step wins on a clash), check a screen with `assertPane: auth/login`, `until: { assertPane: ... }` and `if: { pane: ... }`, and call actions with `use: auth/login.signIn` and `with:` (also in `uses:` and in the `setup` and `teardown` of a group). An action waits for the identity of its pane before its first step. See "Panes" in the format reference
- Panes in the diagnostics: `gekko check` names unknown panes, elements and actions with a hint and warns about elements, actions and panes that nothing uses; a failed step names the element and what it stands for and the `current pane`; `gekko tree` marks the elements of the panes (`<- auth/login.email`) and prints the current pane; the heal report names the element and the pane file to fix
- The `gekko-author` skill reads `panes/`, writes steps with elements and pane actions and puts new elements into the pane instead of the test; the test-repo template's `AGENTS.md` describes the folder. `docs/how-it-works.md` has a section and an illustration for panes
- Network mocks: a `mock` step answers the requests of the app that match a URL (a glob with `*`, optionally a `method` and a `bodyContains` for GraphQL) with the content of a file below `mocks/` (`mocksDir` renames the folder), with an optional `status`, `headers` and `delayMs`; `clearMocks` takes every mock away. A test always undoes every mock when it ends, whether it passed or failed. Mock steps at the very start of a test (also in flows) are set before the app starts, so the requests the app makes while it starts are answered too. Android (OkHttp and `HttpURLConnection` of a debuggable build with the Gradle plugin, emulators and devices), iOS simulators (`URLSession`) and the web (every request of the page) are covered; a request that matches no mock goes to the real backend. The log shows every answered request and a mock that no request used is a warning (also in the JUnit file). See "Network mocks" in the format reference
- `${now(+10m)}`, `${now(-1d, 'HH:mm')}` and `${now(+10m, epochMillis)}` give a point in time relative to the clock of the device, for mock files whose times have to stay in the future
- `gekko { networkMocks.set(false) }` in the Gradle plugin switches off the OkHttp and `HttpURLConnection` hooks that the mocks need (on by default in the variants that get the agent of the same release; with `version` or `agent` set it is off unless you switch it on, because the hooks call classes that only the agent of the same release has)
- `gekko check` reports a mock file that is missing, a placeholder in it that is written wrong and a file that is no UTF-8 text (mock files are text only)
- The sample apps make a request to a host that does not exist, and `network-mock` tests show the three platforms answering it from files

**Changed**

- Android: the agent no longer reports rows of a lazy list that scrolled out of view as on screen. Compose keeps them in its tree without placing them, so their old positions made `assertNotVisible` on a scrolled-away row fail (seen on Android 15 and 16 emulators)

## [1.2.0]

[1.2.0]: https://github.com/jakala-germany/gekko/compare/1.1.0...1.2.0

**New**

- Web: gekko tests web apps in Chromium, Firefox and WebKit through Playwright, with the same YAML tests. A web app needs nothing built in: `app.web` in `gekko.yaml` names a URL (or an HTML file or folder of the project, served on `127.0.0.1`), `gekko install --platform web -s <browser>` installs Playwright and the browser (Node.js 18 or newer), and `gekko run --platform web -s firefox` or `--devices chromium,firefox,webkit` runs the tests. A web device is a named browser session that outlives a CLI call, so `gekko launch`, `gekko tree` and `gekko tap` work step by step. Elements are named by `data-testid` (or `flt-semantics-identifier`, see `web.idAttributes`), text and accessible labels
- Web: browser dialogs (`alert`, `confirm`, `prompt`, `beforeunload`) show up as the topmost window and are answered with `tap: { text: OK, system: true }`; taps, typing and scrolling bring an element of the page into view; `setDarkMode`, `setAirplaneMode` (offline), `setOrientation`, `setLocation`, `setPermissions`, `device.language`, `device.timeFormat`, `back`, `pressKey`, `openLink` and video (`--record`, as `video.webm`) work; failed tests also leave `console.txt`
- `platform:` on a step or an action takes a list: `platform: [android, web]`. A per-platform id has to name every platform that has an `app:` entry in `gekko.yaml` (Android and iOS as before)
- `scripts/install.sh --web[=chromium,firefox,webkit]` also installs Playwright and the browsers; `gekko devices` lists running web sessions
- `scripts/e2e-web.sh` and a web end-to-end job in CI run the sample tests in all three browsers; `sample-web/` is the sample app (the same ids as the Android and iOS samples), with web-only tests for dialogs, navigation, dark mode and page scrolling
- Web: `web.session: shared` (or `GEKKO_WEB_SESSION=shared`) keeps one browser context for all tests of a run, in memory only: log in once instead of in every test, or log in by hand in a visible browser (`GEKKO_WEB_HEADED=1 gekko launch`) and run the suite in that session
- Groups: a folder of tests with a `group.yaml` (`setup`, optional `teardown` and `name`) shares one start state, typically a login. The setup flows run once, the tests follow in one session without clearing the app data (a browser keeps its context), and a failed setup skips the tests (`SKIP`, JUnit `skipped`) instead of failing each. `platform:` in the `group.yaml` (`web` or a list) limits a group to those platforms, so its tests need no `platform:` on every step. A group is never split over devices or shards. The setup and teardown are reported as tests of their own
- `app.web` may name a declared variable (`https://app-${env.STAGE}.example.com/`), so one project serves every environment
- The mock location test runs on the web too (tag `location` instead of `android-only`)

**Changed**

- `Device.freshStart` takes `keepState` and `Device.endTest(config, keepSession)` is new (for groups; the defaults keep the old behavior). A test result can be `skipped`; the JUnit file has a `skipped` count
- The element lookup and waiting code of the Android agent (`com.jakala.gekko.device`: `ElementLookup`, `Waiting`, `Scrolling`, `NodeFacts`) moved from `gekko-transport-jvm` to `gekko-protocol`, which the web agent in the CLI shares; the package stays, so nothing changes for users of `gekko-transport-jvm`
- The UI node has an optional `clip` (where its ancestors cut it off) and the protocol a `wheel` command; only the web agent uses them, so the protocol number stays 1
- The CLI reference marks the diagnostic and internal environment variables as not covered by the compatibility promise and lists `GEKKO_MOCK_LOCATION`, `GEKKO_TARGET_BUNDLE_ID` and `GEKKO_TAP_VERIFY`

## [1.1.0]

[1.1.0]: https://github.com/jakala-germany/gekko/compare/1.0.0...1.1.0

**New**

- `setLocation` works on physical Android devices: the system runner feeds Android's mock location providers (`gps`, `network`), gekko switches it on as the mock location app with `appops` and ends the mock location when the test ends
- `gekko llm-check` asks the model of `--heal` one short question and prints the answer, so `GEKKO_LLM_*` (or the local CLI) can be tried without a device
- `GEKKO_LLM_CA_CERT` names the PEM file of a private CA for `--heal api`

**Fixed**

- The Android agent and the system runner answered no request on a device below API 33: the server read requests with `ByteArrayOutputStream.toString(Charset)`, which Android only has from API 33, and the error was swallowed, so every connection closed without a reply ("In-process agent did not respond")
- `setDarkMode`, `setAirplaneMode` and `device.language` fail with the API they need (29, 30, 33) on an older Android device instead of doing nothing

**Changed**

- The Android agent has minSdk 21 (was 26), so an app with a lower minSdk no longer needs `tools:overrideLibrary="com.jakala.gekko.agent"`; remove it if an earlier build asked for it. The system runner needs API 24 (was 26), and `gekko` stops with a clear error on an emulator or device older than that
- `--heal api` works over `https://` in the native binary: the request goes through `curl`, because Ktor CIO has no TLS on Kotlin/Native (the heal failed with "TLS sessions are not supported on Native platform"). `curl` must be on the `PATH`

## [1.0.0]

[1.0.0]: https://github.com/jakala-germany/gekko/releases/tag/1.0.0

First release. UI tests written once in YAML run on Android and on iOS simulators.

**Tests and flows**

- Steps with `say` (intent), `do` (exactly one action), `until` and `attempts`; reusable flows with parameters; test-level
  `uses:`; `platform:` per step; `if`, `optional`, `repeat`.
- Actions: `tap`, `doubleTap`, `longPress`, `type`, `eraseText`, `scroll`, `scrollUntilVisible`, `swipe`,
  `assertVisible`, `assertNotVisible`, `waitForAnimationToEnd`, `wait`, `back`, `pressKey`, `openLink`, `launchApp`,
  `stopApp`, `clearState`, `takeScreenshot`, `setDarkMode`, `setAirplaneMode`, `setOrientation`, `setLocation`,
  `setPermissions`, `copyText`, `hideKeyboard`, `launchPackage`, `stopPackage`.
- Selectors by `id`, `text`, `textContains`, `textMatches`, `action`, `within`, `index`, `enabled`, `checked`,
  `selected`. Scrolling uses reading directions (`down`, `up`, `start`, `end`, `left`, `right`).
- Variables: `${var.x}` from `copyText`, `${date(...)}`, `${random.email}`, `${random.number(n)}`, `${random.uuid}` and
  `${env.NAME}` for the variables `gekko.yaml` declares in `env:` (values are masked in all output).

**CLI**

- `gekko run` (tags, `--exclude-tags`, shards, several devices, `--every-device`, `--junit`, `--record`), `gekko check`,
  `gekko devices`, `install`, `uninstall`, `launch`, `tree`, `tap`, `type`, `scroll`, `assert`, `screenshot`,
  `gekko --version`.
- Exit codes: 0 passed, 1 a test failed, 2 usage, configuration or version problem, 3 device, agent or runner problem.
- `--heal claude|opencode|api` fills in for missing ids and reports what it used (`gekko-heal-report.md`,
  `--junit-healed`); assertions are only healed when the id is nowhere on the screen.

**Platforms**

- Android: in-app agent through the Gradle plugin `io.github.jakala-germany.gekko`, system runner (UiAutomator).
- iOS simulators: agent injected at launch, system runner (XCUITest).
- CLI for macOS arm64 and Linux x64; install with `scripts/install.sh` or, in CI, the setup action
  `jakala-germany/setup-gekko-cli-action`.
