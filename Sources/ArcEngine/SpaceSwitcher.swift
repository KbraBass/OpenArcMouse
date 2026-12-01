import Foundation
import Cocoa
import ArcCore

/// Helpers for switching the active Space/Desktop.
///
/// Recent macOS (verified on 15+/26+) ignores *synthetic* Ctrl+Arrow key
/// events posted at the HID level, so the legacy key-injection path
/// "fires but does nothing". What works is the System Events scripting
/// helper, which posts the key combination through the accessibility
/// event path (session level). This type centralizes that mechanism:
///
/// 1. `postSystemEventsKey(_:)` — runs `osascript -e 'tell application
///     "System Events" to key code N using control down'`.
/// 2. `activeSpaceID()` — read-only verification via the private
///     SkyLight `SLSGetActiveSpace` API, resolved at runtime with
///     `dlopen`/`dlsym` (never linked, so it degrades gracefully if
///     Apple renames or removes the symbol).
///
/// `switchSpace(isLeft:)` in `GestureDispatcher` combines the two: it
/// posts via System Events, verifies the active space actually changed,
/// and retries once on failure before falling back to key injection.
public enum SpaceSwitcher {

    // MARK: - SkyLight (verification only)

    private typealias CGSMainConnectionIDFn = @convention(c) () -> Int64
    private typealias SLSGetActiveSpaceFn = @convention(c) () -> Int64

    private static var handle: UnsafeMutableRawPointer?
    private static var cgsMainConnectionID: CGSMainConnectionIDFn?
    private static var slsGetActiveSpace: SLSGetActiveSpaceFn?
    private static var setupRan = false

    private static func setupSkyLight() {
        guard !setupRan else { return }
        setupRan = true
        let path = "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"
        let h = dlopen(path, RTLD_NOW | RTLD_LOCAL)
        guard let h else { return }
        handle = h
        cgsMainConnectionID = unsafeBitCast(dlsym(h, "CGSMainConnectionID"), to: CGSMainConnectionIDFn?.self)
        slsGetActiveSpace = unsafeBitCast(dlsym(h, "SLSGetActiveSpace"), to: SLSGetActiveSpaceFn?.self)
        if let mainConn = cgsMainConnectionID, let defaultConnSym = dlsym(h, "_CGSDefaultConnection") {
            // Match the probe behavior: establish a default connection
            // before querying spaces.
            let setter = unsafeBitCast(defaultConnSym, to: (@convention(c) (Int64) -> Void)?.self)
            setter?(mainConn())
        }
    }

    /// The ID of the currently active space, or `nil` when the private
    /// API is unavailable (symbol renamed/removed). Never throws.
    public static func activeSpaceID() -> Int64? {
        setupSkyLight()
        guard let fn = slsGetActiveSpace else { return nil }
        return fn()
    }

    // MARK: - System Events (the actual switch)

    /// Posts a single key code with the Control modifier held, using the
    /// System Events scripting helper. Runs a child `osascript` process.
    /// Must be called off the main thread (it blocks until the helper
    /// exits, typically 50–200 ms).
    ///
    /// Returns `true` when the helper exited successfully. A non-zero
    /// status means the Apple Events call was rejected (e.g. the
    /// "control System Events" permission was denied).
    @discardableResult
    public static func postSystemEventsKey(keyCode: Int64) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = [
            "-e",
            "tell application \"System Events\" to key code \(keyCode) using control down"
        ]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return false
        }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    /// Key codes (ANSI virtual key codes, same values System Events uses).
    public enum ArrowKeyCode {
        public static let left: Int64 = 123   // kVK_LeftArrow
        public static let right: Int64 = 124  // kVK_RightArrow
    }

    /// Requests the Apple Events ("control System Events") TCC permission
    /// by performing a harmless System Events query. The system shows the
    /// grant dialog on first use when the permission is not yet granted.
    /// Safe to call from any thread.
    public static func promptForAppleEventsPermission() {
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = [
                "-e",
                "tell application \"System Events\" to get name of first process whose frontmost is true"
            ]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
            } catch {
                ArcEventMonitor.shared.record(
                    category: .gesture,
                    detail: "Apple Events: could not start osascript (\(error.localizedDescription))"
                )
            }
            process.waitUntilExit()
            if process.terminationStatus != 0 {
                ArcEventMonitor.shared.record(
                    category: .gesture,
                    detail: "Apple Events permission not granted — System Events rejected the call"
                )
            }
        }
    }
}
