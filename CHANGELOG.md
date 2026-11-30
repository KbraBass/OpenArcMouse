# Changelog

All notable changes to OpenArcMouse.

## [0.2.0] — 2026-11-30

### Added
- **Advanced Action Editor** — define custom actions (keyboard shortcuts, shell commands, launch apps, open URLs or files) and assign them to any gesture.
- **Button 1 + Scroll / Button 3 + Scroll gestures** (off by default) — hold the primary or capacitive-surface button and swipe to trigger an action.
- **Input Monitoring opt-out** — new setting (Settings → General) disables the 3-finger gestures and raw diagnostics and stops the app from asking for the Input Monitoring permission.
- Dual-mode app icons in the About window.
- `NSAccessibilityUsageDescription` in the app bundle Info.plist.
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
- Dead code: `ArcPointerEngine` (never called), the unused smooth-scroll engine and its orphaned settings (`smoothScrollEnabled`, `scrollSpeed`, `momentumDecay`), and the unused `threeFingerTapAction` setting (single 3-finger clicks always pass through natively as middle clicks).
