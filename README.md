# gekko

[![Release](https://img.shields.io/github/v/release/jakala-germany/gekko)](https://github.com/jakala-germany/gekko/releases)
[![Maven Central](https://img.shields.io/maven-central/v/io.github.jakala-germany/gekko-agent-android)](https://central.sonatype.com/namespace/io.github.jakala-germany)
[![CI](https://img.shields.io/github/actions/workflow/status/jakala-germany/gekko/ci.yml?branch=main)](https://github.com/jakala-germany/gekko/actions/workflows/ci.yml)
[![License](https://img.shields.io/github/license/jakala-germany/gekko)](LICENSE)

**G**enerate and **E**xecute with **K**otlin to **K**eep-green through **O**bservation

<p align="center">
  <img src="docs/hero.png" alt="gekko, the mascot, taps an Android phone, an iOS simulator and a browser, reads a three-line YAML test and gets healing help from an LLM: UI tests, written once" width="100%">
</p>

gekko runs **UI tests written once in YAML on Android, iOS and the web** (Chromium, Firefox and WebKit). It is built to replace slow, hand-written UI-test suites.

https://github.com/user-attachments/assets/221b71c0-87d5-4141-b0df-c3e5ea8f4fcd

## What it does

- **Fast.** On Android and iOS an in-app agent reads the UI tree directly and taps through accessibility actions; on the web a script injected into the page does the same: steps take 10 ms to about 1 s.
- **TV apps.** Android TV / Google TV and Apple TV simulators are driven with the remote: `pressKey: down`, `assertFocused`, and `pressKey` with `until` to move the focus to an element (and to find a focus trap). See [TV](skills/gekko-author/references/format.md#tv-android-tv-apple-tv).
- **Write once.** One test file, shared ids, optional `platform:` on steps (one name or a list), `do` or `until` where the platforms differ.
- **Reusable flows.** Login or onboarding is defined once and reused with `use:`. A folder with a `group.yaml` makes its tests share one login: the setup flows run once, the tests follow in one session, and a failed setup skips them.
- **Panes.** A screen is written once, in `panes/login.yaml`: its elements (one selector, or one per platform), what proves it is shown and the actions you do on it. Tests say `tap: login.submit`, `assertPane: login` or `use: login.signIn`, so a renamed id is fixed in one file, not in every test. See [panes](skills/gekko-author/references/format.md#panes).
- **Mock the backend.** A `mock` step answers the app's network requests from a file instead of the real backend, on Android, iOS simulators and the web: a known profile, an error, a slow answer, an empty list. Nothing changes in the app, and a test undoes every mock when it ends. See [network mocks](skills/gekko-author/references/format.md#network-mocks) and [where they work](skills/gekko-author/references/format.md#where-mocks-work): OkHttp and `HttpURLConnection` on Android, `URLSession` on iOS simulators, every request of the page on the web. Needs gekko 1.3.0.
- **LLM only where it helps.** A tester describes a scenario; Claude (their own subscription) writes and repairs the steps. CI replays the compiled steps, and no model decides whether a test passes.
- **Self-healing on request.** With `--heal`, a missing id does not fail the run: a model picks the element that fits the step's intent, and a warning lists exactly what was missing and what was used instead.

How the CLI, the in-app agent, the system runner and the web bridge fit together: [How gekko works](docs/how-it-works.md).

## Quick start

From zero to a first passing test on an Android app. You need `adb` and a running emulator or device (API 24 or newer).

1. **Install the CLI** (macOS arm64, Linux x64 or Windows x64) and put `~/.local/bin` on your `PATH`:

   ```bash
   curl -fsSL https://raw.githubusercontent.com/jakala-germany/gekko/1.10.0/scripts/install.sh | bash -s -- 1.10.0
   gekko --version
   ```

   On Windows run this in PowerShell instead; it installs to `%USERPROFILE%\.gekko\bin` and adds that folder to your `PATH`, so open a new terminal afterwards. In Git Bash the `curl ... | bash` command above works too and hands over to `install.ps1`:

   ```powershell
   & ([scriptblock]::Create((irm https://raw.githubusercontent.com/jakala-germany/gekko/1.10.0/scripts/install.ps1))) -Version 1.10.0
   gekko --version
   ```

2. **Add the agent to the debug build.** In the app module (`mavenCentral()` must be in the `pluginManagement` and `dependencyResolutionManagement` repositories of `settings.gradle.kts`):

   ```kotlin
   plugins { id("io.github.jakala-germany.gekko") version "1.10.0" }
   gekko { variants.set(listOf("debug")) }
   ```

3. **Give the elements your test touches an id**: the search tab `Home.Tab.Search` and the search field `Search.Field`, set with `Modifier.testTag("Search.Field")` in Compose or a view id.
4. **Install the debug build** on the emulator: `./gradlew installDebug`.
5. **Create `ui-tests/gekko.yaml`** with the application id (add `androidActivity` when the app has several launcher activities):

   ```yaml
   app:
     android: com.example.app
   ```

6. **Look at the app** from `ui-tests/`. `launch` prints `ok` once the agent answers, `tree` lists the ids on screen:

   ```bash
   gekko launch --fresh
   gekko tree
   ```

7. **Write `ui-tests/tests/first.yaml`**:

   ```yaml
   name: Search is reachable
   steps:
     - say: Open the search
       do: { tap: { id: Home.Tab.Search } }
     - say: The search field is shown
       do: { assertVisible: { id: Search.Field } }
   ```

8. **Run it**: `gekko check && gekko run`

`ui-tests/` can also be a repository of its own, which is what the CI templates expect.

The `gekko-setup` skill does steps 2, 4 and 5 for you and checks the result (see [Setting up an app](#setting-up-an-app)).

**iOS app?** Steps 2 and 4 are Android only. Instead:

1. Build a Debug simulator app (a `.app`).
2. In `gekko.yaml` set `app.ios` (the bundle id) and `ios.agentFramework: installed`.
3. Give the elements an `.accessibilityIdentifier(...)` with the same strings as in step 3.
4. Install and look at the app on a booted simulator. A simulator UDID after `-s` selects iOS by itself; without `-s` add `--platform ios`:

   ```bash
   gekko install --platform ios App.app
   gekko launch --platform ios --fresh
   gekko tree --platform ios
   ```

   Run the tests with `gekko run --platform ios`.

Details: [iOS app in the `gekko-setup` skill](skills/gekko-setup/SKILL.md#ios-app). An iPhone on a USB cable needs the agent in a debug build and a runner signed for your team: see [iPhones](#iphones-physical-devices).

**Web app?** Nothing goes into the app, so steps 2 and 4 are not needed. Needs gekko 1.2.0. Instead:

1. Install Playwright and a browser once (needs Node.js 18 or newer): `gekko install -s firefox`.
2. In `gekko.yaml` set `app.web` (the URL of the app).
3. Give the elements a `data-testid` with the same strings as in step 3.
4. Look at the app. A browser name after `-s` (`chromium`, `firefox`, `webkit`) selects the web by itself:

   ```bash
   gekko launch -s firefox --fresh
   gekko tree -s firefox
   ```

   Run the tests with `gekko run -s firefox`.

Details: [Web app in the `gekko-setup` skill](skills/gekko-setup/SKILL.md#web-app).

## A test

![gekko types a test on a typewriter: say is the intent, do is the action and until is the check.](docs/img/a-test-is-a-sentence.png)

```yaml
name: Search
tags: [smoke]
steps:
  - say: Complete the onboarding                  # the tester's intent; stays stable
    do: { use: onboarding-complete }              # reusable flow, named feature-screen-functionality
  - say: Search for a term
    do: { type: { id: Search.Field, value: gekko } }
  - say: Open the first result
    do: { tap: { id: Search.Result.0 } }
    until: { assertVisible: { id: Detail.Title } }    # repeat the tap if it was swallowed
    attempts: 4
  - say: Check that sharing is offered
    platform: android
    do: { assertVisible: { id: Detail.Share.Button } }
```

- `say` is the intent in the tester's words; `do` is exactly one action.
- `until` is the state the step must reach, `attempts` repeats `do` and `until`.
- `platform:` limits a step to a platform (`android`, `ios`, `web` or a list); ids can be shared or `{ android: a, ios: b, web: c }`.
- A folder with a `group.yaml` is a group: its `setup:` flows (a login) run once and its tests share that session. Needs gekko 1.2.0.

### Panes

An id that is copied into thirty tests breaks thirty tests. A pane writes a screen once, with its elements, what proves it is shown and the actions you do on it; tests refer to it by name.

```yaml
# panes/login.yaml
identity: [title, email]                  # all visible: the login is on screen
elements:
  title: { id: Login.Title }
  email: { id: Login.Email }
  submit:                                 # one selector per platform, where they differ
    android: { id: login_submit }
    ios:     { text: "Sign in" }
actions:
  signIn:
    params: [user]
    steps:
      - say: Enter the user
        do: { type: { element: email, value: "${user}" } }
      - say: Submit
        do: { tap: submit }
```

```yaml
# tests/login.yaml
steps:
  - say: Sign in with the test account          # waits for the login pane first
    do: { use: login.signIn, with: { user: "${env.TEST_USER}" } }
  - say: The home screen is shown
    do: { assertPane: home }
```

A renamed id is fixed in one file. `gekko check` names an unknown element with a hint and warns about elements nothing uses; a failed step says which element it was and which pane is on screen; `gekko tree` marks the elements it knows. Needs gekko 1.3.0.

Every action, selector, variable and the rules of the format: [Test and flow format](skills/gekko-author/references/format.md).

## Running tests

```bash
gekko devices                              # adb serials, booted simulators, iPhones on a USB cable and running web sessions
gekko tree                                 # what is on screen (ids, texts, actions, pane elements)
gekko tree --format idb                    # the same in the shape of idb's tree (iOS); --format adb: uiautomator dump (Android)
gekko check                                # read all tests, flows and panes, no device needed
gekko run                                  # every test on the attached device
gekko run --tags smoke --junit out.xml     # tagged tests only, with a JUnit file
gekko run -s firefox                       # a web app in a browser
gekko run --heal claude                    # let a model fill in for missing ids
```

`gekko run` exits with 0 when all tests passed, 1 when a test failed, 2 on a usage, YAML, configuration or version problem and 3 on a device, agent or runner problem or an app crash. A failed test leaves `screenshot.png`, `tree.txt` and `failure.json` in `gekko-results/<test>/`.

All commands, flags, exit codes, `gekko.yaml` and environment variables: [CLI reference](skills/gekko-setup/references/cli.md). Several devices and shards: [How gekko works](docs/how-it-works.md#running-on-several-devices).

## Self-healing

![When a step fails, a model picks the matching existing element and the run continues with a warning report.](docs/img/self-healing.png)

- **Source.** `--heal` always names where the model comes from: `claude` (the local CLI, the tester's own subscription), `opencode` or `api` (an OpenAI-compatible endpoint, for CI).
- **What it does.** The model only chooses an existing element for a `tap`, `type` or `scroll` step; the kind of the step never changes and typed text always comes from the test. Without `--heal` a missing element fails and nothing is guessed.
- **What you see.** A healed step passes with a warning and an entry in `gekko-heal-report.md`. `--junit-healed` writes a second JUnit file with one failed testcase per healed step, which the CI templates publish as a separate check that never fails the job.

Sources, rules and the CI setup: [Heal in the CLI reference](skills/gekko-setup/references/cli.md#heal).

## Setting up an app

| Android | iOS | Web |
|---|---|---|
| ![The Android agent springs out of the app like a jack-in-the-box when the app launches: no app code needed.](docs/img/setup-android-agent.png) | ![On iOS the agent is injected into the simulator app at launch, before main(), and the app stays untouched.](docs/img/setup-ios-agent.png) | ![On the web gekko slips a read-only script into the browser page; the app stays untouched.](docs/img/setup-web-agent.png) |

- **Android.** The Gradle plugin from the quick start adds the agent to the variants you list. It starts itself and needs no app code. It also lets tests answer the app's network requests from files (`mock` steps; `gekko { networkMocks.set(false) }` switches that off).
- **iOS.** Nothing in the app: the CLI injects `GekkoAgent.framework` into the **simulator** app at launch. The settings are in the iOS note of the quick start.
- **iPhone.** A device build is signed, so the agent cannot be injected: see [iPhones](#iphones-physical-devices).
- **Web.** Nothing in the app either: gekko opens `app.web` in a browser it controls through Playwright and injects a script that only reads the page. Elements are named by `data-testid` (or `flt-semantics-identifier` for Flutter web), text and accessible labels. The settings are in the web note of the quick start and the `web:` keys of the [CLI reference](skills/gekko-setup/references/cli.md#gekkoyaml).
- **Versions.** Keep the plugin version and the CLI version in step; the CLI refuses an agent or runner with another protocol number and says what to update.
- **Skills.** `gekko-setup` wires an Android app, an iOS app, a web app or a test repo (including CI workflows); `gekko-author` is the daily loop for writing and repairing tests with Claude.

Step by step with the checks: [`gekko-setup`](skills/gekko-setup/SKILL.md).

### iPhones (physical devices)

An iPhone on a USB cable works with `-s <UDID>`, `--devices` and `gekko devices` (`ios <UDID> (physical)`) like a simulator, with these differences:

- **Needs.** Xcode 27 (gekko runs `xcrun devicectl`), iOS 17 or newer, a USB cable, Developer Mode on, *Settings › Developer › Enable UI Automation* on, the phone unlocked (set Auto-Lock to *Never* for the run) and an Apple developer team that can sign for it (Xcode signed in to that team: the runner and the app are built with automatic signing).
- **The app.** A device build is signed, so gekko cannot inject the agent as it does on simulators. Add the `GekkoAgent` product of this Swift package to the **debug** configuration of the app (never to a build for users) and build it for the device (`Debug-iphoneos`). Name the build in `ios.deviceApp` (an `.ipa`, an `.app` or a zip with an `.app`) or pass it with `--app`. The agent stays dormant until gekko starts the app.
- **The system runner.** It is signed for your team and therefore not part of the release: build it once with `scripts/build-ios-runner.sh --device --team TEAMID --install` (needs `xcodegen`; the bundle prefix defaults to `gekko.<teamid>`, `--bundle-prefix` sets another, so it never claims App IDs of another team; `--udid <UDID>` builds for that phone and registers it with the team, which a team without devices, such as a Personal Team, needs first). `ios.deviceRunnerDir` or `GEKKO_IOS_DEVICE_RUNNER_DIR` name another place.
- **Trust.** The first app of a developer that is not in the App Store does not start until the phone trusts that developer: *Settings › General › VPN & Device Management*, the developer, *Trust* (the phone needs internet for it). iOS forgets the trust when the last app of that developer is removed, so after `gekko uninstall` or `--uninstall` the next run needs it again.
- **Fresh start.** Nothing can clear the data of one app on a phone from outside, so every test uninstalls and reinstalls the build (`ios.deviceApp` or `--app` is needed). That also resets the permissions; the keychain survives an uninstall.
- **What does not work.** `--record`, `setPermissions`, `ios.permissions` and network mocks fail with a message (answer a permission prompt with `tap: { text: Allow, system: true }`); what an iOS simulator cannot do, an iPhone cannot do either. An Apple TV works as a simulator only.
- **Try it.** `scripts/e2e-ios-device.sh -s <UDID> --team <TEAMID>` builds the sample app and the runner, runs the sample tests and leaves everything in `build/e2e-device/`. A run with `GEKKO_DEBUG=1` logs every `devicectl` call.

## In CI

[`jakala-germany/setup-gekko-cli-action`](https://github.com/jakala-germany/setup-gekko-cli-action) (its tag is the gekko version) installs the CLI and the runners from the release, puts `gekko` on the `PATH` and removes everything when the job is done. Pin it to the commit of its tag:

```yaml
- uses: jakala-germany/setup-gekko-cli-action@ce8f9cfffa85e99b1d830821bec5c209927845d3 # 1.10.0
  with:
    version: 1.10.0
    ios: true                                                   # also the iOS runner and agent (macOS runners)
                                                                # web needs only Node.js, see the CLI reference
- run: gekko run --tags smoke
```

Workflow templates for pull requests, nightly runs and an app repository are in [`skills/gekko-setup/assets/workflows/`](skills/gekko-setup/assets/workflows/). Web tests need no emulator, only Node.js on the runner. Details and a web job: [In CI in the CLI reference](skills/gekko-setup/references/cli.md#in-ci).

## Requirements

- **Host:** macOS arm64, Linux x64 or Windows x64 (iOS needs macOS). The CLI is a native binary and needs no JVM, no Perl and no shell; `--heal api` uses `curl` (Windows 10 and newer ship it). On Windows `~/.gekko` is `%USERPROFILE%\.gekko`.
- **Android:** `adb` (on Windows the platform-tools of the Android SDK on your `PATH`); the agent needs minSdk 21, the emulator or device that runs the tests API 24 (Android 7.0) or newer.
- **iOS:** simulators with iOS 15 or newer, Xcode with a simulator; iPhones on a USB cable with iOS 17 or newer and Xcode 27 (`xcrun devicectl`), see [iPhones](#iphones-physical-devices).
- **Web:** Node.js 18 or newer; `gekko install --platform web` downloads Playwright and the browsers (on Linux CI add `--with-deps`).
- **Compatibility:** semver from 1.0 for the YAML format, `gekko.yaml`, the CLI and the Gradle plugin; details in the [CLI reference](skills/gekko-setup/references/cli.md).
- **Limits:** Android-only actions, API levels, SwiftUI taps, groups and the web are listed in [How gekko works](docs/how-it-works.md#limits).

## Security

- **The agent belongs in debug builds, never in a build for users.** It can tap anything and read the whole UI; a store build that contains it is a remote control for the app.
- **Test credentials belong in the environment** (`env:` in `gekko.yaml`), never in test files. Add `.env` and `gekko-results*/` to `.gitignore`.

How the command servers are protected and how to report a vulnerability: [SECURITY.md](SECURITY.md).

## Contributing

Build, test and repository layout are in [CONTRIBUTING.md](CONTRIBUTING.md), releases in [RELEASE.md](RELEASE.md) and changes in [CHANGELOG.md](CHANGELOG.md).

## License

Apache License 2.0, see [LICENSE](LICENSE).
