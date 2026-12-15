# Helper login item registration

The Helper is launched at login through `SMAppService.loginItem(identifier:)`
(`com.sdmj76.MousecapeHelper`, the `MousecapeHelper.app` bundled at
`Mousecape.app/Contents/Library/LoginItems/`). This note explains why a rebuilt
or replaced app can stop launching the Helper at login, how the app repairs it,
and how to verify or repair it by hand.

## Symptom

- `Apply at Login` is on and the Helper runs normally while the app is open.
- After replacing `Mousecape.app` with a new build and logging in, the Helper is
  not running. In `~/Library/Logs/DiagnosticReports/` there is a
  `MousecapeHelper-*.ips` whose exception is
  `EXC_CRASH (SIGKILL (Code Signature Invalid))` with termination namespace
  `CODESIGNING` and indicator `Launch Constraint Violation`.
- `launchctl print gui/$(id -u)/com.sdmj76.MousecapeHelper` shows a job that is
  registered but not running (`last exit code = ...`), and its `LWCR` section
  contains a `cdhash` requirement.

## Root cause

`SMAppService` snapshots the programs' code signatures when the login item is
registered, and launchd enforces that snapshot as a launch constraint (`LWCR`).
The project signs with ad-hoc identities by default
(`CODE_SIGN_IDENTITY[sdk=macosx*] = "-"`, also used by CI), and an ad-hoc
designated requirement is the **CDHash of the binaries**. Every rebuild produces
new CDHashes, so the stored launch constraint no longer matches the replaced
`Mousecape.app`/`MousecapeHelper.app` and launchd kills the job at launch.

Registering again over the existing item does not help: it answers
"already registered" and keeps the old constraint. The item has to be
unregistered and registered again (Apple recommends this whenever the executable
changes; see the [Service Management forum guidance](https://developer.apple.com/forums/thread/783539)).

## Fix in the app

`HelperLoginItemRegistration` (`SwiftUI/MousecapeApp.swift`) keeps the login item
record in sync with the installed build:

- On `applicationDidFinishLaunching`, `repairIfNeeded()` runs before the Helper
  is launched.
- It fingerprints the installed app (**bundle path + app CDHash + Helper
  CDHash**) and compares it with the fingerprint stored in the app's defaults
  (`helperLoginItemBuildFingerprint`) the last time the item was registered.
- When the login item is enabled but the fingerprint changed (i.e. the app was
  rebuilt/reinstalled), it unregisters and registers the item again, so the BTM
  record pins the current binaries. The new fingerprint is stored only after a
  successful registration, so a failed repair is retried on the next launch.
- When the item is reported as `notRegistered`/`notFound` although the app still
  has a recorded fingerprint, it was disabled outside the app (System Settings >
  General > Login Items); the `Apply at Login` preference is turned off to mirror
  the real state instead of re-adding the item against the user's choice.
- `Apply at Login` in Settings uses the same registration API, so the fingerprint
  is recorded on every manual (re)registration as well.

Notes:

- Repairs are logged only with Debug Mode on (`Login item | status=...`).
- A rebuild is detected through the code hash, not the marketing version, so
  builds that only bump the build number or change resources are covered too.
- Re-registering may show the system "Background Items Added" notification again;
  that is expected for a replaced build.
- `unregister()` terminates a running instance of the login item
  ([Apple documentation](https://developer.apple.com/documentation/servicemanagement/smappservice/unregister())),
  so a Helper that was already running while the app was replaced can disappear
  during the repair. The app re-checks after the repair and launches the bundled
  build again; the menu bar icon may blink once.
- The repair only happens when the process that launches is the **new** build.
  If the previous Mousecape process is still running, opening the app just
  activates that old instance (old code, no repair) - quit it first.
- The app has to be launched once after replacing it before the next login uses
  the new record. There is no way for the Helper to repair this by itself: the
  job is killed by launchd before it can run.
- A build started directly from Xcode (a path under `DerivedData`/`Build
  Products`) never re-points the login item at the build directory; run the
  installed app under `/Applications` (or wherever it lives) to repair the record.

## Manual repair and diagnostics

```sh
# Show the registered job and its launch constraint
launchctl print gui/$(id -u)/com.sdmj76.MousecapeHelper | sed -n '/LWCR/,/}/p'

# Show the current CDHashes stored on disk
codesign -dvvv /Applications/Mousecape.app 2>&1 | grep -i cdhash
codesign -dvvv /Applications/Mousecape.app/Contents/Library/LoginItems/MousecapeHelper.app 2>&1 | grep -i cdhash

# Show login items known to the system (requires admin)
sudo sfltool dumpbtm | grep -A 20 -i mousecape
```

Manual repair: turn `Apply at Login` off and on again (or remove and re-add the
item in System Settings), then log in again.

## Release signing

With a stable signing identity (Developer ID/Apple Development with a team) the
recorded designated requirement is identifier/team based instead of a CDHash, so
replacing the app no longer invalidates the launch constraint. Re-registering on
executable changes is still recommended by Apple, which is what the fingerprint
repair above does. CI artifacts and local ad-hoc builds rely on the repair path.
