# AGENTS.md — AI Developer Guide for OpenArcMouse

This document serves as the canonical orientation and architecture reference for AI coding agents (and human contributors) interacting with, refactoring, or extending the **OpenArcMouse** codebase.

---

## 1. Project Purpose & High-Level Architecture

OpenArcMouse is a native macOS background driver and gesture engine specifically crafted for the **Microsoft Arc Mouse**. macOS lacks built-in gesture support for non-Apple mice and links global natural scrolling direction across all pointing devices. OpenArcMouse provides:
1. **Per-device natural scrolling inversion** strictly for the Arc Mouse without affecting MacBook trackpads or other pointing devices.
2. **Gesture recognition** using button chording (Holding Button 2 + swiping capacitive strip) to trigger macOS system actions (Spaces/Desktops switching, Mission Control, App Exposé).
3. **Three-finger tap and double-click handling** via capacitive surface button events (Button 3).
4. **Live Event Monitor** and Menu Bar configuration UI built with SwiftUI.
5. **Optional binding of other mice** (beta, behind an explicit risk disclaimer) — the “Other Devices” settings tab can bind additional connected mice to the engine: per-device natural scrolling (independent of the Arc toggle), the Button-2/3 + swipe gesture families (per-device toggle), and mapped actions on buttons 2…8 — single click, double click, hold + scroll, and two-button chords. The Microsoft Arc Mouse remains the only first-class mouse; the raw IOHID driver and 3-finger features stay Arc-only.
6. **Native trackpad multi-finger tap & force-touch actions** — the “Trackpad” settings tab maps 3-/4-finger tap + double-tap and 2-/3-/4-finger force presses on any connected Apple trackpad (built-in and Magic Trackpad) to any gesture action. The raw contact stream is observed through Apple's private `MultitouchSupport` framework (dlopen/dlsym, never linked); this path is observation-only and completely bypasses the CGEvent tap — no trackpad event is ever intercepted, modified, or suppressed.

---

## 2. Directory & Module Structure

```
.
├── Package.swift               # SPM package definition (targets, dependencies, tools)
├── Resources/
│   ├── AppIcon.icns            # macOS app bundle icon (auto-generated from PNG)
│   ├── AppIconLight.png        # Light mode icon source (1024×1024 PNG)
│   ├── AppIconDark.png         # Dark mode icon source (1024×1024 PNG)
│   ├── dmg-background.png      # Styled DMG window background
│   └── PLEASE READ - First Launch.txt # Gatekeeper quarantine removal guide
├── scripts/
│   ├── build-app.sh            # Release build & app bundle packaging script
│   ├── create-dmg.sh           # Styled drag-and-drop DMG packaging script
│   └── generate-dmg-background.swift # Generates washed-out DMG background image
├── Sources/
│   ├── ArcCore/                # Foundation data structures, configuration & models
│   │   ├── ArcConfig.swift     # UserDefaults-persisted reactive configuration
│   │   ├── ArcDevice.swift     # Device VID/PID definitions & matching predicates
│   │   ├── GestureAction.swift # Enumeration of configurable gesture actions
│   │   └── CustomDevice.swift  # Custom device key + binding model (non-Arc mice)
│   ├── ArcHID/                 # Low-level hardware monitoring & identification
│   │   └── DeviceWatcher.swift # IOHIDManager & IORegistry hierarchy matching
│   ├── ArcEngine/              # Core input processing, gestures & display pipeline
│   │   ├── EventTapManager.swift        # CGEventTap session hook (.headInsertEventTap)
│   │   ├── GestureEngine.swift          # Velocity, accumulator, & cooldown state machine
│   │   ├── GestureDispatcher.swift      # Hotkey & synthesized event dispatch
│   │   ├── SpaceSwitcher.swift          # System Events (osascript) space switching + SkyLight verification
│   │   ├── SyntheticEvents.swift        # Synthetic event tagging helpers
│   │   ├── ArcSeizedDeviceDriver.swift  # Direct raw IOHIDDevice input monitoring
│   │   ├── TrackpadTapMonitor.swift     # Native trackpad 3-/4-finger tap observer (private MultitouchSupport framework)
│   │   └── ArcEventMonitor.swift        # In-memory circular buffer for UI diagnostics
│   └── OpenArcMouseApp/        # SwiftUI Application & Menu Bar Extra
│       ├── AppMain.swift                # App entry point, AppDelegate & window lifecycles
│       ├── AutoLaunchManager.swift      # SMAppService login item registration
│       └── Views/
│           ├── MenuBarContentView.swift # Dropdown menu view
│           ├── SettingsWindowView.swift # Multi-tab preferences window
│           ├── AboutView.swift          # Developer info, repo link & MIT license modal
│           ├── EventMonitorWindowView.swift # Real-time event visualizer
│           ├── CustomDevicesView.swift # Other Devices settings tab (disclaimer-gated)
│           └── ActionPicker.swift      # Reusable gesture-action picker
├── Tools/
│   ├── ArcInspect/             # Standalone CLI tool to probe raw IOHID elements
│   └── ArcMonitor/             # Standalone CLI tool to stream scroll & button events
├── .github/
│   └── workflows/
│       ├── ci.yml              # CI workflow (build, package, codesign validation)
│       └── release.yml         # Tag-driven release workflow (builds, zips, publishes)
└── LICENSE                     # MIT License
```

---

## 3. Hardware & HID Protocol Details

### Device Identifiers
- **Vendor ID:** `0x045E` (Microsoft Corporation)
- **Product IDs:**
  - `0x0932`: Microsoft Arc Mouse (Surface Arc / modern Bluetooth model)
  - `0x082F`: Microsoft Arc Touch Bluetooth Mouse
  - `0x082A`: Surface Arc Mouse variant

### Hardware Quirks & Limitations
- The Arc Mouse does **not** expose a multi-touch digitizer stream like Apple Magic Mouse. It operates as a standard HID mouse with a capacitive strip.
- **Vertical Scroll:** Emitted as HID Usage Page `0x0001` (Generic Desktop), Usage `0x0038` (Wheel).
- **Horizontal Pan:** Emitted as HID Usage Page `0x000C` (Consumer Controls), Usage `0x0238` (AC Pan).
- **Physical Buttons:**
  - Usage `0x0001`: Primary Click (Left)
  - Usage `0x0002`: Secondary Click (Right)
  - Usage `0x0003`: Capacitive surface multi-finger press (Middle Click)
- **Two-Finger Gesture Mechanics:** Gestures rely on button chording: holding physical Button 2 (Secondary Click) down with one finger (e.g. middle finger) and swiping the capacitive touch strip with another finger (e.g. index finger). Doing both with a single finger fails because friction and mechanical pressure prevent smooth gliding across the capacitive surface.

### Custom (non-Arc) devices
Arbitrary mice bound from the “Other Devices” settings tab are identified by `CustomDeviceKey` (`Sources/ArcCore/CustomDevice.swift`): the stable `"<vidhex>:<pidhex>"` form, falling back to `"name:<sanitized product name>"` when the VID/PID is unavailable. Bindings (device key, product name, transport, `gesturesEnabled` toggle, `buttonCount` 1…8, per-device `naturalScroll` override, `buttonActions`/`doubleClickActions`/`holdScrollActions` maps keyed by CG button number 2…8, and `chords`) persist in `ArcConfig` (config schema v11). Bindings saved by earlier versions still decode — every newer field falls back to its default, so existing bindings survive an upgrade with zero behavior change.

Trigger model (bound custom devices only; the Arc Mouse never uses it): button numbering is the CG convention — 1=left, 2=right, 3=middle, 4…8=extra/side — and **Button 1 is never mapped** (always a plain left click, owned by the gesture engine); buttons above the declared `buttonCount` are ignored. All actions fire on real hardware events, and the trigger layer **never modifies or suppresses any event** — every click and scroll always passes through:
- **Single click** — fires on mouse down with `clickCount == 1` (300 ms per-device cooldown).
- **Double click** — fires on mouse down with `clickCount == 2` (300 ms cooldown); note the single action fires first, on press 1, so a double click triggers both.
- **Chords** — an unordered pair of buttons (2…8, a≠b); fires on the down of the second button pressed while the other is held (300 ms cooldown).
- **Hold + scroll** — fires on `scrollWheel` while a mapped button is held (500 ms per-button cooldown), evaluated after the swipe-gesture block so the gesture family takes precedence for Button 2.

Per-device natural scrolling: `naturalScroll` is `Bool?` — `nil` means “follow the global (Arc) toggle”, so an untouched binding scrolls exactly as it did before the upgrade; the Arc Mouse always follows the global toggle.

Events are only ever managed for the Microsoft Arc Mouse or an explicitly bound device; every other device passes through untouched. The Settings UI device list is built by permission-free IORegistry enumeration of mouse event services, using the same identity-walk rule as the event path.

### Native trackpad (private MultitouchSupport framework)

Built-in Apple trackpads are **not** exposed as IOHIDDevices (they live behind the private `AppleMultitouchTrackpadHIDEventDriver` IORegistry service), so finger-contact counting cannot use the IOHID paths above. Instead, `TrackpadTapMonitor` (ArcEngine) observes the raw multitouch stream through Apple's private `MultitouchSupport.framework`, resolved at runtime with `dlopen`/`dlsym` (same graceful-degradation pattern as `SpaceSwitcher`'s SkyLight use):

- `MTDeviceCreateList` enumerates trackpad devices; `MTDeviceGetFamilyID` distinguishes trackpads (family 111 = internal) from mice that can also appear in the list (families 112/113 — skipped).
- `MTRegisterContactFrameCallback` + `MTDeviceStart` deliver ~100+ frames/s per surface as C callbacks (possibly on a framework-internal thread — all monitor state is lock-guarded; every `@Published` mutation hops to the main thread).
- The `MTTouch` record is a 96-byte C struct (frame, timestamp, identifier, state, fingerId, handId, normalized position/velocity, …). The Swift mirror in `TrackpadTapMonitor.swift` is layout-verified; a `MemoryLayout` size guard keeps the feature inert if Apple changes it. Contact states: 0 not tracking, 1 start in range, 2 hover in range, **3 make touch, 4 touching** (the two counted as "down"), 5 break touch, 6 linger in range, 7 out of range.
- Tap recognition is a per-device state machine: a session of contacts with 3 or 4 simultaneous fingers that ends within `tapMaxDuration` (0.6 s) and `tapMaxMove` (0.08 normalized travel) is a tap; two same-count taps within `doubleTapWindow` (0.38 s, matching the Arc 3-finger double-click threshold) form a double-tap. A 0.25 s watchdog timer closes sessions whose frames go silent (the framework normally delivers an empty frame when the last finger lifts, but not always).
- Two filters cooperate so one physical tap fires once: **bounce merge** — physical taps make fingers bounce, momentarily ending the session; session ends closer than `tapMergeGap` (0.18 s) with the same finger count are merged into one logical tap — and the **per-family cooldown filter** (`ArcConfig.gestureCooldownMs`, the same user-tunable slider as the other gesture families), keyed per trigger type (`tap:3`, `double:4`, …).
- Actions fire through `GestureDispatcher` on the main thread with mouse parity: a double-tap fires the single-tap action on each tap plus the double-tap action on the second. All bindings default to `.none` (explicit opt-in), gated by the `trackpadGesturesEnabled` master toggle (config v11 keys `arc_trackpad_*`).
- **Force-touch actions (2/3/4 fingers)** come from the same contact stream's `pressure` field (raw, undocumented sensor units — calibrated against live captures on macOS 27: light taps/clicks ≤ ~120, force presses sustain 121–531). Detection is an edge-triggered hysteresis state machine per device: fire once when the down contacts' max pressure crosses `forcePressureThreshold` (120) upward, re-arm only when it drops to `forcePressureFloor` (72) or every finger lifts. The finger count is the number of simultaneous down contacts at the crossing (counting high-pressure *contacts* does NOT map 1:1 to fingers — during a 4-finger force press only 2 contacts reported high pressure). Sessions whose max pressure reached the threshold are force presses, not taps: the tap family is suppressed for them, so one gesture fires exactly one action family. Force presses also pass through the same per-type cooldown filter (`force:2`…`force:4`).
- Caveats: the framework is undocumented and may break on a future macOS update (the UI then shows an "unavailable" warning); trackpad contact streams can go silent for a process after system sleep — the monitor re-enumerates on `NSWorkspace.didWakeNotification`, on IOKit hot-plug notifications (`AppleMultitouchTrackpadHIDEventDriver`, matched + terminated), and on a Settings toggle (off→on) to pick up re-created device handles.
- **NEVER poll `MTDeviceCreateList` on a timer.** Treat MT device identity as unstable: live measurements showed a fresh wrapper object address on every call (isolated minimal tests can appear stable — do not rely on pointer identity). Every `MTRegisterContactFrameCallback`/`MTDeviceStart` against a "new" pointer spawns a permanent framework thread (`mt_ThreadedMTEntry`) that is never freed. The old 5 s rescan timer leaked ~1,400 threads/hour and hung the process after a few hours (main-thread stalls → CGEvent tap timeout → un-inverted scroll, random gestures). MT enumeration is event-driven only (start, wake, hot-plug, Settings toggle) — keep it that way.

---

## 4. Event Processing Pipeline

```
[Microsoft Arc Mouse Hardware]
              │
       (IOHIDEvent Stream)
              ▼
   ┌──────────────────────┐
   │ DeviceWatcher.swift  │  Caches SenderIDs & device identities (Arc or bound
   └──────────────────────┘  custom), publishes the connected-device list for
                              the UI (IORegistry-enumerated, independent of Input
                              Monitoring permission); gate: managedInfo(for:)

              │
              ▼
   ┌──────────────────────┐
   │ EventTapManager.swift│  CGEventTap (.headInsertEventTap, .cgSessionEventTap);
   └──────────────────────┘  gate: managedInfo(for:) → "Arc Mouse OR bound custom device"
              │
      Is a Modifier Button Held? / Extra Button Pressed?
      ├── Button 2/3 (right/surface) ──► GestureEngine.swift (Button-2 family)
      │       ├── Swipe dx >= Threshold? ──► Switch Desktops
      │       └── Swipe dy >= Threshold? ──► Mission Control / Apps
      │       (Suppresses scroll and right-click menu)
      │
      ├── Button 1 (left) ──► GestureEngine.swift (Button-1 strip family, off by default)
      │       └── 4-direction strip swipes — same mechanics, independent actions/cooldowns
      │
      ├── Buttons 2…8 (bound custom device) ──► per-button trigger layer
      │       single/double (on mouse down) + hold+scroll (wheel while held) + two-button chords
      │       (all events always pass through; Button 1 is never mapped)
      │
      └── None ──► Natural Scroll?
                  ├── Invert scrollWheel deltaAxis1/2 directly in CGEvent (bound custom devices
                  │       use their per-device override; nil = global Arc toggle)
                  └── Pass modified event directly to native macOS display pipeline
```

### Space Switching (System Events)

`GestureDispatcher.switchSpace` does **not** rely on synthetic Ctrl+Arrow key
injection — recent macOS ignores synthetic HID-level key events for the
space-switch hotkey (the gesture "fires but does nothing"). Instead it runs
`osascript -e 'tell application "System Events" to key code 123/124 using control down'`
as a child process on a background queue, then verifies the active space
actually changed via the private SkyLight `SLSGetActiveSpace` API
(`SpaceSwitcher`, resolved at runtime with `dlopen`/`dlsym` so it degrades
gracefully if Apple renames the symbol), retries once on failure, and finally
falls back to synthetic key injection. This path needs the Apple Events TCC
permission ("control System Events"), which Settings → General documents
and can prompt for.

### Synthetic Event Tagging
Any synthesized event injected back into the event stream is tagged with `SyntheticEvents.magicEventTag` in `eventSourceUserData`. The event tap immediately checks `SyntheticEvents.isSyntheticEvent(event)` and ignores it to avoid infinite recursion loops.

---

## 5. Critical Invariants & Rules for AI Agents

1. **NO Disk Logging in Production:**
   - Never write logs or diagnostic data to disk (e.g. `/tmp/`).
   - Diagnostic streaming for the UI must exclusively go through `ArcEventMonitor.shared.record(...)` (in-memory circular buffer capped at 150 events).
   - The monitor buffer is **collected on demand only**: `record(...)` is a no-op unless the Live Event Monitor window is open (`startCollecting`/`stopCollecting`, driven by the window's `NSWindowDelegate`). Closing the window stops collection and clears the buffer — never add unconditional background logging.
   - CLI diagnostic tools under `Tools/` may use `print()`.

2. **Thread Safety & UI Updates:**
   - All `@Published` properties on shared singletons (`ArcConfig`, `ArcSeizedDeviceDriver`, `EventTapManager`, `ArcEventMonitor`) must be mutated on the main thread via `DispatchQueue.main.async`.

3. **Designated Requirement Code Signing:**
   - In `scripts/build-app.sh`, code signing uses:
     ```bash
     codesign --force --deep --sign - -r='designated => identifier "com.openarc.mouse"' "$APP_DIR"
     ```
   - This exact designated requirement ensures macOS TCC (Accessibility and Input Monitoring) permissions persist across app rebuilds. Never alter the bundle identifier `com.openarc.mouse` without updating all build and packaging scripts.

4. **Pure Per-Device Targeting:**
   - Never intercept or modify events without verifying `DeviceWatcher.shared.managedInfo(for: event)`. Events from the Microsoft Arc Mouse or a user-bound custom device are managed; events from any other device (trackpads, unbound mice, virtual mice, remote sessions) must pass through untouched.
   - The custom-device action layer (single/double/hold+scroll/chords) only fires mapped actions alongside normal pass-through — it **never suppresses or modifies an event**. Event suppression is reserved for the swipe-gesture families (Button-2/3 and Button-1 strip).
   - The native trackpad path (`TrackpadTapMonitor`) is **observation-only**: it reads the private MultitouchSupport contact stream and fires actions, but never intercepts, modifies, or suppresses any trackpad event — scrolling, clicking, and macOS's own trackpad gestures keep working natively. It deliberately does not go through the CGEvent tap at all.

5. **Release Versioning:**
   - Versioning follows SemVer (`MAJOR.MINOR.PATCH`).
   - Starting release: `0.1.0`.
   - Current release: `0.4.2`.
   - The version can be passed dynamically to `scripts/build-app.sh` via the `VERSION` environment variable:
     ```bash
     VERSION="0.1.0" ./scripts/build-app.sh
     ```

6. **Never Terminate on Window Close:**
   - OpenArcMouse is menu-bar-resident. `AppDelegate.applicationShouldTerminateAfterLastWindowClosed` returns `false` — keep it that way. Without it, AppKit's default "terminate after last window closed" behavior silently quits the app hours into a session (looks like a random crash: clean NSApplication termination in the unified log, no crash report).

---

## 6. Build, Test, & Release Commands

### Build from Terminal
```bash
# Debug build
swift build

# Release build
swift build -c release

# Package signed .app bundle
./scripts/build-app.sh

# Package styled .dmg installer (with drag-and-drop link & background)
./scripts/create-dmg.sh
```

### Gatekeeper Quarantine Removal
For ad-hoc builds downloaded via browser, clear quarantine using:
```bash
xattr -cr /Applications/OpenArcMouse.app
```

### Run App
```bash
open build/OpenArcMouse.app
```

### Run Diagnostic CLI Tools
```bash
# Inspect raw HID stream
swift run arc-inspect

# Monitor live scroll and button events
swift run arc-monitor
```

### CI / CD Workflows
- `.github/workflows/ci.yml`: Runs on PRs and pushes to `main`. Verifies `swift build -c release` and packages the bundle. Uses `macos-26-intel` because the arm64 hosted pools have been intermittently out of capacity and jobs fail after a 15-minute queue timeout.
- Both workflows must stay on a runner pool with actual availability; if a run fails at 0s with "not acquired by Runner", the pool is starved — switch the `runs-on` label. `scripts/build-app.sh` resolves the product directory via `swift build --show-bin-path` (with a `find`/`lipo` fallback) because the XCBuild backend (Xcode 26 / Swift 6.2) places products under `.build/out/Products/` rather than the legacy `.build/release/` — do not hardcode the product path.
- `.github/workflows/release.yml`: Runs on Git tags matching `v*` (e.g., `git tag v0.1.0 && git push origin v0.1.0`) or manual `workflow_dispatch`. Builds a **universal** binary (`ARCHS="arm64 x86_64"`) so the release runs natively on Apple Silicon and Intel, generates `OpenArcMouse-v<version>.zip` + a styled DMG with SHA256 sums, and publishes a GitHub Release. Note: GitHub releases can end up **immutable** (assets cannot be added later) — if a release is published without assets, delete it and re-run the workflow rather than trying to upload to it.
