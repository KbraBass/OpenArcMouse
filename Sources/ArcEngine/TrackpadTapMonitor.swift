import Foundation
import Combine
import AppKit
import IOKit
import ArcCore

// MARK: - MultitouchSupport private-framework mirror
//
// Apple's private MultitouchSupport framework exposes the raw trackpad
// contact stream (~100+ frames/s per surface) through plain C callbacks.
// OpenArcMouse observes it with dlopen/dlsym — the same graceful-degradation
// pattern SpaceSwitcher uses for the private SkyLight API — so nothing is
// ever linked against the framework and a future macOS rename/removal only
// disables this feature.
//
// The 96-byte MTTouch record layout below was verified live on macOS 27
// (Darwin 27) and matches the community references (Kyome22/
// OpenMultitouchSupport, chenyue42/tpgest). The size guard in
// `multitouchAPI` keeps the feature inert if Apple ever changes the layout.

fileprivate struct MTPoint2 { var x: Float; var y: Float }

/// Mirror of the framework's MTTouch contact record (96 bytes, verified).
fileprivate struct MTTouchRecord {
    var frame: Int32                        // 0
    var timestamp: Double                     // 8
    var identifier: Int32                     // 16  stable per contact
    var state: Int32                          // 20  0 not tracking, 1 start in range,
                                                 //     2 hover in range, 3 make touch,
                                                 //     4 touching, 5 break touch,
                                                 //     6 linger in range, 7 out of range
    var fingerId: Int32                       // 24
    var handId: Int32                          // 28
    var normalizedPosition: MTPoint2           // 32  0...1, origin bottom-left
    var normalizedVelocity: MTPoint2           // 40
    var total: Float                           // 48
    var pressure: Float                         // 52
    var angle: Float                             // 56
    var majorAxis: Float                          // 60
    var minorAxis: Float                          // 64
    var absolutePosition: (MTPoint2, MTPoint2) // 68
    var field14: Int32                           // 84
    var field15: Int32                           // 88
    var density: Float                            // 92
}

fileprivate typealias MTContactCallbackFn = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32
fileprivate typealias MTDeviceCreateListFn = @convention(c) () -> CFArray?
fileprivate typealias MTRegisterContactFrameCallbackFn = @convention(c) (OpaquePointer?, MTContactCallbackFn) -> Void
fileprivate typealias MTDeviceStartFn = @convention(c) (OpaquePointer?, Int32) -> Int32
fileprivate typealias MTDeviceGetFamilyIDFn = @convention(c) (OpaquePointer?, UnsafeMutablePointer<Int32>) -> Int32

fileprivate struct MultitouchAPI {
    let handle: UnsafeMutableRawPointer
    let createList: MTDeviceCreateListFn
    let registerCallback: MTRegisterContactFrameCallbackFn
    let start: MTDeviceStartFn
    let getFamilyID: MTDeviceGetFamilyIDFn?
}

/// Resolved once, lazily. `nil` when the framework is missing, the record
/// layout changed, or the expected symbols are gone — the feature then stays
/// permanently inert instead of misreading memory.
fileprivate let multitouchAPI: MultitouchAPI? = {
    guard MemoryLayout<MTTouchRecord>.size == 96 else { return nil }
    let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
    guard let h = dlopen(path, RTLD_NOW | RTLD_LOCAL) else { return nil }
    guard let createSym = dlsym(h, "MTDeviceCreateList"),
          let registerSym = dlsym(h, "MTRegisterContactFrameCallback"),
          let startSym = dlsym(h, "MTDeviceStart") else {
        dlclose(h)
        return nil
    }
    let familySym = dlsym(h, "MTDeviceGetFamilyID")
    return MultitouchAPI(
        handle: h,
        createList: unsafeBitCast(createSym, to: MTDeviceCreateListFn.self),
        registerCallback: unsafeBitCast(registerSym, to: MTRegisterContactFrameCallbackFn.self),
        start: unsafeBitCast(startSym, to: MTDeviceStartFn.self),
        getFamilyID: familySym.map { unsafeBitCast($0, to: MTDeviceGetFamilyIDFn.self) }
    )
}()

/// File-scope C callback — the framework offers no context pointer, so
/// everything routes through the singleton (same pattern as EventTapManager's
/// `eventTapCallback`). May arrive on a framework-internal thread; all state
/// it touches is lock-guarded.
fileprivate func trackpadContactFrameCallback(
    _ dev: UnsafeMutableRawPointer?,
    _ touches: UnsafeMutableRawPointer?,
    _ count: Int32,
    _ ts: Double,
    _ frame: Int32
) -> Int32 {
    TrackpadTapMonitor.shared.processContactFrame(touches: touches, count: count, deviceKey: dev.map { UInt(bitPattern: $0) } ?? 0)
    return 0
}

/// File-scope IOKit notification callback for trackpad hot-plug events.
/// Drains the notification iterator and debounces one MT enumeration on the
/// main thread. The notification itself is owned by the port for the process
/// lifetime.
fileprivate func hotPlugCallback(
    _ refcon: UnsafeMutableRawPointer?,
    _ iterator: io_iterator_t
) -> Void {
    guard let refcon = refcon else { return }
    let monitor = Unmanaged<TrackpadTapMonitor>.fromOpaque(refcon).takeUnretainedValue()
    // Consume every notified entry so the notification stays armed.
    var entry = IOIteratorNext(iterator)
    while entry != 0 {
        IOObjectRelease(entry)
        entry = IOIteratorNext(iterator)
    }
    monitor.scheduleRescan()
}

// MARK: - Monitor

/// Observes raw multitouch contacts from native Apple trackpads (built-in and
/// Magic Trackpad) and maps 3-/4-finger tap + double-tap to configured
/// `GestureAction`s.
///
/// Observation-only by design: OpenArcMouse never intercepts, modifies, or
/// suppresses a trackpad event — the surface keeps working natively (scrolling,
/// clicks, system gestures) and this monitor merely watches the contact stream
/// to recognize multi-finger taps.
public final class TrackpadTapMonitor: ObservableObject {
    public static let shared = TrackpadTapMonitor()

    /// Whether the private MultitouchSupport framework could be loaded and its
    /// expected symbols resolved. When `false`, the feature is permanently inert.
    public static var isFrameworkAvailable: Bool { multitouchAPI != nil }

    @Published public private(set) var isMonitoring: Bool = false
    @Published public private(set) var deviceCount: Int = 0

    // MARK: Tuning constants

    /// A contact session shorter than this counts as a tap (vs. a hold).
    private static let tapMaxDuration: TimeInterval = 0.6
    /// Per-finger travel (normalized 0...1 units) above which a session is a
    /// swipe/drag rather than a tap.
    private static let tapMaxMove: Double = 0.08
    /// Two taps with the same finger count inside this window form a double-tap
    /// (matches `GestureEngine`'s Arc-mouse 3-finger double-click threshold).
    private static let doubleTapWindow: TimeInterval = 0.38
    /// If no frames arrive for this long while a session is open, the session
    /// is treated as ended (safety net for frameworks that go silent on lift).
    private static let sessionIdleThreshold: TimeInterval = 0.4
    /// Consecutive session ends closer together than this, with the same finger
    /// count, are one physical tap whose fingers bounced on the surface — they
    /// are merged instead of firing once per bounce.
    private static let tapMergeGap: TimeInterval = 0.18
    /// Contact pressure (`MTTouch.pressure`, raw sensor units) at or above which
    /// a force press is recognized. Calibrated against live captures on macOS 27:
    /// light taps/clicks stay ≤ ~120, force presses sustain 121–531. The raw
    /// value is not documented — if a future macOS rescales it, adjust this.
    private static let forcePressureThreshold: Double = 120
    /// Hysteresis floor for the force trigger: pressure at or below this value
    /// re-arms the trigger immediately (a full release), so the pressure
    /// oscillation of a single press can never re-fire it.
    private static let forcePressureFloor: Double = 72
    /// Sustained-low re-arm delay: while the down contacts' pressure stays below
    /// the threshold for at least this long (e.g. fingers resting lightly, or a
    /// partial release between presses), the trigger re-arms — so a second,
    /// deliberate press always fires even if pressure never dropped to the floor.
    private static let forceRearmDelay: TimeInterval = 0.15

    // MARK: State (lock-guarded; callbacks may arrive on a framework thread)

    private struct ContactSession {
        var sessionActive = false
        var sessionStartWall: TimeInterval = 0
        var peakCount = 0
        var maxMove: Float = 0
        var firstPositions: [Int: (Float, Float)] = [:]
        var lastFrameWall: TimeInterval = 0
        var lastTapWall: TimeInterval = 0
        var lastTapCount = 0
        /// Merge anchor: wall time + finger count of the previous session end,
        /// used to coalesce finger-bounce ends into one logical tap.
        var lastEndWall: TimeInterval = 0
        var lastEndCount = 0
        /// Highest contact pressure seen this session (raw sensor units). Sessions
        /// that reached the force threshold are force presses, not taps.
        var maxPressure: Double = 0
        /// Hysteresis state of the force trigger: armed = a press may fire.
        var forceArmed = true
        /// Wall time when the pressure last dropped below the threshold (0 =
        /// pressure is currently at/above it). Feeds the sustained-low re-arm.
        var lowPressureSince: TimeInterval = 0
    }

    private let lock = NSLock()
    private var sessions: [UInt: ContactSession] = [:]
    private var registeredKeys: Set<UInt> = []
    /// Per-trigger-type cooldown stamps ("tap:3", "double:4", …), lock-guarded.
    private var lastTapFires: [String: TimeInterval] = [:]

    private var watchdogTimer: Timer?
    private var wakeObserver: NSObjectProtocol?
    /// IOKit hot-plug notifications for the private trackpad service. MT
    /// enumeration is event-driven ONLY (never polled): `MTDeviceCreateList`
    /// hands back fresh device wrapper objects on every call and the framework
    /// spawns a permanent thread per `MTRegisterContactFrameCallback` /
    /// `MTDeviceStart`, so re-enumerating on a timer leaked ~1,400 threads
    /// per hour and eventually hung the whole process (main-thread stalls →
    /// event-tap timeouts → flipped scroll direction, random gestures).
    private var hotPlugNotificationPort: IONotificationPortRef?
    private var hotPlugIterators: [io_iterator_t] = []
    /// Lock-guarded coalescing flag for `scheduleRescan`; the pending work
    /// item is cancelled in `endMonitoring` so a queued rescan can never
    /// outlive monitoring.
    private var rescanScheduled = false
    private var pendingRescanWork: DispatchWorkItem?

    private init() {
        // Trackpad contact streams can go silent for a process after system
        // sleep; a fresh enumeration on wake revives them (and picks up any
        // re-created device handles).
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.scheduleRescan()
        }
    }

    // MARK: Lifecycle

    /// Starts monitoring if the feature is enabled in config and the framework
    /// is available. Called once at launch (AppDelegate) and from the Settings
    /// toggle via `syncWithConfig()`.
    public func start() {
        syncWithConfig()
    }

    /// (Re)evaluates monitoring against the current config toggle. Main-thread
    /// callers (Settings UI, AppDelegate). Permanently inert when the private
    /// framework is unavailable.
    public func syncWithConfig() {
        let enabled = ArcConfig.shared.trackpadGesturesEnabled && TrackpadTapMonitor.isFrameworkAvailable
        if enabled {
            if !isMonitoring {
                beginMonitoring()
            }
        } else if isMonitoring {
            endMonitoring()
        }
    }

    /// Toggling the Settings switch off→on re-enumerates the MT devices, and
    /// because wrapper identity churns (see `hotPlugNotificationPort`) each
    /// cycle re-registers — the framework spawns fresh threads per cycle.
    /// That churn is bounded by explicit user action; it is never triggered
    /// by a timer.
    private func beginMonitoring() {
        guard !isMonitoring else { return }
        isMonitoring = true
        ArcEventMonitor.shared.record(category: .device, detail: "Trackpad monitoring enabled")
        startHotPlugWatching()
        scheduleRescan()

        // Safety net: evaluate sessions whose frames went silent (the framework
        // normally delivers an empty frame when the last finger lifts, but not
        // always).
        let watchdog = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.evaluateStaleSessions()
        }
        RunLoop.main.add(watchdog, forMode: .common)
        watchdogTimer = watchdog
    }

    private func endMonitoring() {
        guard isMonitoring else { return }
        isMonitoring = false
        watchdogTimer?.invalidate(); watchdogTimer = nil
        lock.lock()
        // The cancelled work item's closure never runs, and it is the only
        // place `rescanScheduled` is cleared — reset it here or the flag
        // stays stuck true forever, silently blocking every future rescan
        // (reviewer-found, round 2). The cancel lives under the same lock
        // so the work item is only touched while guarded.
        rescanScheduled = false
        pendingRescanWork?.cancel(); pendingRescanWork = nil
        sessions.removeAll()
        registeredKeys.removeAll()
        lastTapFires.removeAll()
        lock.unlock()
        ArcEventMonitor.shared.record(category: .device, detail: "Trackpad monitoring disabled")
    }

    // MARK: Device enumeration

    /// Coalesces bursty hot-plug / wake events into a single MT enumeration.
    /// Enumeration must stay event-driven — see `hotPlugNotificationPort`.
    fileprivate func scheduleRescan() {
        // `hotPlugCallback` fires on the main run loop (the notification's
        // run-loop source is added there) and the wake observer uses
        // `.main` — but the flag is lock-guarded so the check-then-set stays
        // atomic even if framework delivery ever moves off-main.
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.lock.lock()
            self.rescanScheduled = false
            self.lock.unlock()
            self.rescanDevices()
        }
        lock.lock()
        guard isMonitoring, !rescanScheduled else {
            lock.unlock()
            return
        }
        rescanScheduled = true
        // The work item is only ever touched while the lock is held (here and
        // in endMonitoring), so the flag and its work item stay consistent
        // even if framework delivery ever moves off-main.
        pendingRescanWork = work
        lock.unlock()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75, execute: work)
    }

    /// Arms IOKit matched/terminated notifications for the private trackpad
    /// service so hot-plugged trackpads (Magic Trackpad) are still picked up
    /// without an app restart — but without polling `MTDeviceCreateList`,
    /// which leaks a framework thread per registration round.
    private func startHotPlugWatching() {
        guard hotPlugNotificationPort == nil else { return }
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else {
            ArcEventMonitor.shared.record(
                category: .device,
                detail: "Trackpad hot-plug watching unavailable (IONotificationPortCreate failed) — MT enumeration happens at start/wake only")
            return
        }
        // The run loop retains the source for the process lifetime; the
        // takeRetainedValue() balance is intentionally never released.
        let source = IONotificationPortGetRunLoopSource(port).takeRetainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        hotPlugNotificationPort = port

        // Safe: TrackpadTapMonitor is a process-lifetime singleton, so the
        // unretained refcon outlives every notification.
        let context = Unmanaged.passUnretained(self).toOpaque()
        var armed = 0
        for notificationType in [kIOMatchedNotification, kIOTerminatedNotification] {
            guard let matching = IOServiceMatching("AppleMultitouchTrackpadHIDEventDriver") else {
                ArcEventMonitor.shared.record(
                    category: .device,
                    detail: "Trackpad hot-plug watching unavailable (IOServiceMatching returned nil for AppleMultitouchTrackpadHIDEventDriver — could not build the service match)")
                continue
            }
            var iterator: io_iterator_t = 0
            let result = IOServiceAddMatchingNotification(
                port, notificationType, matching, hotPlugCallback, context, &iterator
            )
            guard result == KERN_SUCCESS else {
                ArcEventMonitor.shared.record(
                    category: .device,
                    detail: "Trackpad hot-plug notification (type \(notificationType)) failed: IOReturn \(result)")
                continue
            }
            armed += 1
            hotPlugIterators.append(iterator)
            // Drain the initial backlog so later changes trigger the callback.
            var entry = IOIteratorNext(iterator)
            while entry != 0 {
                IOObjectRelease(entry)
                entry = IOIteratorNext(iterator)
            }
        }
        if armed == 0 {
            ArcEventMonitor.shared.record(
                category: .device,
                detail: "Trackpad hot-plug watching armed with 0 notifications — a Magic Trackpad hot-plug may need an app restart or Settings toggle to pick up")
        }
    }

    /// Enumerates the framework's trackpad devices and registers contact
    /// callbacks for any not seen before. Runs on the main thread, triggered
    /// only by events (initial start, wake, hot-plug notifications, Settings
    /// toggle) — never by a timer.
    private func rescanDevices() {
        guard isMonitoring, let api = multitouchAPI else { return }
        guard let list = api.createList() else {
            ArcEventMonitor.shared.record(category: .device, detail: "Trackpad enumeration returned no list")
            return
        }

        let count = CFArrayGetCount(list)
        var currentKeys = Set<UInt>()
        var newlyRegistered = 0

        var i: CFIndex = 0
        while i < count {
            guard let raw = CFArrayGetValueAtIndex(list, i) else { i += 1; continue }
            let key = UInt(bitPattern: raw)
            currentKeys.insert(key)

            var alreadyRegistered: Bool
            lock.lock()
            alreadyRegistered = registeredKeys.contains(key)
            lock.unlock()
            guard !alreadyRegistered else { i += 1; continue }

            // MTDeviceGetFamilyID distinguishes trackpads (e.g. 111 = internal)
            // from mice that can also appear in the list (112/113). Skip mice;
            // when the symbol is missing, accept everything.
            var family: Int32 = -1
            if let getFamilyID = api.getFamilyID {
                _ = withUnsafeMutablePointer(to: &family) { getFamilyID(OpaquePointer(raw), $0) }
            }
            if family == 112 || family == 113 { i += 1; continue }

            lock.lock()
            registeredKeys.insert(key)
            lock.unlock()

            api.registerCallback(OpaquePointer(raw), trackpadContactFrameCallback)
            _ = api.start(OpaquePointer(raw), 0)
            newlyRegistered += 1
            i += 1
        }

        // Reconcile: devices that disappeared (unplugged Magic Trackpad) drop
        // out of tracking. Their framework-side registration is left alone —
        // calling framework functions with possibly-stale pointers is avoided
        // by design; a dead device simply stops delivering frames.
        lock.lock()
        let stale = registeredKeys.subtracting(currentKeys)
        for key in stale {
            registeredKeys.remove(key)
            sessions[key] = nil
        }
        let total = registeredKeys.count
        lock.unlock()

        if !stale.isEmpty || newlyRegistered > 0 || total != deviceCount {
            ArcEventMonitor.shared.record(category: .device, detail: "Trackpad devices: \(total) tracked (+\(newlyRegistered) new, -\(stale.count) gone)")
        }
        DispatchQueue.main.async {
            self.deviceCount = total
        }
    }

    // MARK: Contact processing

    /// Parses one framework contact frame and maintains the per-device tap
    /// state machine. Called from the file-scope C callback, possibly on a
    /// framework-internal thread — all shared state is lock-guarded and every
    /// @Published mutation is hopped to the main thread.
    fileprivate func processContactFrame(touches: UnsafeMutableRawPointer?, count: Int32, deviceKey: UInt) {
        guard isMonitoring else { return }

        // Contacts currently "down" = states 3 (make touch) and 4 (touching).
        // Hovering (2) and lift states (5...7) are deliberately excluded.
        var down = Set<Int>()
        var positions: [(Int, Float, Float)] = []
        var frameMaxPressure: Double = 0
        if let touches = touches, count > 0 {
            let buf = UnsafeBufferPointer(
                start: touches.assumingMemoryBound(to: MTTouchRecord.self),
                count: Int(count)
            )
            for touch in buf where touch.state == 3 || touch.state == 4 {
                let id = Int(touch.identifier)
                down.insert(id)
                positions.append((id, touch.normalizedPosition.x, touch.normalizedPosition.y))
                frameMaxPressure = max(frameMaxPressure, Double(touch.pressure))
            }
        }

        let now = Date().timeIntervalSince1970
        let cooldown = max(0.05, ArcConfig.shared.gestureCooldownMs / 1000.0)
        lock.lock()
        var session = sessions[deviceKey] ?? ContactSession()
        var detectedTap: (fingers: Int, isDouble: Bool)? = nil
        var detectedForce: Int? = nil

        // Force-touch edge detection (hysteresis): fire once when the down
        // contacts' pressure crosses the threshold upward. The trigger re-arms
        // when pressure drops to the floor (full release), stays below the
        // threshold for `forceRearmDelay` (resting fingers / partial release
        // between presses), or every finger lifts. Finger count = simultaneous
        // down contacts at the crossing, so it comes from the contact stream,
        // not from counting high-pressure contacts (which do not map 1:1).
        if frameMaxPressure >= TrackpadTapMonitor.forcePressureThreshold {
            session.lowPressureSince = 0
            if session.forceArmed {
                session.forceArmed = false
                let fingers = down.count
                if (2...4).contains(fingers),
                   cooldownOK("force:\(fingers)", now: now, cooldown: cooldown) {
                    detectedForce = fingers
                }
            }
        } else if frameMaxPressure <= TrackpadTapMonitor.forcePressureFloor {
            session.forceArmed = true
            session.lowPressureSince = 0
        } else {
            // MID band (floor < pressure < threshold): re-arm after a sustained
            // dip below the threshold.
            if session.lowPressureSince == 0 {
                session.lowPressureSince = now
            } else if now - session.lowPressureSince >= TrackpadTapMonitor.forceRearmDelay {
                session.forceArmed = true
                session.lowPressureSince = 0
            }
        }

        if down.isEmpty {
            if session.sessionActive {
                // All fingers lifted — evaluate the finished session.
                detectedTap = evaluateEndedSession(&session, now: now, cooldown: cooldown)
            }
            session.lastFrameWall = now
        } else {
            if !session.sessionActive {
                session.sessionActive = true
                session.sessionStartWall = now
                session.peakCount = 0
                session.maxMove = 0
                session.maxPressure = 0
                session.firstPositions = [:]
            }
            session.peakCount = max(session.peakCount, down.count)
            session.maxPressure = max(session.maxPressure, frameMaxPressure)
            for (id, x, y) in positions {
                let first = session.firstPositions[id] ?? (x, y)
                session.firstPositions[id] = first
                let dx = x - first.0
                let dy = y - first.1
                let move = Float((dx * dx + dy * dy).squareRoot())
                session.maxMove = max(session.maxMove, move)
            }
            session.lastFrameWall = now
        }

        sessions[deviceKey] = session
        let tap = detectedTap
        let force = detectedForce
        lock.unlock()

        if let tap = tap {
            fireTap(fingers: tap.fingers, isDouble: tap.isDouble)
        }
        if let force = force {
            fireForcePress(fingers: force)
        }
    }

    /// Safety net: closes sessions whose frames went silent (framework did not
    /// deliver an end frame). Main-thread timer callback.
    private func evaluateStaleSessions() {
        guard isMonitoring else { return }
        let now = Date().timeIntervalSince1970
        let cooldown = max(0.05, ArcConfig.shared.gestureCooldownMs / 1000.0)
        var staleKeys: [UInt] = []
        var detectedTaps: [(fingers: Int, isDouble: Bool)] = []

        lock.lock()
        for (key, session) in sessions where session.sessionActive {
            if now - session.lastFrameWall > TrackpadTapMonitor.sessionIdleThreshold {
                staleKeys.append(key)
            }
        }
        for key in staleKeys {
            var session = sessions[key] ?? ContactSession()
            guard session.sessionActive else { continue }
            if let tap = evaluateEndedSession(&session, now: now, cooldown: cooldown) {
                detectedTaps.append(tap)
            }
            sessions[key] = session
        }
        lock.unlock()

        for tap in detectedTaps {
            fireTap(fingers: tap.fingers, isDouble: tap.isDouble)
        }
    }

    /// Evaluates a finished contact session (all fingers lifted, or frames went
    /// silent) and returns the tap to fire, if any. The caller holds `lock`.
    ///
    /// Two filters cooperate here:
    /// - **Bounce merge** — a physical tap often makes the fingers bounce: the
    ///   contacts momentarily all leave the "down" states, ending the session,
    ///   then re-make. Ends closer together than `tapMergeGap` with the same
    ///   finger count are one logical tap; only the first fires.
    /// - **Cooldown filter** — the same per-trigger-type cooldown the other
    ///   gesture families use (`ArcConfig.gestureCooldownMs`, user-tunable),
    ///   so residual flapping can never fire faster than once per cooldown.
    private func evaluateEndedSession(_ session: inout ContactSession, now: TimeInterval, cooldown: TimeInterval) -> (fingers: Int, isDouble: Bool)? {
        let duration = now - session.sessionStartWall
        let fingers = session.peakCount
        var result: (fingers: Int, isDouble: Bool)?

        // A session that reached the force pressure threshold was a force press,
        // not a tap — its action already fired from the edge detector, and the
        // tap family must not also fire for it.
        let wasForcePress = session.maxPressure >= TrackpadTapMonitor.forcePressureThreshold

        if (fingers == 3 || fingers == 4), !wasForcePress,
           duration <= TrackpadTapMonitor.tapMaxDuration,
           Double(session.maxMove) <= TrackpadTapMonitor.tapMaxMove {
            let isBounce = session.lastEndCount == fingers
                && now - session.lastEndWall <= TrackpadTapMonitor.tapMergeGap
            session.lastEndWall = now
            session.lastEndCount = fingers
            if !isBounce {
                let isDouble = session.lastTapCount == fingers
                    && now - session.lastTapWall <= TrackpadTapMonitor.doubleTapWindow
                session.lastTapCount = isDouble ? 0 : fingers
                session.lastTapWall = isDouble ? 0 : now
                let key = isDouble ? "double:\(fingers)" : "tap:\(fingers)"
                if cooldownOK(key, now: now, cooldown: cooldown) {
                    result = (fingers, isDouble)
                }
            }
        } else {
            // Travelled or held too long: a swipe/drag/hold, not a tap.
            session.lastTapCount = 0
            session.lastTapWall = 0
        }

        session.sessionActive = false
        session.peakCount = 0
        session.maxMove = 0
        session.maxPressure = 0
        session.forceArmed = true // fingers lifted: re-arm the force trigger
        session.lowPressureSince = 0
        session.firstPositions = [:]
        return result
    }

    /// True when at least `cooldown` seconds elapsed since the last fire for
    /// `key` (or it never fired); stamps the new timestamp on a hit only.
    /// The caller holds `lock`.
    private func cooldownOK(_ key: String, now: TimeInterval, cooldown: TimeInterval) -> Bool {
        if let last = lastTapFires[key], now - last < cooldown {
            return false
        }
        lastTapFires[key] = now
        return true
    }

    // MARK: Action dispatch

    /// Routes a recognized force press (2/3/4 fingers) to the configured
    /// action. All config reads happen on the main thread.
    private func fireForcePress(fingers: Int) {
        DispatchQueue.main.async {
            let config = ArcConfig.shared
            guard config.trackpadGesturesEnabled else { return }

            let action: GestureAction
            switch fingers {
            case 2: action = config.trackpadForceTwoFingerAction
            case 3: action = config.trackpadForceThreeFingerAction
            case 4: action = config.trackpadForceFourFingerAction
            default: action = .none
            }
            guard action != .none else { return }

            ArcEventMonitor.shared.record(category: .gesture, detail: "Trackpad \(fingers)-finger force press -> \(action.displayName)")
            GestureDispatcher.dispatch(action)
        }
    }

    /// Routes a recognized tap to the configured action. All config reads and
    /// @Published mutations happen on the main thread.
    private func fireTap(fingers: Int, isDouble: Bool) {
        DispatchQueue.main.async {
            let config = ArcConfig.shared
            guard config.trackpadGesturesEnabled else { return }

            let singleAction: GestureAction
            let doubleAction: GestureAction
            if fingers == 3 {
                singleAction = config.trackpadThreeFingerTapAction
                doubleAction = config.trackpadThreeFingerDoubleTapAction
            } else {
                singleAction = config.trackpadFourFingerTapAction
                doubleAction = config.trackpadFourFingerDoubleTapAction
            }

            // Mouse parity: a double-tap fires the single-tap action on each
            // tap, plus the double-tap action on the second one. Users who only
            // want the double action set the single action to None.
            if !isDouble, singleAction != .none {
                ArcEventMonitor.shared.record(category: .gesture, detail: "Trackpad \(fingers)-finger tap -> \(singleAction.displayName)")
                GestureDispatcher.dispatch(singleAction)
            }
            if isDouble, doubleAction != .none {
                ArcEventMonitor.shared.record(category: .gesture, detail: "Trackpad \(fingers)-finger double-tap -> \(doubleAction.displayName)")
                GestureDispatcher.dispatch(doubleAction)
            }
        }
    }
}