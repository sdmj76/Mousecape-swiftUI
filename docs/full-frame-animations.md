# Full-frame cursor animations

Mousecape stores up to 512 animation frames. Imports above that limit are still
uniformly sampled, with the interval adjusted to preserve the loop duration.
Existing themes already reduced to 24 frames must be imported again from the
original ANI/CUR files; discarded frames cannot be recovered from the cape.

## Registration and compatibility

Animations with at most 24 frames retain the existing registration path. The app
runs the capability test once in the background at launch and reuses its result
for settings and registration. The Helper queues one operation at a time in a
short-lived worker so the resident process does not retain decoded cursor images.
For a theme with more than 24 frames, the worker probes in the background before
applying the theme. Each worker needs its own verified registration function.
The test probes the system interface with 24, 25 and 206
frames. It reads the probe cursors back and compares frame count, interval,
geometry and pixels at two resolutions. The probe reuses one non-global,
never-activated cursor name per frame count (`org.mousecape.verify.24`,
`org.mousecape.verify.25`, `org.mousecape.verify.206`), so repeated capability
checks overwrite the same registration instead of accumulating new temporary
cursors. Those probe cursors stay in the WindowServer registry for the login
session: there is no per-name unregister API, and clearing all registered cursors
would also remove the cursors the app has applied.

If the system interface does not pass, the arm64 bridge tries reviewed SkyLight
implementations. It requires either exact function fingerprints or relocation-
normalized fingerprints with matching symbols, function extents and call sites,
followed by the same live registration/readback test. It calls the existing IPC
routine without patching executable memory or system files. A successful probe
is cached only for the current process.

If neither interface passes, applying the theme creates a temporary 24-frame
copy and adjusts its interval. The stored theme retains all its frames. The same
24-frame compatibility copy is retried when a long-animation registration fails
after the probe passed, instead of dropping that cursor. Settings > Advanced shows
"High Frame Rate Cursor Support" as supported or not supported (green/red) and
provides recheck and recheck-and-reapply actions.

WindowServer plays registered animations. The Helper monitors session, display
and wake events and queues a replay of the saved theme. If the startup worker
encounters a transient probe failure
(`connection-unavailable` or `readback-failed`), the Helper schedules up to
three more attempts, waiting three seconds before each one. A successful retry
retains the startup target across the internal reset of a fresh apply. A new
selection or an explicit reset cancels that retry. An unsupported interface
ends the retry sequence. Subsequent applies and replays check capability in a
new worker. On a switch back to the current user, the console worker checks
for missing system backups even in an initialized session.

### Session cursor scale

With the login item running, the monitor forwards wake, display and console
events to `CursorWorkQueue`. It ignores display configuration begin events and
console switches to other users. Startup, replay, console and startup retry
operations request a scale restore. After the last queued worker exits, the
Helper checks the console user again, synchronizes preferences and reads the
latest `MCCursorScale`. It writes that value once and verifies the CGS readback.
This also covers an empty theme selection and display callbacks that arrive
during a fresh apply, reset or earlier replay. The CLI listener and monitors
without a replay handler still restore scale synchronously.

The saved scale must be a finite number from 1 to 16. Missing values, booleans
and invalid settings fall back to 1x. Display changes never request a temporary
magnification. The diagnostic log includes the target and the CGS readback so
an ignored write can be distinguished from a failed read.

If the startup scale write or readback fails, the queue can retry up to three
times at three-second intervals, even without a theme. These attempts share
the queue with theme operations and stop after a successful restore. They do
not launch a worker or probe registration. Reset and dump temporarily use
native size only when the original session scale can be restored. Both leave
the saved preference untouched.

### System cursor backups

A fresh apply checks each cursor separately, preserving any backup left by a
failed restore. For animations over 24 frames, Mousecape uses an already verified
registration path and checks the frame count and interval on readback. If the
path is unavailable or the check fails, it saves the original sheets as PNGs in
a binary plist under `~/Library/Application Support/Mousecape/Backups/<session>/`.
The app, Helper and CLI share this directory for the current login. A fresh
apply stops if a captured cursor cannot be backed up by either method.

A restore checks the original count and interval before removing the backup.
If a UI process still needs to probe the interface, it starts detection in the
background and can restore a temporary 24-frame copy while detection runs.
The full backup remains available for the next restore in the same session.

### macOS 14 and 15 legacy Images layouts

macOS 14 and 15 use distinct layouts of the legacy Images entry. Both follow the same
selection as Images2 on macOS 26/27. The running OS version, build number and UUID
are not whitelists; reference build names identify captured fixtures only.
Address relocations may differ while the normalized function structures match.
All three functions and their named call targets must match before the existing
24/25/206-frame live registration/readback test enables longer animations.

Both exact and structural legacy matches require the expected symbol and
verified function boundaries. Individual extents come from Mach-O
LC_FUNCTION_STARTS. Only an absent table permits the unwind fallback. A
malformed or unreadable table invalidates the match. This handles
compact-unwind ranges that cover adjacent functions on both systems. Compatible
builds can use the legacy family without adding each build number. A different
instruction structure still needs a reviewed layout and otherwise uses the
existing 24-frame compatibility fallback. The Debug IPC report and the schema 4 diagnostic probe check both
Images2 and Images entry points when available. The apply summary counts
successful long animations using native registration and those that actually
used the 24-frame fallback, including retries after a failed native call.

The Sonoma reference has an 800-byte entry and a 236-byte connection function.
The Sequoia reference has an 804-byte entry and a 264-byte connection function.
Both IPC functions are 696 bytes long, so their length alone cannot distinguish
the two implementations. Each layout has its own call sites and fingerprints.

On arm64, a span measured from one function start to the next may include
alignment padding. For the legacy family only, the bridge accepts up to three
trailing NOPs ending at the next 8- or 16-byte boundary. This requires an
individual function span from LC_FUNCTION_STARTS. Every byte of the reviewed
body still participates in fingerprinting. A short span, unreadable tail or
extra instruction rejects the candidate even if the prefix matches exactly.
Unwind-only comparisons still require the original length.

## Validation scope and remaining work

Run `sh tools/helper/run-offline-tests.sh` from the repository root to check the
catalog, session decisions, retries and worker lifecycle with a temporary theme
library and simulated registration. The tests pause real worker processes
during apply and reset, change the saved scale and check for one final write
after a burst of display callbacks. They also cover empty selections, bounded
scale retries, IPC recovery and termination during an apply. Live registration
and readback still require a macOS login session.

- On 2026-12-21, a standalone probe on an arm64 macOS 14.8.7 (23J520) VM
  registered and read back 24, 25, 60, 120, 206 and 512 frames at requested
  intervals of 1/60 and 1/120 second. Both image scales, geometry and timing
  matched. The standard interface rejected 25 frames with error 1000.
  The updated bridge subsequently matched this VM by structure and verified
  1/24/25/206/512 frames with both resolution sheets at 30 fps. The applied
  theme read back 206 frames for Arrow and 140 for IBeam. These results do
  not measure presentation rate or establish support for every Sonoma build.

- On 2026-11-29, arm64 macOS 15.8.3 (24H241) target logs confirmed native
  24/25/206-frame probes, including both resolution sheets. The app and Helper
  both reached verified-native. A real theme applied 44 items with zero failures
  and zero compatibility fallbacks; Arrow readback preserved 206 frames and
  IBeam preserved 140 frames at approximately 30 fps. This confirms the reference
  implementation on that machine; the generalized structure path, other 15.x
  builds, 512-frame playback and wake/display recovery still need target testing.

- On 2026-11-28, arm64 macOS 27.3 build 26C5047e (Xcode 27.2) passed
  Debug and Release builds of the paired implementation. A separate Release
  build of upstream feature c8ccbac with only the standalone Core timing/save
  fixes also passed.
- On that machine, the native bridge registered and read back 1, 24, 25, 206 and
  512 frames at approximately 30 fps. Geometry and both resolution sheets matched
  in each case. The standard interface accepted 24 frames and rejected 25/206
  with CGError 1000. This used non-global temporary cursors without changing the
  selected theme; it is not a full real-theme end-to-end test.
- Historical registration/readback records cover build 26C5035r, and target
  device records report success on 25G241. Build 26B131 has captured-code checks;
  registration/readback on that target still needs confirmation.
- The storage limit is 512, while the automatic live probe currently tests up
  to 206 frames. The limit does not establish validation of every possible
  theme or system build.
- The native bridge is arm64-only. Other architectures can use a verified
  system interface or the existing 24-frame compatibility path.
- A real cursor registration can still fail after the capability probe passes;
  failed registrations are logged and the remaining cursor types are attempted.
- ANI variable-rate entries still use the parser's existing average interval.
- Current-session import/save/reopen/apply, over-limit imports, wake/display
  recovery and additional machines should be exercised before release.
- Probe registrations are reused per frame count but are not unregistered; they
  live until the WindowServer connection or login session ends.

## Reproducible diagnostics

Run the self-contained tests from the repository root:

```sh
sh tools/cursor-interface/run-offline-tests.sh
```

The backup test uses a simulated cursor registry and a temporary directory to
check partial backups, failed writes, compatibility playback and verified removal.
The scale tests simulate preferences, console users and CGS calls. They exercise
both monitor modes, including the absence of synchronous writes when a replay
handler is installed. They check invalid preferences, null connections, rounding
tolerance, ignored writes and failed readbacks. Reset and dump tests cover
unreadable original scales, cancellation and exception cleanup.
The interface tests use synthetic instructions and do not require captured OS binaries,
WindowServer or cursor registration. They check address normalization and reject
changed opcodes, internal branches, guards, truncated and oversized input. Input
tests also reject non-finite geometry, invalid timing, frame counts and hotspots
before resolving a private interface. Synthetic Mach-O headers and load commands
cover LC_FUNCTION_STARTS discovery, ASLR slides, truncated or oversized metadata
and missing segments, plus individual function extents from the starts table
(including the merged-unwind case on macOS 14 and 15).

An optional fixture directory containing locally captured
`BUILD-{entry,port,ipc}.bin` files for the five reference builds can be passed as
the first argument to also run `profile-tests.m`. The two legacy fixtures are
also tested with simulated address relocations and alignment padding. These
cases exercise the matcher independently of OS version strings. Captured OS
code is not bundled.

For live registration/readback, run
`zsh tools/cursor-interface/检查光标接口.command` in a logged-in desktop session.
It reports the resolved SkyLight entry family (`sls_register_entry`) and whether
the entry extent came from LC_FUNCTION_STARTS or unwind metadata (`boundary=`).
The entry comparison uses the same reference profiles as the bridge. The
reported reference describes the matched code, not necessarily the host build.
The Debug Mode setting also collects local registration logs and an IPC survey
(`report.json` and `disassembly.txt`). The survey is static diagnostic evidence;
its candidate addresses do not independently establish a safe ABI or successful
server registration. Review exported diagnostics before sharing them.

## Coordinated Core dependency

The companion Core changes provide shared-limit validation, preview timing,
atomic saves, application-result handling and diagnostics UI. Both repositories
must be built together. The main repository retains the upstream Core URL and
pins the submitted Core integration commit. Before merging/releasing, ensure
that commit is retained upstream or update the pin to the equivalent merged
Core commit. Fork PR CI may require maintainer coordination because the existing
workflow checks out the private Core using a repository secret.
