# keychron-dpi-test-suite

[![sanity](https://github.com/damemmott/keychron-dpi-test-suite/actions/workflows/ci.yml/badge.svg)](https://github.com/damemmott/keychron-dpi-test-suite/actions/workflows/ci.yml)
[![app](https://img.shields.io/badge/app-damemmott%2Fkeychron--mouse--settings-blue)](https://github.com/damemmott/keychron-mouse-settings)

An automated **sanity suite** for [`keychron-mouse-settings`](https://github.com/damemmott/keychron-mouse-settings) - a
Windows tray app that changes a Keychron gaming mouse's DPI over raw HID.

25 cases across four tags, ~40 s end to end, **zero dependencies** (PowerShell 5.1 + the Win32 and
UI Automation APIs that ship with Windows). Run it before every release; CI runs the hardware-free
part on every push.

```
Keychron DPI - sanity suite
  app      : C:\src\keychron-mouse-settings
  cases    : 25 (Device=4, Interaction=6, Lifecycle=9, Static=6)
  launching the app ...
  device   : Keychron G6 HE 8K @ 1600 DPI, battery 90%

  PASS [Device     ] mouse is detected over HID
  PASS [Device     ] window shows the model it found
  PASS [Device     ] DPI box matches what the mouse reports
  PASS [Interaction] preset button applies its DPI
  PASS [Interaction] typed entry applies an exact DPI
  PASS [Interaction] slider drag lands on a snapped value
  PASS [Interaction] right-click stores the preset without changing DPI
  PASS [Interaction] active preset is highlighted
  PASS [Lifecycle  ] closing hides to tray instead of exiting
  PASS [Static     ] executables stay small
  ...
------------------------------------------------------------------
  25 passed, 0 failed, 0 skipped   in 41.6s
```

## Quick start

Clone the two repos next to each other, build the app, run the suite:

```powershell
git clone https://github.com/damemmott/keychron-mouse-settings.git
git clone https://github.com/damemmott/keychron-dpi-test-suite.git
cd keychron-mouse-settings && powershell -NoProfile -ExecutionPolicy Bypass -File .\build.ps1 ; cd ..

cd keychron-dpi-test-suite
powershell -NoProfile -ExecutionPolicy Bypass -File .\run-tests.ps1
```

`run-tests.ps1` finds a sibling `keychron-mouse-settings` folder automatically; point it elsewhere with
`-AppDir`.

| switch | effect |
| --- | --- |
| `-Tag Static` | only the build/source cases (no app launch, no mouse) |
| `-Tag Lifecycle` | start / close-to-tray / single-instance / Run key |
| `-Tag Device,Interaction` | only the cases that need the mouse plugged in |
| `-AssumeNoDevice` | pretend no mouse is attached, to prove the hardware cases skip |
| `-AppDir <path>` | use an app checkout somewhere else |
| `-OutDir <path>` | where `junit.xml` and screenshots go (default `artifacts\`) |

Exit codes: **0** all green (skips are fine), **1** something failed, **2** usage error — so it drops
straight into a CI job or a pre-release script.

## The cases

### Static — the build itself (6, no app, no mouse)

| # | Case | Protects against |
| --- | --- | --- |
| S1 | build produces both executables | shipping with a missing or half-written `dist\` |
| S2 | executables stay small | a stray dependency inflating a ~70 KB binary |
| S3 | executables are valid Windows binaries | truncated/empty file failing with a confusing loader error |
| S4 | manifest declares DPI awareness | Windows scaling the window so every click lands off-target |
| S5 | README and screenshot ship with the source | an unusable repo |
| S6 | protocol sources are present | losing the HID/protocol layer |

### Lifecycle — what a user notices daily (6, app only)

| # | Case | Protects against |
| --- | --- | --- |
| L1 | app opens its main window | a tray app that starts with nothing to look at |
| L2 | window answers ping messages | a hung UI thread (a blocking HID read freezes everything) |
| L3 | no error dialogs are open | an unhandled exception popping a dialog |
| L4 | start-with-windows toggle round-trips | writing — or leaving behind — a `Run` entry |
| L5 | closing hides to tray instead of exiting | the app dying when the window is closed |
| L6 | launching again re-opens the running copy | two copies fighting over the HID device |
| L7 | macro tab switches pages | a tab strip that leaves stale controls behind |
| L8 | profile bar shows the active profile | a dropdown that shows the user nothing |
| L9 | recorded macro survives a restart | macros that only exist in memory |

### Device — talking to real hardware (4, mouse required)

| # | Case | Protects against |
| --- | --- | --- |
| D1 | mouse is detected over HID | the receiver not answering — everything else depends on it |
| D2 | window shows the model it found | the UI bound to a different device than the diagnostic sees |
| D3 | DPI box matches what the mouse reports | the UI showing a stale value while the hardware moved on |
| D4 | battery reading is plausible while running | a mis-parsed status byte (`0 %` or `255 %`) |

### Interaction — end to end through the UI (6, mouse required)

| # | Case | Protects against |
| --- | --- | --- |
| I1 | preset button applies its DPI | the primary path: click a pill, the mouse changes |
| I2 | typed entry applies an exact DPI | the escape hatch for non-preset values not committing |
| I3 | slider drag lands on a snapped value | drag-to-set drifting off the 50 DPI grid |
| I4 | right-click stores the preset without changing DPI | a save silently moving the DPI |
| I5 | active preset is highlighted | the UI lying about which preset is live |
| I6 | device and window agree after the changes | drift between UI and hardware at the end of a run |

**Teardown runs even when cases fail**, restoring the mouse's original DPI, the saved preset and the
`Run` key, and killing the app — the suite leaves the machine exactly as it found it.

## Output

- **Console**: colour-coded `PASS` / `FAIL` / `SKIP` with the assertion message under each failure.
- **`artifacts\junit.xml`**: JUnit report grouped by tag, ready for any CI test reporter.
- **`artifacts\*.png`**: window screenshots captured during the run (connected state, active preset)
  for eyeballing a release.

## Bugs it has caught

1. **"Start with Windows" wrote nothing on a clean machine.** The toggle flipped in the UI but no
   `Run` entry appeared. The failure message (window text + toggle pixels + a sandbox write to the
   same key) showed the switch was genuinely ON while the key stayed empty — the app opened the key
   with `OpenSubKey(..., true)` and **returned silently when it did not exist**. Fixed in
   [`keychron-mouse-settings@afd0988`](https://github.com/damemmott/keychron-mouse-settings/commit/afd0988) with
   `CreateSubKey`. A hosted runner is a clean machine, which is exactly where this class of bug
   shows up and a hand-tested install never does.

Diagnosis like that is the point of the report format: every failure carries the assertion, what the
app was showing, and what the pixels said — enough to decide between "the test is wrong", "the
environment cannot do it", and "the app is broken" without a second guess.

## CI

`.github/workflows/ci.yml` checks out both repos on `windows-latest`, runs `build.ps1`, then runs the
whole suite. The runner has no mouse, so the 10 `Device`/`Interaction` cases **skip** (exit code
stays 0) while the 12 `Static` and `Lifecycle` cases actually execute — the same path validated
locally with `-AssumeNoDevice`.

## How it works

- **Input injection** through `mouse_event` / `keybd_event`, but every click is guarded: the
  suite hit-tests the target pixel first and refuses to click if another window owns it. A test
  that would click blind is worse than no test.
- **UI reading** through UI Automation. WinForms exposes its children as `ControlType.Pane` with
  class names like `WindowsForms10.EDIT.app...`, so lookups are by window class rather than control
  type — a detail that cost a debugging session and is now documented in `tests\TestLib.ps1`.
- **Hardware truth** comes from `kbd-diag.exe` (the app's own console tool): every UI assertion is
  checked against what the mouse actually reports, not against the app's own idea of its state.
- **No frameworks.** No Pester, no NuGet, no runtime to install — `run-tests.ps1` plus one
  dot-sourced library, so the suite runs on a stock Windows box and in CI without a restore step.

### Adding a case

```powershell
Register-Test -Name 'my new case' -Tag Lifecycle -Why 'what regression this protects' -Body {
    $h = Get-AppWindow
    Assert-True ($h -ne [IntPtr]::Zero) 'window not found'
    Assert-Equal 1600 (Get-DeviceDpi) 'DPI did not stick'
}
```

Drop it in any file under `tests\`; it is picked up on the next run.

## Layout

```
run-tests.ps1          runner: filters, executes, reports, exits
tests/TestLib.ps1      assertions, Win32 + UIA helpers, device probe, artifacts
tests/Static.ps1       6 build/source cases
tests/Lifecycle.ps1    6 launch/tray/startup cases
tests/Device.ps1       4 hardware detection cases (skip without a mouse)
tests/Interaction.ps1  6 UI-to-hardware cases + state-restoring teardown
tests/Macro.ps1        3 macro/profile cases, self-cleaning + teardown
.github/workflows/     CI: build the app, run the suite on windows-latest
```

L7–L9 cover the Macros tab: page switching, the profile picker exposing its
value through UI Automation, and a recorded macro that is created, checked
against `profiles.json`, re-checked after a real app restart and then deleted —
with the whole file restored by the teardown whatever happens.
