import Cocoa
import CoreGraphics
import ArcCore

public struct GestureDispatcher {
    /// Routes a `GestureAction` to its category handler.
    public static func dispatch(_ action: GestureAction) {
        switch action {
        case .missionControl:
            dispatchSystem(.missionControl)
        case .appExpose:
            dispatchSystem(.appExpose)
        case .launchpad:
            dispatchSystem(.launchpad)
        case .switchSpaceLeft:
            dispatchSystem(.switchSpaceLeft)
        case .switchSpaceRight:
            dispatchSystem(.switchSpaceRight)
        case .middleClick:
            dispatchSystem(.middleClick)
        case .media(let a):
            dispatchMedia(a)
        case .browser(let a):
            dispatchBrowser(a)
        case .keyboard(let k):
            dispatchKeyboard(k)
        case .shell(let t, let cmd, let args):
            dispatchShell(t, cmd, args)
        case .launchApp(let name):
            dispatchLaunchApp(name)
        case .openURL(let urlStr):
            dispatchOpenURL(urlStr)
        case .openFile(let path):
            dispatchOpenFile(path)
        case .advanced(let id):
            // Resolve the deferred advanced action from config at dispatch time.
            if let entry = ArcConfig.shared.advancedActions.first(where: { $0.id == id }) {
                if case .advanced = entry.action { break }
                dispatch(entry.action)
            }
        case .none:
            break
        }
    }

    // MARK: - System

    private static func dispatchSystem(_ action: SystemAction) {
        switch action {
        case .missionControl:
            ArcEventMonitor.shared.recordGesture(action: "Mission Control")
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.exposelauncher") ??
                         URL(string: "file:///System/Applications/Mission%20Control.app") {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                NSWorkspace.shared.openApplication(at: url, configuration: config, completionHandler: nil)
            } else {
                postHotkey(modifierKey: 59, actionKey: 126, modifierFlag: .maskControl)
            }

        case .appExpose:
            ArcEventMonitor.shared.recordGesture(action: "App Exposé")
            postHotkey(modifierKey: 59, actionKey: 125, modifierFlag: .maskControl)

        case .launchpad:
            let isModern = FileManager.default.fileExists(atPath: "/System/Applications/Apps.app")
            let label = isModern ? "Apps" : "Launchpad"
            ArcEventMonitor.shared.recordGesture(action: label)

            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.apps.launcher") ??
                         URL(string: "file:///System/Applications/Apps.app") ??
                         NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.launchpad.launcher") ??
                         URL(string: "file:///System/Applications/Launchpad.app") {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                NSWorkspace.shared.openApplication(at: url, configuration: config, completionHandler: nil)
            }

        case .switchSpaceLeft:
            ArcEventMonitor.shared.recordGesture(action: "Switch Desktop Left")
            switchSpace(isLeft: true)

        case .switchSpaceRight:
            ArcEventMonitor.shared.recordGesture(action: "Switch Desktop Right")
            switchSpace(isLeft: false)

        case .middleClick:
            ArcEventMonitor.shared.recordGesture(action: "Middle Click (Button 3)")
            postMiddleClick()
        }
    }

    // MARK: - Media

    private static func dispatchMedia(_ action: MediaAction) {
        ArcEventMonitor.shared.recordGesture(action: action.displayName)
        postMediaKey(action.nxKeyType)
    }

    // MARK: - Browser

    private static func dispatchBrowser(_ action: BrowserAction) {
        switch action {
        case .back:
            ArcEventMonitor.shared.recordGesture(action: "Browser Back")
            postHotkey(modifierKey: 55, actionKey: 33, modifierFlag: .maskCommand)
        case .forward:
            ArcEventMonitor.shared.recordGesture(action: "Browser Forward")
            postHotkey(modifierKey: 55, actionKey: 30, modifierFlag: .maskCommand)
        }
    }

    // MARK: - Keyboard

    private static func dispatchKeyboard(_ combo: KeyCombo) {
        ArcEventMonitor.shared.recordGesture(action: combo.label.isEmpty ? "Key Combo" : combo.label)
        postKeyCombo(combo)
    }

    // MARK: - Shell

    private static func dispatchShell(_ type: ShellCommandType, _ cmd: String, _ args: [String]?) {
        guard !cmd.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        ArcEventMonitor.shared.recordGesture(action: type == .shellScript ? "Shell: \(cmd)" : "Exec: \(cmd)")
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            switch type {
            case .shellScript:
                process.executableURL = URL(fileURLWithPath: "/bin/bash")
                process.arguments = ["-c", cmd]
            case .executableWithArgs:
                process.executableURL = URL(fileURLWithPath: cmd)
                process.arguments = args ?? []
            }
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
            } catch {
                // Surface the failure in the Live Event Monitor (no disk logging).
                ArcEventMonitor.shared.record(category: .gesture, detail: "Shell failed: \(error.localizedDescription) — \(cmd)")
            }
        }
    }

    // MARK: - Application / URL / File

    private static func dispatchLaunchApp(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        ArcEventMonitor.shared.recordGesture(action: "Launch App: \(trimmed)")
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: trimmed) {
            NSWorkspace.shared.openApplication(at: url, configuration: config, completionHandler: nil)
            return
        }
        let appName = trimmed.hasSuffix(".app") ? String(trimmed.dropLast(4)) : trimmed
        let candidates = [
            "/Applications/\(appName).app",
            "/System/Applications/\(appName).app",
            "/System/Applications/Utilities/\(appName).app",
            (("~/Applications/\(appName).app") as NSString).expandingTildeInPath
        ]
        if let path = candidates.first(where: { FileManager.default.fileExists(atPath: $0) }) {
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: config, completionHandler: nil)
        } else {
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/Applications/\(appName).app"), configuration: config, completionHandler: nil)
        }
    }

    private static func dispatchOpenURL(_ urlStr: String) {
        let trimmed = urlStr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed) else { return }
        ArcEventMonitor.shared.recordGesture(action: "Open URL: \(trimmed)")
        NSWorkspace.shared.open(url)
    }

    private static func dispatchOpenFile(_ path: String) {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        ArcEventMonitor.shared.recordGesture(action: "Open File: \(trimmed)")
        let expanded = (trimmed as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded)
        NSWorkspace.shared.open(url)
    }

    // MARK: - Low-level event helpers

    /// Switches Desktop / Space on macOS.
    ///
    /// Recent macOS ignores synthetic Ctrl+Arrow posted at the HID level
    /// (the gesture "fires but does nothing"), so the primary path is the
    /// System Events scripting helper, which posts the combination through
    /// the accessibility event path. The switch is then *verified* with the
    /// SkyLight active-space query, retried once when the space did not
    /// change (System Events is occasionally swallowed), and finally falls
    /// back to legacy key injection.
    ///
    /// The whole sequence runs on a background queue: the helper process
    /// blocks for 50–200 ms and must never stall the main run loop.
    public static func switchSpace(isLeft: Bool) {
        let arrowKeyCode = isLeft ? SpaceSwitcher.ArrowKeyCode.left : SpaceSwitcher.ArrowKeyCode.right
        // Read configuration on the main thread; the worker only uses locals.
        let useSystemEvents = ArcConfig.shared.systemEventsSpaceSwitch

        DispatchQueue.global(qos: .userInteractive).async {
            let label = isLeft ? "Desktop Left" : "Desktop Right"
            let before = SpaceSwitcher.activeSpaceID()

            var switched = false
            if useSystemEvents {
                switched = Self.systemEventsSwitch(keyCode: arrowKeyCode, expectedBefore: before)
            }

            if !switched {
                if useSystemEvents {
                    ArcEventMonitor.shared.record(category: .gesture, detail: "System Events did not switch — trying key injection fallback")
                }
                postCtrlArrowHID(arrowKeyCode)
            }

            if let before {
                let after = SpaceSwitcher.activeSpaceID()
                if let after {
                    let note = after != before ? "" : " — space unchanged, check the Apple Events permission in Settings"
                    ArcEventMonitor.shared.record(category: .gesture, detail: "Switched \(label)\(note)")
                }
            }
        }
    }

    /// Posts the switch via System Events and verifies the active space
    /// actually changed, retrying the helper once when it was swallowed.
    /// Returns `false` only when verification says the space never moved.
    private static func systemEventsSwitch(keyCode: Int64, expectedBefore: Int64?) -> Bool {
        for attempt in 1...2 {
            guard SpaceSwitcher.postSystemEventsKey(keyCode: keyCode) else {
                ArcEventMonitor.shared.record(category: .gesture, detail: "System Events call failed (attempt \(attempt)) — check the Apple Events permission")
                return false
            }
            // Give the WindowServer time to complete the transition.
            usleep(450_000)

            // When the private API is unavailable we cannot verify; trust
            // the successful helper exit rather than double-firing.
            guard let before = expectedBefore else { return true }
            if let after = SpaceSwitcher.activeSpaceID() {
                if after != before { return true }
                if attempt == 1 {
                    ArcEventMonitor.shared.record(category: .gesture, detail: "Space unchanged after System Events — retrying")
                }
            } else {
                return true
            }
        }
        return false
    }

    /// Legacy synthetic Ctrl+Arrow key injection (HID level). Kept as the
    /// last-resort fallback; on recent macOS this is often ignored.
    private static func postCtrlArrowHID(_ arrowKey: Int64) {
        let keyCode = CGKeyCode(arrowKey)
        let source = CGEventSource(stateID: .hidSystemState)

        // 1. Press Ctrl key first (Key 59)
        if let ctrlDown = CGEvent(keyboardEventSource: source, virtualKey: 59, keyDown: true) {
            ctrlDown.flags = .maskControl
            ctrlDown.post(tap: .cghidEventTap)
        }

        usleep(40000)

        // 2. Press Arrow Key down (with Ctrl active)
        if let arrowDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true) {
            arrowDown.flags = .maskControl
            arrowDown.post(tap: .cghidEventTap)
        }

        usleep(60000)

        // 3. Release both simultaneously
        if let arrowUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) {
            arrowUp.flags = .maskControl
            arrowUp.post(tap: .cghidEventTap)
        }
        if let ctrlUp = CGEvent(keyboardEventSource: source, virtualKey: 59, keyDown: false) {
            ctrlUp.flags = []
            ctrlUp.post(tap: .cghidEventTap)
        }
    }

    /// Posts native middle click (Button 3) to the foreground application.
    /// Runs on a background queue: the up/down `usleep` timing must never
    /// block the main run loop (the event tap callback runs on it).
    public static func postMiddleClick() {
        DispatchQueue.global(qos: .userInteractive).async {
            guard let loc = CGEvent(source: nil)?.location else { return }
            let source = CGEventSource(stateID: .combinedSessionState)

            if let down = CGEvent(mouseEventSource: source, mouseType: .otherMouseDown, mouseCursorPosition: loc, mouseButton: .center) {
                down.setIntegerValueField(.mouseEventButtonNumber, value: 2)
                SyntheticEvents.tag(down)
                down.post(tap: .cgSessionEventTap)
            }

            usleep(15000)

            if let up = CGEvent(mouseEventSource: source, mouseType: .otherMouseUp, mouseCursorPosition: loc, mouseButton: .center) {
                up.setIntegerValueField(.mouseEventButtonNumber, value: 2)
                SyntheticEvents.tag(up)
                up.post(tap: .cgSessionEventTap)
            }
        }
    }

    /// Posts a single system-defined media key event (`NX_SYSDEFINED`) to the session.
    private static func postMediaKey(_ nxKey: Int32) {
        func makeMediaEvent(down: Bool) -> CGEvent? {
            let flags = down ? 0xa00 : 0xb00
            let data1 = Int((nxKey << 16) | Int32(flags))
            return NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(flags)),
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            )?.cgEvent
        }

        let downEvent = makeMediaEvent(down: true)
        let upEvent = makeMediaEvent(down: false)

        DispatchQueue.global(qos: .userInteractive).async {
            downEvent?.post(tap: .cghidEventTap)
            usleep(15000)
            upEvent?.post(tap: .cghidEventTap)
        }
    }

    /// Posts a user-defined keyboard shortcut (modifier flags + key code).
    private static func postKeyCombo(_ combo: KeyCombo) {
        DispatchQueue.global(qos: .userInteractive).async {
            let source = CGEventSource(stateID: .hidSystemState)
            let flags = CGEventFlags(rawValue: UInt64(combo.modifierFlags))

            if let down = CGEvent(keyboardEventSource: source, virtualKey: combo.keyCode, keyDown: true) {
                down.flags = flags
                down.post(tap: .cghidEventTap)
            }
            usleep(25000)
            if let up = CGEvent(keyboardEventSource: source, virtualKey: combo.keyCode, keyDown: false) {
                up.flags = flags
                up.post(tap: .cghidEventTap)
            }
        }
    }

    /// Posts hotkey transition with accurate timing to active user session (.cghidEventTap)
    private static func postHotkey(modifierKey: CGKeyCode, actionKey: CGKeyCode, modifierFlag: CGEventFlags) {
        DispatchQueue.global(qos: .userInteractive).async {
            let source = CGEventSource(stateID: .hidSystemState)

            if let modDown = CGEvent(keyboardEventSource: source, virtualKey: modifierKey, keyDown: true) {
                modDown.flags = modifierFlag
                modDown.post(tap: .cghidEventTap)
            }

            usleep(18000)

            if let keyDown = CGEvent(keyboardEventSource: source, virtualKey: actionKey, keyDown: true) {
                keyDown.flags = modifierFlag
                keyDown.post(tap: .cghidEventTap)
            }

            usleep(25000)

            if let keyUp = CGEvent(keyboardEventSource: source, virtualKey: actionKey, keyDown: false) {
                keyUp.flags = modifierFlag
                keyUp.post(tap: .cghidEventTap)
            }

            usleep(18000)

            if let modUp = CGEvent(keyboardEventSource: source, virtualKey: modifierKey, keyDown: false) {
                modUp.post(tap: .cghidEventTap)
            }
        }
    }
}
