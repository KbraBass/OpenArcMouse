import Foundation
import Combine
import CoreGraphics
import ApplicationServices
import Cocoa
import ArcCore
import ArcHID

public final class EventTapManager: ObservableObject {
    public static let shared = EventTapManager()

    @Published public private(set) var isEnabled: Bool = false
    @Published public private(set) var hasAccessibilityPermission: Bool = false

    private var eventTapPort: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var permissionPollTimer: Timer?
    private var connectedDevicesCancellable: AnyCancellable?

    /// Currently held buttons (2…8) per bound custom deviceKey, for the chord +
    /// hold-scroll triggers. Mutated only on the main run loop (the tap callback
    /// runs there) and by main-thread UI callers via clear/prune.
    private var customHeldButtons: [String: Set<Int>] = [:]
    /// Last-fire timestamps for trigger cooldowns. Key format
    /// "\(deviceKey):<trigger>[:<n|chordId>]".
    private var lastTriggerFires: [String: Date] = [:]

    private init() {
        checkPermission()
        startPermissionPolling()

        connectedDevicesCancellable = DeviceWatcher.shared.$connectedDevices
            .receive(on: DispatchQueue.main)
            .sink { [weak self] connected in
                self?.pruneHeldButtons(connectedKeys: Set(connected.map(\.deviceKey)))
            }

        if hasAccessibilityPermission {
            startTap()
        } else {
            requestPermission()
        }
    }

    public func checkPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: false]
        let trusted = AXIsProcessTrustedWithOptions(options as CFDictionary)
        if self.hasAccessibilityPermission != trusted {
            DispatchQueue.main.async {
                self.hasAccessibilityPermission = trusted
            }
        }
    }

    public func requestPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        let trusted = AXIsProcessTrustedWithOptions(options as CFDictionary)
        DispatchQueue.main.async {
            self.hasAccessibilityPermission = trusted
        }
        if trusted {
            startTap()
        } else {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    private func startPermissionPolling() {
        permissionPollTimer?.invalidate()
        permissionPollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.checkPermission()
            if self.hasAccessibilityPermission && !self.isEnabled {
                self.startTap()
            }
        }
    }

    public func startTap() {
        guard !isEnabled else { return }
        checkPermission()
        guard hasAccessibilityPermission else {
            return
        }

        // Tap scrollWheel, right-mouse (Button 2), left-mouse (Button 1), and
        // extra/side-mouse (Button 4+) events for bound custom devices
        let mask: CGEventMask = (1 << CGEventType.scrollWheel.rawValue) |
                                (1 << CGEventType.rightMouseDown.rawValue) |
                                (1 << CGEventType.rightMouseUp.rawValue) |
                                (1 << CGEventType.leftMouseDown.rawValue) |
                                (1 << CGEventType.leftMouseUp.rawValue) |
                                (1 << CGEventType.otherMouseDown.rawValue) |
                                (1 << CGEventType.otherMouseUp.rawValue)

        let context = Unmanaged.passUnretained(self).toOpaque()

        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: eventTapCallback,
            userInfo: context
        ) else {
            return
        }

        self.eventTapPort = port
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        self.runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        self.isEnabled = true
    }

    /// Re-enables the tap after macOS disables it (timeout under load, or
    /// user-triggered). Called from the event-tap callback.
    public func reenableTap() {
        if let port = eventTapPort {
            CGEvent.tapEnable(tap: port, enable: true)
        }
    }

    public func stopTap() {
        guard isEnabled, let port = eventTapPort else { return }
        CGEvent.tapEnable(tap: port, enable: false)
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        self.eventTapPort = nil
        self.runLoopSource = nil
        self.isEnabled = false
    }

    // MARK: - Custom-device trigger state (main thread)

    /// Clears the held-button tracking and trigger cooldown state for a device whose
    /// binding was just removed. Main-thread callers (Other Devices UI).
    public func clearHeldButtons(for deviceKey: String) {
        customHeldButtons[deviceKey] = nil
        for fireKey in lastTriggerFires.keys where fireKey.hasPrefix(deviceKey + ":") {
            lastTriggerFires[fireKey] = nil
        }
    }

    /// Drops held-button tracking and trigger cooldown state for devices that are no
    /// longer connected. Main-thread callers (connected-device list updates).
    public func pruneHeldButtons(connectedKeys: Set<String>) {
        for deviceKey in customHeldButtons.keys where !connectedKeys.contains(deviceKey) {
            customHeldButtons[deviceKey] = nil
        }
        for fireKey in lastTriggerFires.keys
        where !connectedKeys.contains(where: { fireKey.hasPrefix($0 + ":") }) {
            lastTriggerFires[fireKey] = nil
        }
    }

    /// Maps CoreGraphics 0-based `.mouseEventButtonNumber` (0=left, 1=right, 2=middle,
    /// 3…7=extra/side) to the 1-based physical button number used in CustomDeviceBinding
    /// (1=left, 2=right, 3=middle, 4…8=extra/side). Returns nil for left mouse or out-of-range.
    private func buttonNumber(of event: CGEvent) -> Int? {
        let n = Int(event.getIntegerValueField(.mouseEventButtonNumber)) + 1
        guard (2...8).contains(n) else { return nil }
        return n
    }

    /// True when at least `cooldown` seconds elapsed since the last fire for `key`
    /// (or it never fired); stamps the new timestamp on a hit only.
    private func cooldownOK(_ key: String, cooldown: TimeInterval) -> Bool {
        if let last = lastTriggerFires[key], Date().timeIntervalSince(last) < cooldown {
            return false
        }
        lastTriggerFires[key] = Date()
        return true
    }

    // MARK: - Trigger-layer bridges (called from the file-scope tap callback)

    /// Per-button trigger layer for a mouse button event on a bound custom device
    /// (buttons 2…8): tracks the held-button state and, on press, fires the single /
    /// double click and two-button chord actions (each under its own cooldown).
    /// Never modifies or suppresses the event — the caller passes it through.
    fileprivate func handleCustomButtonEvent(type: CGEventType, event: CGEvent,
                                             for info: ManagedEventInfo, binding: CustomDeviceBinding) {
        guard !info.isArc,
              type == .rightMouseDown || type == .rightMouseUp ||
              type == .otherMouseDown || type == .otherMouseUp,
              let n = buttonNumber(of: event),
              n <= binding.buttonCount else { return }
        let isDown = (type == .rightMouseDown || type == .otherMouseDown)
        var held = customHeldButtons[info.deviceKey] ?? []
        if isDown {
            held.insert(n)
        } else {
            held.remove(n)
        }
        customHeldButtons[info.deviceKey] = held
        guard isDown else { return }
        let clickState = Int(event.getIntegerValueField(.mouseEventClickState))
        if clickState == 1,
           let action = binding.buttonActions[n], action != .none,
           cooldownOK("\(info.deviceKey):single:\(n)", cooldown: 0.3) {
            ArcEventMonitor.shared.record(category: .button, detail: "Button \(n) click (\(info.productName))")
            ArcEventMonitor.shared.record(category: .gesture, detail: "Button \(n) click -> \(action.displayName)")
            GestureDispatcher.dispatch(action)
        }
        if clickState == 2,
           let action = binding.doubleClickActions[n], action != .none,
           cooldownOK("\(info.deviceKey):double:\(n)", cooldown: 0.3) {
            ArcEventMonitor.shared.record(category: .button, detail: "Button \(n) double click (\(info.productName))")
            ArcEventMonitor.shared.record(category: .gesture, detail: "Button \(n) double click -> \(action.displayName)")
            GestureDispatcher.dispatch(action)
        }
        for chord in binding.chords
        where chord.action != .none
            && chord.matches(pressed: n, held: held)
            && cooldownOK("\(info.deviceKey):chord:\(chord.id)", cooldown: 0.3) {
            let pair = "Buttons \(min(chord.buttonA, chord.buttonB)) + \(max(chord.buttonA, chord.buttonB))"
            ArcEventMonitor.shared.record(category: .button, detail: "Chord \(pair) (\(info.productName))")
            ArcEventMonitor.shared.record(category: .gesture, detail: "Chord \(pair) -> \(chord.action.displayName)")
            GestureDispatcher.dispatch(chord.action)
        }
    }

    /// Hold + scroll trigger for a bound custom device: fires the mapped action while
    /// a held button (2…8) scrolls, under a 0.5 s per-button cooldown.
    fileprivate func handleHoldScroll(event: CGEvent, for info: ManagedEventInfo, binding: CustomDeviceBinding) {
        guard !info.isArc, let held = customHeldButtons[info.deviceKey] else { return }
        for (button, action) in binding.holdScrollActions
        where action != .none && button <= binding.buttonCount && held.contains(button) {
            if cooldownOK("\(info.deviceKey):holdScroll:\(button)", cooldown: 0.5) {
                ArcEventMonitor.shared.record(category: .button, detail: "Hold Button \(button) + scroll (\(info.productName))")
                ArcEventMonitor.shared.record(category: .gesture, detail: "Hold Button \(button) + scroll -> \(action.displayName)")
                GestureDispatcher.dispatch(action)
            }
        }
    }

    /// Natural-scroll inversion decision: the Arc Mouse always follows the global
    /// toggle; bound custom devices use their per-device override (nil = global).
    fileprivate func naturalScrollInvert(for info: ManagedEventInfo, binding: CustomDeviceBinding?) -> Bool {
        if info.isArc {
            return ArcConfig.shared.naturalScroll
        }
        return binding?.naturalScroll ?? ArcConfig.shared.naturalScroll
    }
}

private func eventTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        // Re-enable the tap in place. (Re-creating it here would be a no-op:
        // startTap() bails out while `isEnabled` is still true, which would
        // leave the tap permanently dead until an app restart.)
        if let userInfo = userInfo {
            let manager = Unmanaged<EventTapManager>.fromOpaque(userInfo).takeUnretainedValue()
            manager.reenableTap()
        }
        return Unmanaged.passUnretained(event)
    }

    // Pass through our own synthetic events immediately (e.g. synthetic right click or spaces swipe)
    if SyntheticEvents.isSyntheticEvent(event) {
        return Unmanaged.passUnretained(event)
    }

    // If Test Mode is active (Mute Event Synthesis), pass everything through
    if ArcConfig.shared.isSeizureTestModeEnabled {
        return Unmanaged.passUnretained(event)
    }

    // Only process events from managed devices: the first-class Microsoft Arc Mouse,
    // or a user-bound custom mouse. Everything else (Apple trackpads, other mice,
    // virtual/remote sessions) passes through untouched.
    guard let info = DeviceWatcher.shared.managedInfo(for: event) else {
        return Unmanaged.passUnretained(event)
    }

    // The manager instance the tap was created with; needed for the custom-device
    // trigger-state bridges below (startTap always installs this context).
    guard let userInfo = userInfo else {
        return Unmanaged.passUnretained(event)
    }
    let manager = Unmanaged<EventTapManager>.fromOpaque(userInfo).takeUnretainedValue()

    let binding = info.isArc ? nil : ArcConfig.shared.binding(forDeviceKey: info.deviceKey)
    let gesturesActive = info.isArc || (binding?.gesturesEnabled == true)

    // Per-button trigger layer for bound custom devices (buttons 2…8): single and
    // double click + two-button chords fire on mouse DOWN; the held-button state
    // feeds the hold+scroll trigger in .scrollWheel. Runs BEFORE the gesture switch,
    // so actions fire even for right clicks whose down/up the gesture engine
    // suppresses. Everything PASSES THROUGH — the layer never suppresses; the left
    // mouse (1) and the Arc Mouse bypass it entirely.
    if let binding, !info.isArc,
       type == .rightMouseDown || type == .rightMouseUp ||
       type == .otherMouseDown || type == .otherMouseUp {
        manager.handleCustomButtonEvent(type: type, event: event, for: info, binding: binding)
        // Fall through — the event ALWAYS passes through the gesture switch below
        // untouched (apps may use these buttons natively; only the gesture family
        // may suppress).
    }

    switch type {
    case .rightMouseDown:
        guard gesturesActive else { return Unmanaged.passUnretained(event) }
        // Record Button 2 state and withhold rightMouseDown so WindowServer doesn't lock out hotkeys
        GestureEngine.shared.isButton2Down = true
        GestureEngine.shared.didPerformGesture = false
        return nil // Suppress rightMouseDown until released or gesture performed

    case .rightMouseUp:
        if !gesturesActive {
            // The device never recorded a press, but clear any stale held state
            // (e.g. its gesture binding was removed mid-press) so a stuck flag
            // can never swallow scrolling or fire spurious gestures.
            GestureEngine.shared.isButton2Down = false
            return Unmanaged.passUnretained(event)
        }
        GestureEngine.shared.isButton2Down = false
        if GestureEngine.shared.didPerformGesture {
            // A Button-2 gesture was performed (space switch or app launch) -> suppress context menu
            GestureEngine.shared.didPerformGesture = false
            return nil
        } else {
            // Standard Right Click: dispatch synthetic right click
            let loc = event.location
            let source = CGEventSource(stateID: .combinedSessionState)
            if let down = CGEvent(mouseEventSource: source, mouseType: .rightMouseDown, mouseCursorPosition: loc, mouseButton: .right) {
                SyntheticEvents.tag(down)
                down.post(tap: .cgSessionEventTap)
            }
            if let up = CGEvent(mouseEventSource: source, mouseType: .rightMouseUp, mouseCursorPosition: loc, mouseButton: .right) {
                SyntheticEvents.tag(up)
                up.post(tap: .cgSessionEventTap)
            }
            return nil
        }

    case .leftMouseDown:
        // Record Button 1 state for Button-1 + scroll gestures.
        if gesturesActive {
            GestureEngine.shared.isButton1Down = true
        }
        return Unmanaged.passUnretained(event)

    case .leftMouseUp:
        // Always clear: a stale held flag (binding toggled mid-press) could
        // otherwise feed false Button-1 strip state into the gesture engine.
        GestureEngine.shared.isButton1Down = false
        return Unmanaged.passUnretained(event)

    case .scrollWheel:
        let intDx = event.getIntegerValueField(.scrollWheelEventDeltaAxis2)
        let fixedDx = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2)
        let rawDx = fixedDx != 0 ? fixedDx : Double(intDx)

        let intDy = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        let fixedDy = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
        let rawDy = fixedDy != 0 ? fixedDy : Double(intDy)

        if gesturesActive {
            // 0. If Button 2/3 is held: check for horizontal gesture (Switch Desktops)
            if GestureEngine.shared.handleHorizontalDelta(rawDx) {
                return nil // Suppress scroll event completely when switching desktops
            }

            // 0b. If Button 1 is held (no 2/3 modifier): Button-1 strip family
            if GestureEngine.shared.handleButton1HorizontalDelta(rawDx) {
                return nil // Suppress scroll event when a Button-1 strip gesture fires
            }

            // 1. If Button 2/3 is held: check for vertical gesture (Mission Control / Apps)
            if GestureEngine.shared.handleVerticalDelta(rawDy) {
                return nil // Suppress scroll event completely when triggering vertical gesture
            }

            // 1b. If Button 1 is held (no 2/3 modifier): Button-1 strip family
            if GestureEngine.shared.handleButton1VerticalDelta(rawDy) {
                return nil // Suppress scroll event when a Button-1 strip gesture fires
            }
        }

        if let binding, !info.isArc {
            // Hold + scroll trigger: fires while any mapped button is held. Evaluated
            // AFTER the gesture block above, so the gesture family takes precedence
            // for Button 2 when gestures are enabled (a fired gesture returns nil
            // before we get here).
            manager.handleHoldScroll(event: event, for: info, binding: binding)
        }

        // 3. Normal Scrolling (Button 2 not held): Invert scroll in-place for Natural Scrolling
        // Passes directly to native macOS display pipeline for maximum smoothness
        // Per-device override for bound custom devices (nil = follow global); the Arc
        // Mouse always follows the global toggle.
        let invert = manager.naturalScrollInvert(for: info, binding: binding)
        if invert {
            event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: -intDy)
            event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: -intDx)
            event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: -fixedDy)
            event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: -fixedDx)
            let pointDy = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
            let pointDx = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2)
            event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: -pointDy)
            event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: -pointDx)
            ArcEventMonitor.shared.recordVertical(delta: Double(-intDy))
        } else {
            ArcEventMonitor.shared.recordVertical(delta: Double(intDy))
        }

        return Unmanaged.passUnretained(event)

    default:
        break
    }

    return Unmanaged.passUnretained(event)
}