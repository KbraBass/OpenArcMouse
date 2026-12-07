import Foundation
import CoreGraphics
import AppKit
import IOKit.hidsystem

// MARK: - Action sub-domains (internal helpers)

/// System-level navigation and window-management actions.
public enum SystemAction: String, CaseIterable, Codable {
    case missionControl
    case appExpose
    case launchpad
    case switchSpaceLeft
    case switchSpaceRight
    case middleClick
}

/// Multimedia controls dispatched as system media key events.
public enum MediaAction: String, CaseIterable, Codable {
    case volumeUp
    case volumeDown
    case mute
    case playPause
    case nextTrack
    case previousTrack

    /// HID `NX_KEYTYPE_*` constant used in `NX_SYSDEFINED` media key events.
    public var nxKeyType: Int32 {
        switch self {
        case .volumeUp: return NX_KEYTYPE_SOUND_UP
        case .volumeDown: return NX_KEYTYPE_SOUND_DOWN
        case .mute: return NX_KEYTYPE_MUTE
        case .playPause: return NX_KEYTYPE_PLAY
        case .nextTrack: return NX_KEYTYPE_NEXT
        case .previousTrack: return NX_KEYTYPE_PREVIOUS
        }
    }

    public var displayName: String {
        switch self {
        case .volumeUp: return "Volume Up"
        case .volumeDown: return "Volume Down"
        case .mute: return "Mute / Unmute"
        case .playPause: return "Play / Pause"
        case .nextTrack: return "Next Track"
        case .previousTrack: return "Previous Track"
        }
    }
}

/// Browser navigation actions.
public enum BrowserAction: String, CaseIterable, Codable {
    case back
    case forward

    public var displayName: String {
        switch self {
        case .back: return "Browser Back"
        case .forward: return "Browser Forward"
        }
    }
}

/// A single keyboard shortcut: modifier flags + key code.
public struct KeyCombo: Hashable, Codable {
    public var modifierFlags: UInt
    public var keyCode: CGKeyCode
    public var label: String

    public var id: String { "\(modifierFlags)-\(keyCode)" }

    public init(modifierFlags: UInt = NSEvent.ModifierFlags.command.rawValue,
         keyCode: CGKeyCode = 0,
         label: String = "") {
        self.modifierFlags = modifierFlags
        self.keyCode = keyCode
        self.label = label
    }
}

/// A structured background command.
public enum ShellCommandType: String, CaseIterable, Codable {
    case shellScript
    case executableWithArgs
}

// MARK: - Advanced action entry

/// A named advanced action entry that can be referenced by gesture dropdowns.
/// Each entry has a stable UUID, a user-editable label, and a concrete GestureAction.
/// The action must be a "leaf" type — it must NOT be `.advanced(id:)` to avoid infinite loops.
public struct AdvancedActionEntry: Identifiable, Hashable, Codable {
    public let id: UUID
    public var label: String
    public var action: GestureAction

    public init(id: UUID = UUID(), label: String = "Advanced 1", action: GestureAction = .none) {
        self.id = id
        self.label = label
        self.action = Self.sanitizeAction(action)
    }

    static func defaultLabel(for index: Int) -> String {
        "Advanced \(index)"
    }

    /// Ensures the action is a concrete leaf type, not a self-reference.
    static func sanitizeAction(_ action: GestureAction) -> GestureAction {
        // If someone accidentally sets .advanced(id:) as the entry's own action,
        // collapse it to .none to prevent infinite dispatch loops.
        if case .advanced = action {
            return .none
        }
        return action
    }
}

// MARK: - Action Category (for the editor picker)

/// Broad categories of actions used in the Advanced Action Editor.
public enum ActionCategory: String, CaseIterable, Codable, Identifiable {
    case system
    case media
    case browser
    case keyboard
    case shell
    case launchApp
    case openURL
    case openFile
    case none

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return "System"
        case .media: return "Media"
        case .browser: return "Browser"
        case .keyboard: return "Keyboard Shortcut"
        case .shell: return "Shell Command"
        case .launchApp: return "Launch App"
        case .openURL: return "Open URL"
        case .openFile: return "Open File"
        case .none: return "None"
        }
    }

    public var iconName: String {
        switch self {
        case .system: return "rectangle.3.group"
        case .media: return "music.note"
        case .browser: return "safari.fill"
        case .keyboard: return "keyboard.fill"
        case .shell: return "terminal.fill"
        case .launchApp: return "app.fill"
        case .openURL: return "link"
        case .openFile: return "doc.fill"
        case .none: return "minus.circle"
        }
    }

    /// Default action for this category (used when switching categories).
    public var defaultAction: GestureAction {
        switch self {
        case .system: return .missionControl
        case .media: return .media(.volumeUp)
        case .browser: return .browser(.back)
        case .keyboard: return .keyboard(KeyCombo())
        case .shell: return .shell(.shellScript, "", nil)
        case .launchApp: return .launchApp("")
        case .openURL: return .openURL("")
        case .openFile: return .openFile("")
        case .none: return .none
        }
    }
}

// MARK: - Main GestureAction enum

/// The single concept that represents "what happens when a gesture is triggered".
public enum GestureAction: Hashable, Codable, Identifiable {

    // Legacy system actions
    case missionControl
    case appExpose
    case launchpad
    case switchSpaceLeft
    case switchSpaceRight
    case middleClick

    // Actions with associated values
    case media(MediaAction)
    case browser(BrowserAction)
    case keyboard(KeyCombo)
    case shell(ShellCommandType, String, [String]?)
    case launchApp(String)
    case openURL(String)
    case openFile(String)

    /// A deferred pointer to a user-defined advanced action entry.
    /// Resolved at dispatch time by looking up the UUID in ArcConfig.shared.advancedActions.
    case advanced(id: UUID)

    /// "No action" — passes the event through.
    case none

    // MARK: - Category resolution

    /// Which ActionCategory this action belongs to.
    public var category: ActionCategory {
        switch self {
        case .missionControl, .appExpose, .launchpad, .switchSpaceLeft,
             .switchSpaceRight, .middleClick:
            return .system
        case .media: return .media
        case .browser: return .browser
        case .keyboard: return .keyboard
        case .shell: return .shell
        case .launchApp: return .launchApp
        case .openURL: return .openURL
        case .openFile: return .openFile
        case .advanced:
            return .none  // Advanced references are resolved, not edited directly
        case .none:
            return .none
        }
    }

    // MARK: Identity

    public var id: String {
        switch self {
        case .missionControl: return "missionControl"
        case .appExpose: return "appExpose"
        case .launchpad: return "launchpad"
        case .switchSpaceLeft: return "switchSpaceLeft"
        case .switchSpaceRight: return "switchSpaceRight"
        case .middleClick: return "middleClick"
        case .media(let a): return "media.\(a.rawValue)"
        case .browser(let a): return "browser.\(a.rawValue)"
        case .keyboard(let k): return "keyboard.\(k.id)"
        case .shell(let t, let s, _): return "shell.\(t.rawValue).\(s)"
        case .launchApp(let n): return "launchApp.\(n)"
        case .openURL(let u): return "openURL.\(u)"
        case .openFile(let f): return "openFile.\(f)"
        case .advanced(let uuid): return "advanced.\(uuid.uuidString)"
        case .none: return "none"
        }
    }

    // MARK: UI helpers

    public var displayName: String {
        switch self {
        case .missionControl: return "Mission Control"
        case .appExpose: return "App Exposé"
        case .launchpad:
            return FileManager.default.fileExists(atPath: "/System/Applications/Apps.app") ? "Apps" : "Launchpad"
        case .switchSpaceLeft: return "Switch Space Left"
        case .switchSpaceRight: return "Switch Space Right"
        case .middleClick: return "Middle Click"
        case .media(let a): return a.displayName
        case .browser(let a): return a.displayName
        case .keyboard(let k): return k.label.isEmpty ? "Key Combo" : k.label
        case .shell(let t, let cmd, _):
            return t == .shellScript ? "Shell: \(cmd)" : "Exec: \(cmd)"
        case .launchApp(let name): return name.isEmpty ? "Launch App" : "Launch App: \(name)"
        case .openURL(let url): return url.isEmpty ? "Open URL" : "Open URL: \(url)"
        case .openFile(let path): return path.isEmpty ? "Open File" : "Open File: \(path)"
        case .advanced: return "Advanced"
        case .none: return "None"
        }
    }

    public var iconName: String {
        switch self {
        case .missionControl: return "rectangle.3.group"
        case .appExpose: return "rectangle.grid.2x2"
        case .launchpad: return "square.grid.3x3.fill"
        case .switchSpaceLeft: return "arrow.left.to.line"
        case .switchSpaceRight: return "arrow.right.to.line"
        case .middleClick: return "cursorarrow.click.2"
        case .media: return "music.note"
        case .browser: return "safari.fill"
        case .keyboard: return "keyboard.fill"
        case .shell: return "terminal.fill"
        case .launchApp: return "app.fill"
        case .openURL: return "link"
        case .openFile: return "doc.fill"
        case .advanced: return "sparkles"
        case .none: return "minus.circle"
        }
    }

    /// Preset actions the UI can offer directly in a gesture picker.
    /// These are "leaf" actions — no `.advanced(id:)` references.
    public static var presets: [GestureAction] {
        [
            // System
            .missionControl,
            .appExpose,
            .launchpad,
            .switchSpaceLeft,
            .switchSpaceRight,
            .middleClick,
            // Media
            .media(.volumeUp),
            .media(.volumeDown),
            .media(.mute),
            .media(.playPause),
            .media(.nextTrack),
            .media(.previousTrack),
            // Browser
            .browser(.back),
            .browser(.forward),
            // Common keyboard shortcuts
            .keyboard(KeyCombo(modifierFlags: NSEvent.ModifierFlags.command.rawValue, keyCode: 0, label: "⌘A — Select All")),
            .keyboard(KeyCombo(modifierFlags: NSEvent.ModifierFlags.command.rawValue, keyCode: 8, label: "⌘C — Copy")),
            .keyboard(KeyCombo(modifierFlags: NSEvent.ModifierFlags.command.rawValue, keyCode: 9, label: "⌘V — Paste")),
            .keyboard(KeyCombo(modifierFlags: NSEvent.ModifierFlags.command.rawValue, keyCode: 4, label: "⌘H — Hide")),
            .keyboard(KeyCombo(modifierFlags: NSEvent.ModifierFlags.command.rawValue, keyCode: 36, label: "⌘Return — Maximize")),
            // None
            .none,
        ]
    }

    /// Generate a gesture action that references a specific advanced action by UUID.
    public static func gestureAction(forAdvanced id: UUID) -> GestureAction {
        .advanced(id: id)
    }

    // MARK: Legacy migration

    static func legacy(from raw: String) -> GestureAction? {
        switch raw {
        case "missionControl": return .missionControl
        case "appExpose": return .appExpose
        case "launchpad": return .launchpad
        case "switchSpaceLeft": return .switchSpaceLeft
        case "switchSpaceRight": return .switchSpaceRight
        case "middleClick": return .middleClick
        case "browserBack": return .browser(.back)
        case "browserForward": return .browser(.forward)
        case "volumeUp": return .media(.volumeUp)
        case "volumeDown": return .media(.volumeDown)
        case "mute": return .media(.mute)
        case "playPause": return .media(.playPause)
        case "nextTrack": return .media(.nextTrack)
        case "previousTrack": return .media(.previousTrack)
        case "none": return GestureAction.none
        default: return nil
        }
    }

    // MARK: Codable

    private enum CodingKeys: String, CodingKey {
        case kind, value, cmd, argv
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .none:
            try container.encode("none", forKey: .kind)
        case .missionControl:
            try container.encode("missionControl", forKey: .kind)
        case .appExpose:
            try container.encode("appExpose", forKey: .kind)
        case .launchpad:
            try container.encode("launchpad", forKey: .kind)
        case .switchSpaceLeft:
            try container.encode("switchSpaceLeft", forKey: .kind)
        case .switchSpaceRight:
            try container.encode("switchSpaceRight", forKey: .kind)
        case .middleClick:
            try container.encode("middleClick", forKey: .kind)
        case .media(let a):
            try container.encode("media", forKey: .kind)
            try container.encode(a.rawValue, forKey: .value)
        case .browser(let a):
            try container.encode("browser", forKey: .kind)
            try container.encode(a.rawValue, forKey: .value)
        case .keyboard(let k):
            try container.encode("keyboard", forKey: .kind)
            try container.encode(k, forKey: .value)
        case .shell(let t, let s, let args):
            try container.encode("shell", forKey: .kind)
            try container.encode(t.rawValue, forKey: .value)
            // Command + arguments as a proper JSON array: round-trips safely
            // even for arguments containing separators or empty strings.
            try container.encode([s] + (args ?? []), forKey: .argv)
        case .launchApp(let name):
            try container.encode("launchApp", forKey: .kind)
            try container.encode(name, forKey: .value)
        case .openURL(let url):
            try container.encode("openURL", forKey: .kind)
            try container.encode(url, forKey: .value)
        case .openFile(let path):
            try container.encode("openFile", forKey: .kind)
            try container.encode(path, forKey: .value)
        case .advanced(let uuid):
            try container.encode("advanced", forKey: .kind)
            try container.encode(uuid.uuidString, forKey: .value)
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(String.self, forKey: .kind)

        // Legacy migration: try rawValue string first
        if let legacy = GestureAction.legacy(from: kind) {
            self = legacy
            return
        }

        switch kind {
        case "none": self = .none
        case "missionControl": self = .missionControl
        case "appExpose": self = .appExpose
        case "launchpad": self = .launchpad
        case "switchSpaceLeft": self = .switchSpaceLeft
        case "switchSpaceRight": self = .switchSpaceRight
        case "middleClick": self = .middleClick
        case "media":
            let raw = try container.decode(String.self, forKey: .value)
            self = .media(MediaAction(rawValue: raw) ?? .volumeUp)
        case "browser":
            let raw = try container.decode(String.self, forKey: .value)
            self = .browser(BrowserAction(rawValue: raw) ?? .back)
        case "keyboard":
            let k = try container.decode(KeyCombo.self, forKey: .value)
            self = .keyboard(k)
        case "shell":
            let t = ShellCommandType(rawValue: try container.decode(String.self, forKey: .value)) ?? .shellScript
            if let argv = try? container.decode([String].self, forKey: .argv) {
                let cmd = argv.first ?? ""
                let args = Array(argv.dropFirst())
                self = .shell(t, cmd, args.isEmpty ? nil : args)
            } else if let legacy = try? container.decode(String.self, forKey: .cmd) {
                // Legacy format from earlier 0.2.0 development builds:
                // "<cmd>\u{001F}<args joined by \u{001E}>". components(separatedBy:)
                // preserves empty segments so no argument is silently lost.
                let parts = legacy.components(separatedBy: "\u{001F}").prefix(2)
                let cmd = parts.first ?? ""
                let args: [String] = parts.count > 1 ? parts[1].components(separatedBy: "\u{001E}") : []
                self = .shell(t, cmd, args.isEmpty ? nil : args)
            } else {
                self = .shell(t, "", nil)
            }
        case "launchApp":
            let name = try container.decode(String.self, forKey: .value)
            self = .launchApp(name)
        case "openURL":
            let url = try container.decode(String.self, forKey: .value)
            self = .openURL(url)
        case "openFile":
            let path = try container.decode(String.self, forKey: .value)
            self = .openFile(path)
        case "advanced":
            let uuidStr = try container.decode(String.self, forKey: .value)
            self = .advanced(id: UUID(uuidString: uuidStr) ?? UUID())
        default:
            self = GestureAction.legacy(from: kind) ?? .none
        }
    }
}