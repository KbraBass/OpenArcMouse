# Changelog

All notable changes to OpenArcMouse.

## [0.4.2] — 2026-12-13

### Fixed
- **App hang / silent "crash" after hours of uptime:** Fixed a thread leak in the trackpad gesture path. The 5-second trackpad re-enumeration timer re-registered contact callbacks on every cycle because `MTDeviceCreateList` returns unstable device wrapper objects, and Apple's private `MultitouchSupport` framework permanently spawns one thread per registration (~1,400 threads/hour measured). Thread exhaustion stalled the main thread, which got the CGEvent tap disabled by the system — surfacing as scroll direction flipping mid-scroll, random gesture actions, odd click timing, and an unresponsive process. Trackpad enumeration is now event-driven only (start, wake, IOKit hot-plug notifications, Settings toggle); Magic Trackpad hot-plug still works without a restart.
- **App quit when the last window closed:** `applicationShouldTerminateAfterLastWindowClosed` now returns `false`. A menu-bar-resident app must never terminate because the Settings / Live Event Monitor window (or a dismissed MenuBarExtra panel) was the last window closed — previously this silently quit the app hours into a session (a clean NSApplication termination in the unified log, no crash report).

## [0.4.1] — 2026-12-13

### Changed
- **Event monitor logging is now on-demand only:** the in-memory event buffer no longer allocates or re-renders SwiftUI views for every scroll/button event while the Live Event Monitor window is closed. Collection starts when the window opens and stops (clearing the buffer) when it closes, eliminating background overhead for all users who never open the monitor.

## [0.4.0] — 2026-12-11

### Added
- **Native trackpad multi-finger tap & force-touch actions** — new "Trackpad" settings tab maps 3-finger and 4-finger tap + double-tap and 2-/3-/4-finger force presses on any connected Apple trackpad (built-in and Magic Trackpad) to any gesture action (system, media, browser, keyboard shortcut, shell, launch app, URL/file, advanced). Force presses are detected from the trackpad's raw contact-pressure signal with an edge-triggered hysteresis threshold; a force press never also fires the matching tap action. The raw contact stream is observed through Apple's private `MultitouchSupport` framework (resolved at runtime via `dlopen`/`dlsym`, never linked) — the path is observation-only: no trackpad event is ever intercepted, modified, or suppressed, and scrolling/clicks/macOS's own trackpad gestures keep working natively. All bindings default to None (explicit opt-in), behind a master toggle; the tab degrades gracefully with a warning if Apple ever removes or renames the private framework. Tap firing is filtered by a bounce-merge window plus the same user-tunable cooldown filter as the other gesture families, so one physical tap fires once.
- Config storage migrated v10 → v11 (additive new `arc_trackpad_*` keys; existing settings are preserved).

## [0.3.2] — 2026-12-08

### Changed
- **Settings window redesign:** Replaced the top `TabView` with a System-Settings-style vertical sidebar (icon + label navigation with pane title/description headers) for a more native macOS feel. The preferences window uses a System-Settings-style resize policy: fixed 760 pt width, freely resizable height (540 pt content minimum), with fullscreen/zoom and the non-functional sidebar collapse toggle disabled.
- **Section text clipping fix:** The grouped-form section card slices the top line of an unpadded bare `Text` that is a section's first row; the Gestures tab's first section now starts with its control row, and text-first sections in `Other Devices` include explicit vertical padding so all explanatory copy stays readable.

## [0.3.1] — 2026-12-07

### Fixed
- **Custom device button mapping:** Converted CoreGraphics 0-based `.mouseEventButtonNumber` (`0` = left, `1` = right, `2` = middle, `3…7` = extra/side) to the 1-based physical button convention (`2…8`) used by `CustomDeviceBinding`, fixing off-by-one button actions, chords, and hold+scroll triggers.
- **Global custom device pruning:** `EventTapManager` now observes `DeviceWatcher.shared.$connectedDevices` globally so disconnected custom devices prune held-button and cooldown state even when Settings is closed, and "Revoke (unbind all devices)" clears held buttons for all bound devices.
- **Button-1 + strip right-click isolation:** Button-1 + touch strip gestures no longer set `didPerformGesture`, preventing the next unrelated right-click from being suppressed.
- **SkyLight space verification & Apple Events crash guard:** Replaced unsynchronized mutable statics and wrong C ABI signatures in `SpaceSwitcher` with a thread-safe `static let` loader using `(Int32) -> UInt64` for `SLSGetActiveSpace`, and added an early `return` on `osascript` launch failure in `promptForAppleEventsPermission()`.
- **Media keys & browser forward:** `MediaAction` events now emit real `NX_SYSDEFINED` media key events (`NX_KEYTYPE_*`) instead of standard keyboard virtual key codes; `BrowserAction.forward` now uses `.maskCommand` (`⌘]`) instead of `.maskControl`.
- **Arc Mouse matching:** Aligned `DeviceWatcher.refreshArcMouseSenderIDs()` with `ArcDeviceDefinition.isArcMouse(...)` so non-Arc Microsoft HID devices are not matched (and made negative caching in `resolveIdentity` explicit with `updateValue`).
- **Advanced actions & launcher edge cases:** Prevented dangling `.advanced(id:)` references when removing an advanced action, enforced leaf-action sanitization in `updateAdvancedAction`, guarded against self-referential dispatch, trimmed leading/trailing hyphens in `CustomDeviceKey.make`, fixed `dispatchLaunchApp` for spaced names, `.app` suffixes, `/System/Applications`, and `~/Applications`, guarded empty shell commands, and added whitespace trimming / `~` expansion in `dispatchOpenURL` and `dispatchOpenFile`.
- **ArcSeizedDeviceDriver state reset:** Cleared `isButton1Down` on device removal alongside `isButton2Down` and `isButton3Down`.
- **UI & keycode fixes:** Corrected virtual key code labels and hint text in `AdvancedActionEditor` (`Tab=48`, `Space=49`, `Delete=51`, `Escape=53`, `Forward Delete=117`, and `F1–F12`), improved `CustomDevicesView` chord stability (stable `UUID` iteration, valid default pairs for 3–4 button mice, hiding on 2-button mice, and auto-resolving duplicate Button A/B selections), and replaced `ActionPicker`'s empty spacer `Text` with a `Divider` and disabled hint row.
- **Launch at Login & icon packaging:** Synchronized `Launch at Login` with `SMAppService` on `.app` bundle launch, preserved inline failure warnings when reverting the toggle, fixed `build-app.sh`'s Asset Catalog dark-mode `appearances` schema (plus copying `AppIcon.icns` alongside `Assets.car`), and updated release defaults to `0.3.1`.

## [0.3.0] — 2026-12-03

### Added
- **Other Devices settings tab (Beta)** — behind an explicit risk disclaimer (persisted, revocable), bind arbitrary connected mice to the engine: independent natural scrolling, Button-2 + swipe gesture families (per-device toggle, on by default), and mapped actions for buttons 2…8 (single click, double click, hold + scroll, and two-button chords). The Microsoft Arc Mouse remains the first-class default; 3-finger gestures and raw hardware diagnostics stay Arc-only.
- Config storage migrated v8 → v10; existing settings are preserved.

## [0.2.1] — 2026-12-02

Same feature set as 0.2.0, published under a new version: GitHub flagged the `v0.2.0` tag as used by an immutable release, which permanently blocks publishing a release under that tag, so the first public release ships as `v0.2.1` (build 7). No behavioral changes since 0.2.0.

> Note: the `v0.2.0` tag still points to the same code, but no release is published under it.

## [0.2.0] — 2026-12-01

### Added
- **Advanced Action Editor** — define custom actions (keyboard shortcuts, shell commands, launch apps, open URLs or files) and assign them to any gesture.
- **Button 1 + Touch Strip gestures** (off by default) — hold the primary (left) button and swipe the capacitive strip; the same chord mechanics as the Button-2 family, with independent actions for all four swipe directions.
- **System Events space switching** (on by default) — Space/Desktop switching now uses the System Events scripting helper, which works reliably on recent macOS, with automatic verification (via the private SkyLight active-space query), a one-shot retry, and a fallback to synthetic key injection. Settings → General includes the option, a permission disclaimer, and a helper to grant the Apple Events permission.
- **Input Monitoring opt-out** — new setting (Settings → General) disables the 3-finger gestures and raw diagnostics and stops the app from asking for the Input Monitoring permission.
- Dual-appearance app icon (light + dark) shipped via a compiled asset catalog (`actool`) with a single-appearance `.icns` fallback; the About window and Finder now show the correct icon per appearance.
- `NSAccessibilityUsageDescription` and `NSAppleEventsUsageDescription` in the app bundle Info.plist.
- Auto-regeneration of the `.icns` from the source PNG in the build script.

### Changed
- Upgrades from 0.1.x no longer reset existing settings to defaults.
- Gesture cooldowns are now per gesture family, so one gesture firing no longer suppresses an unrelated gesture's scrolling.
- About window links to the KbraBass/OpenArcMouse repository.
- Version and release tooling defaults updated for 0.2.0.

### Fixed
- **Event tap death spiral:** when macOS disabled the tap (timeout under load or user-triggered), the callback tried to *recreate* the tap, which silently no-ops — leaving the tap permanently dead until a restart. The tap is now re-enabled in place.
- **Launch at Login never worked:** the settings toggle persisted a value but nothing ever registered the login item. It now actually registers via `SMAppService` and reports failures inline.
- **Middle-click synthesis blocked the UI thread** (a 15 ms `usleep` on the main run loop) causing an intermittent input hitch on 3-finger double-clicks.
- Shell actions with empty arguments were silently corrupted when saving/loading settings.
- Removing a custom-labeled advanced action rewrote every other label to "Advanced N".
- Stale hardcoded version fallbacks in the About window and update checker.
- Right-click suppression no longer gets polluted by unrelated gesture families.

### Removed
- **Button 1 + Scroll and Button 3 + Scroll chord gestures** — replaced by the Button 1 + Touch Strip family (Button 3 + swipe already works through the Button-2 family, making the Button 3 variant redundant).
- Dead code: `ArcPointerEngine` (never called), the unused smooth-scroll engine and its orphaned settings (`smoothScrollEnabled`, `scrollSpeed`, `momentumDecay`), and the unused `threeFingerTapAction` setting (single 3-finger clicks always pass through natively as middle clicks).
