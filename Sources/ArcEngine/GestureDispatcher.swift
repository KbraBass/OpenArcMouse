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
        postMediaKey(action.mediaKeyCode)
    }

    // MARK: - Browser

    private static func dispatchBrowser(_ action: BrowserAction) {
        switch action {
        case .back:
            ArcEventMonitor.shared.recordGesture(action: "Browser Back")
            postHotkey(modifierKey: 55, actionKey: 33, modifierFlag: .maskCommand)
        case .forward:
            ArcEventMonitor.shared.recordGesture(action: "Browser Forward")
            postHotkey(modifierKey: 55, actionKey: 30, modifierFlag: .maskControl)
        }
    }

    // MARK: - Keyboard

    private static func dispatchKeyboard(_ combo: KeyCombo) {
        ArcEventMonitor.shared.recordGesture(action: combo.label.isEmpty ? "Key Combo" : combo.label)
        postKeyCombo(combo)
    }

    // MARK: - Shell

    private static func dispatchShell(_ type: ShellCommandType, _ cmd: String, _ args: [String]?) {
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
        ArcEventMonitor.shared.recordGesture(action: "Launch App: \(name)")
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: name) {
            NSWorkspace.shared.openApplication(at: url, configuration: config, completionHandler: nil)
        } else if let url = URL(string: "file:///Applications/\(name).app") {
            NSWorkspace.shared.openApplication(at: url, configuration: config, completionHandler: nil)
        }
    }

    private static func dispatchOpenURL(_ urlStr: String) {
        ArcEventMonitor.shared.recordGesture(action: "Open URL: \(urlStr)")
        if let url = URL(string: urlStr) {
            NSWorkspace.shared.open(url)
        }
    }

    private static func dispatchOpenFile(_ path: String) {
        ArcEventMonitor.shared.recordGesture(action: "Open File: \(path)")
        let url = URL(fileURLWithPath: path)
        NSWorkspace.shared.open(url)
    }

    // MARK: - Low-level event helpers

    /// Directly switches Desktop / Space on macOS with precise timed key transitions
    public static func switchSpace(isLeft: Bool) {
        let arrowKey: CGKeyCode = isLeft ? 123 : 124

        DispatchQueue.global(qos: .userInteractive).async {
            let source = CGEventSource(stateID: .hidSystemState)

            // 1. Press Ctrl key first (Key 59)
            if let ctrlDown = CGEvent(keyboardEventSource: source, virtualKey: 59, keyDown: true) {
                ctrlDown.flags = .maskControl
                ctrlDown.post(tap: .cghidEventTap)
            }

            usleep(40000)

            // 2. Press Arrow Key down (with Ctrl active)
            if let arrowDown = CGEvent(keyboardEventSource: source, virtualKey: arrowKey, keyDown: true) {
                arrowDown.flags = .maskControl
                arrowDown.post(tap: .cghidEventTap)
            }

            usleep(60000)

            // 3. Release both simultaneously
            if let arrowUp = CGEvent(keyboardEventSource: source, virtualKey: arrowKey, keyDown: false) {
                arrowUp.flags = .maskControl
                arrowUp.post(tap: .cghidEventTap)
            }
            if let ctrlUp = CGEvent(keyboardEventSource: source, virtualKey: 59, keyDown: false) {
                ctrlUp.flags = []
                ctrlUp.post(tap: .cghidEventTap)
            }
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

    /// Posts a single media key event (volume, play/pause, etc.) to the session.
    private static func postMediaKey(_ keyCode: CGKeyCode) {
        DispatchQueue.global(qos: .userInteractive).async {
            let source = CGEventSource(stateID: .hidSystemState)
            if let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true) {
                down.post(tap: .cghidEventTap)
            }
            usleep(15000)
            if let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) {
                up.post(tap: .cghidEventTap)
            }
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
