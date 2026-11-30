import Foundation
import CoreGraphics
import ArcCore

public final class GestureEngine {
    public static let shared = GestureEngine()

    // Button states — plain Bool properties (not @Published) so they can be
    // mutated cheaply on the event thread.  All writers (event tap callback,
    // HID value callback) run on the main run loop, so there is no
    // cross-thread access.
    public var isButton1Down: Bool = false
    public var isButton2Down: Bool = false
    public var isButton3Down: Bool = false

    /// Set when a Button-2-held gesture fires, so the event tap suppresses
    /// the synthetic right-click on release (no context menu after a swipe).
    public var didPerformGesture: Bool = false

    /// Any modifier button that gates swipe gestures.
    public var isModifierButtonHeld: Bool {
        return isButton2Down || isButton3Down
    }

    // Per-family cooldowns (inertia filter).  Each gesture family keeps its
    // own trigger timestamp so a gesture in one family never suppresses
    // scrolling for an unrelated family (e.g. a swipe must not eat
    // Button-1+scroll events, and vice versa).
    private var lastSwipeFlickTime: TimeInterval = 0
    private var lastButtonScrollTime: TimeInterval = 0

    // Horizontal flick (Button-2 + Side swipe -> Toggle Desktops)
    private var horizontalAccumulator: Double = 0
    private var horizontalStartTime: TimeInterval = 0
    private let horizontalFlickThreshold: Double = 1.8
    private let flickMaxDuration: TimeInterval = 0.45

    // Vertical swipe (Button-2 + Vertical swipe -> Mission Control / Apps)
    private var verticalAccumulator: Double = 0
    private var verticalStartTime: TimeInterval = 0
    private let verticalFlickThreshold: Double = 2.0
    private let verticalFlickMaxDuration: TimeInterval = 0.45

    // 3-Finger Button Click State (Double Click -> configurable action)
    private var lastClickTime: TimeInterval = 0
    private let doubleClickThreshold: TimeInterval = 0.38

    // Button 1 / 3 + Scroll gesture state
    private var buttonScrollAccumulator: Double = 0
    private var buttonScrollStartTime: TimeInterval = 0
    private let buttonScrollThreshold: Double = 2.0
    private let buttonScrollMaxDuration: TimeInterval = 0.45

    private init() {}

    // MARK: Button 1 / 3 + Scroll

    /// Process scroll deltas while Button 1 or Button 3 is held.
    ///
    /// Returns `true` only when the scroll must be suppressed: either a
    /// button-scroll gesture just fired, or we are inside *that family's*
    /// cooldown.  While the button is held but the threshold has not been
    /// reached yet, returns `false` so normal scrolling keeps working.
    public func handleButtonScroll(dx: Double, dy: Double) -> Bool {
        let config = ArcConfig.shared
        let button1 = config.button1ScrollEnabled && isButton1Down
        let button3 = config.button3ScrollEnabled && isButton3Down
        guard button1 || button3 else { return false }

        let now = Date().timeIntervalSince1970
        let cooldown = max(0.1, config.gestureCooldownMs / 1000.0)

        // Cooldown: swallow residual momentum ticks after a button-scroll gesture fired.
        if now - lastButtonScrollTime < cooldown {
            buttonScrollAccumulator = 0
            return true
        }

        let magnitude = abs(dx) + abs(dy)
        if magnitude < 0.15 { return false }  // tiny movement, let it through

        // Reset window if duration exceeded (new gesture)
        if now - buttonScrollStartTime > buttonScrollMaxDuration {
            buttonScrollAccumulator = 0
            buttonScrollStartTime = now
        }

        buttonScrollAccumulator += magnitude

        // Threshold reached → fire gesture
        if buttonScrollAccumulator >= buttonScrollThreshold {
            let action = button1 ? config.button1ScrollAction : config.button3ScrollAction
            if action != .none {
                GestureDispatcher.dispatch(action)
                lastButtonScrollTime = now
            }
            buttonScrollAccumulator = 0
            return true  // suppress this scroll event
        }

        // Not yet at threshold → let normal scroll through
        return false
    }

    // MARK: 3-Finger Click

    /// Hardware-level trigger for the 3-finger physical click (HID Usage 3).
    /// A single click passes through natively as a standard middle click;
    /// only a *double* click within the threshold dispatches the action.
    public func handleThreeFingerClick() {
        let now = Date().timeIntervalSince1970
        let timeSinceLastClick = now - lastClickTime

        if timeSinceLastClick < doubleClickThreshold && timeSinceLastClick > 0.06 {
            // DOUBLE CLICK detected!
            lastClickTime = 0 // Reset so a 3rd click doesn't trigger another action

            let action = ArcConfig.shared.threeFingerDoubleTapAction
            ArcEventMonitor.shared.recordGesture(action: "3-Finger Double-Click -> \(action.displayName)")
            GestureDispatcher.dispatch(action)
        } else {
            // First click: record timestamp only.
            lastClickTime = now
        }
    }

    // MARK: Horizontal Flick (Button-2 + Side swipe)

    /// Process horizontal scroll deltas (Button-2 + Side scroll -> Toggle Desktops).
    /// Returns `true` when the event must be suppressed.
    public func handleHorizontalDelta(_ dx: Double) -> Bool {
        let config = ArcConfig.shared
        guard config.horizontalFlickEnabled else { return false }

        // Require Button 2 (or Button 3) to be held down for Desktop switching!
        guard isModifierButtonHeld else {
            return false // Regular horizontal scrolling when no button is held!
        }

        let now = Date().timeIntervalSince1970
        let cooldown = max(0.1, config.gestureCooldownMs / 1000.0)
        if now - lastSwipeFlickTime < cooldown {
            // In cooldown: ignore inertia ticks and suppress scrolling
            horizontalAccumulator = 0
            return true
        }

        if abs(dx) < 0.15 { return false }

        // Reset window if duration exceeded
        if now - horizontalStartTime > flickMaxDuration {
            horizontalAccumulator = 0
            horizontalStartTime = now
        }

        horizontalAccumulator += dx

        if abs(horizontalAccumulator) >= horizontalFlickThreshold {
            let isLeftFlick = horizontalAccumulator < 0
            let action = isLeftFlick ? config.flickLeftAction : config.flickRightAction

            didPerformGesture = true
            GestureDispatcher.dispatch(action)
            lastSwipeFlickTime = now
            horizontalAccumulator = 0
            verticalAccumulator = 0
            return true
        }

        return true // Suppress raw horizontal scroll deltas while button is held
    }

    // MARK: Vertical Swipe (Button-2 + Vertical swipe)

    /// Process vertical scroll deltas (Button-2 + Vertical scroll -> Mission Control / Apps).
    /// Returns `true` when the event must be suppressed.
    public func handleVerticalDelta(_ dy: Double) -> Bool {
        // Require Button 2 (or Button 3) to be held down!
        guard isModifierButtonHeld else {
            return false // Normal vertical scrolling when no button is held!
        }

        let config = ArcConfig.shared
        let now = Date().timeIntervalSince1970
        let cooldown = max(0.1, config.gestureCooldownMs / 1000.0)
        if now - lastSwipeFlickTime < cooldown {
            // In cooldown: ignore momentum ticks so Mission Control doesn't toggle repeatedly!
            verticalAccumulator = 0
            return true
        }

        if abs(dy) < 0.15 { return false }

        // Reset window if duration exceeded
        if now - verticalStartTime > verticalFlickMaxDuration {
            verticalAccumulator = 0
            verticalStartTime = now
        }

        verticalAccumulator += dy

        // Swipe UP (dy > 0): Mission Control
        if verticalAccumulator >= verticalFlickThreshold && config.swipeUpEnabled {
            didPerformGesture = true
            GestureDispatcher.dispatch(config.swipeUpAction)
            lastSwipeFlickTime = now
            verticalAccumulator = 0
            horizontalAccumulator = 0
            return true
        }

        // Swipe DOWN (dy < 0): Apps / App Drawer
        if verticalAccumulator <= -verticalFlickThreshold && config.swipeDownEnabled {
            didPerformGesture = true
            GestureDispatcher.dispatch(config.swipeDownAction)
            lastSwipeFlickTime = now
            verticalAccumulator = 0
            horizontalAccumulator = 0
            return true
        }

        return true // Suppress raw vertical scroll deltas while button is held
    }
}
