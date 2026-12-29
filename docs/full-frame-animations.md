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
applies the current long-animation theme, repeating the full setup if the login
session still needs backups. An unsupported interface ends the
retry sequence. Subsequent applies and replays check capability in a new worker.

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

### macOS 15.x legacy Images layouts

The legacy Images family used by macOS 15 follows the same implementation-based
selection as Images2 on macOS 26/27. The running OS version, build number and UUID
are not whitelists; reference build names identify captured fixtures only.
Address relocations may differ while the normalized function structures match.
All three functions and their named call targets must match before the existing
24/25/206-frame live registration/readback test enables longer animations.

Individual function extents come from Mach-O LC_FUNCTION_STARTS when available,
with unwind metadata used only when that table is unavailable. This handles
macOS 15 compact-unwind ranges that cover adjacent functions. Compatible 15.x
builds can use the legacy family without adding each build number. A different
instruction structure still needs a reviewed layout and otherwise uses the
existing 24-frame compatibility fallback. The Debug IPC report can anchor
SkyLight through the legacy entry when SLSRegisterCursorWithImages2 is absent.

This adds one reviewed layout to the existing three-function validation path; it
does not add a new IPC entry point or widen what can be called without the live
24/25/206-frame registration/readback gate. Selection still requires the exact
symbol names, individual function extents and relocation-normalized structure of
the entry, connection and IPC functions. If any of those checks fails, the app
keeps the 24-frame compatibility copy; no executable memory or system file is
modified.

## Validation scope and remaining work

Run `sh tools/helper/run-offline-tests.sh` from the repository root to check the
catalog, session decisions, retries and worker lifecycle with a temporary theme
library and simulated registration. Live registration and readback still require
a macOS login session.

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
The interface tests use synthetic instructions and do not require captured OS binaries,
WindowServer or cursor registration. They check address normalization and reject
changed opcodes, internal branches, guards, truncated and oversized input. Input
tests also reject non-finite geometry, invalid timing, frame counts and hotspots
before resolving a private interface. Synthetic Mach-O headers and load commands
cover LC_FUNCTION_STARTS discovery, ASLR slides, truncated or oversized metadata
and missing segments, plus individual function extents from the starts table
(including the macOS 15 merged-unwind case).

An optional fixture directory containing locally captured
`BUILD-{entry,port,ipc}.bin` files for the four reference builds can be passed as
the first argument to also run `profile-tests.m`. Captured OS code is not bundled.

For live registration/readback, run
`zsh tools/cursor-interface/检查光标接口.command` in a logged-in desktop session.
It reports the resolved SkyLight entry family (`sls_register_entry`) and whether
the entry extent came from LC_FUNCTION_STARTS or unwind metadata (`boundary=`).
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
