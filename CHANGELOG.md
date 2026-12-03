# Changelog

All notable changes to OpenArcMouse.

## [Unreleased]

### Added
- **Other Devices settings tab (Beta)** — behind an explicit risk disclaimer (persisted, revocable), bind arbitrary connected mice to the engine: independent natural scrolling, Button-2 + swipe gesture families (per-device toggle, on by default), and mapped actions for extra buttons 4–8 (user-selected button count, triggered on press). The Microsoft Arc Mouse remains the first-class default; 3-finger gestures and raw hardware diagnostics stay Arc-only.
- Config storage migrated v8 → v9; existing settings are preserved.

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
