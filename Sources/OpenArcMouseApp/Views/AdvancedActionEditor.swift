import SwiftUI
import AppKit
import ArcCore

// MARK: - AdvancedActionRow

/// A row in the Advanced actions list showing a single `AdvancedActionEntry`.
public struct AdvancedActionRow: View {
    @ObservedObject var config = ArcConfig.shared
    let entry: AdvancedActionEntry
    @State private var editingLabel: String?

    public init(entry: AdvancedActionEntry) {
        self.entry = entry
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header row: label + action preview + remove
            HStack(spacing: 12) {
                // Label (editable on double-click)
                if let editing = editingLabel {
                    TextField("Label", text: Binding(
                        get: { editing },
                        set: { editingLabel = $0 }
                    ))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 120)
                        .onSubmit {
                            if !editing.isEmpty {
                                config.updateAdvancedActionLabel(id: entry.id, label: editing)
                            }
                            editingLabel = nil
                        }
                } else {
                    Text(entry.label)
                        .font(.headline)
                        .frame(width: 120, alignment: .leading)
                        .onTapGesture { editingLabel = entry.label }
                }

                Spacer()

                // Action preview — shows current action
                HStack(spacing: 4) {
                    Image(systemName: entry.action.iconName)
                    Text(entry.action.displayName)
                        .lineLimit(1)
                        .foregroundColor(entry.action == .none ? .secondary : .primary)
                }
                .font(.callout)

                // Remove button
                Button(action: {
                    config.removeAdvancedAction(id: entry.id)
                }) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .foregroundColor(.red)
            }

            // Full editor — bound directly to config
            AdvancedActionEditor(
                action: Binding(
                    get: { entry.action },
                    set: { newValue in
                        config.updateAdvancedAction(id: entry.id, action: newValue)
                    }
                )
            )
            .padding(8)
            .background(Color.secondary.opacity(0.08))
            .cornerRadius(8)
        }
        .padding(8)
        .background(Color.secondary.opacity(0.05))
        .cornerRadius(8)
    }
}

// MARK: - AdvancedActionEditor

/// Editor for configuring a `GestureAction` used in advanced actions.
/// Uses an `ActionCategory` picker so the user picks a *type* of action,
/// then configures its specific parameters in the sub-editor below.
public struct AdvancedActionEditor: View {
    @Binding var action: GestureAction

    public init(action: Binding<GestureAction>) {
        self._action = action
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            categoryPicker
            subEditor
        }
    }

    // MARK: - Category selection

    /// Derived binding: reads the category from the current action,
    /// and when set, switches the action to the new category's default.
    private var categoryBinding: Binding<ActionCategory> {
        Binding(
            get: { action.category },
            set: { newCategory in
                action = newCategory.defaultAction
            }
        )
    }

    private var categoryPicker: some View {
        Picker("Category:", selection: categoryBinding) {
            ForEach(ActionCategory.allCases) { category in
                Label(category.displayName, systemImage: category.iconName).tag(category)
            }
        }
        .pickerStyle(.menu)
    }

    // MARK: - Per-category sub-editors

    @ViewBuilder
    private var subEditor: some View {
        switch action.category {
        case .system:
            systemEditor
        case .media:
            mediaEditor
        case .browser:
            browserEditor
        case .keyboard:
            keyboardEditor
        case .shell:
            shellEditor
        case .launchApp:
            launchAppEditor
        case .openURL:
            openURLEditor
        case .openFile:
            openFileEditor
        case .none:
            noneEditor
        }
    }

    // MARK: - None

    private var noneEditor: some View {
        Text("No action — the gesture will pass through without doing anything.")
            .font(.callout)
            .foregroundColor(.secondary)
    }

    // MARK: - System actions

    private var systemEditor: some View {
        Picker("Action:", selection: $action) {
            ForEach([GestureAction.missionControl, .appExpose, .launchpad,
                     .switchSpaceLeft, .switchSpaceRight, .middleClick] as [GestureAction]) { a in
                Label(a.displayName, systemImage: a.iconName).tag(a)
            }
        }
        .pickerStyle(.menu)
    }

    // MARK: - Media actions

    private var mediaEditor: some View {
        Picker("Action:", selection: $action) {
            ForEach(MediaAction.allCases, id: \.self) { ma in
                Label(ma.displayName, systemImage: "music.note").tag(GestureAction.media(ma))
            }
        }
        .pickerStyle(.menu)
    }

    // MARK: - Browser actions

    private var browserEditor: some View {
        Picker("Action:", selection: $action) {
            ForEach([GestureAction.browser(.back), .browser(.forward)] as [GestureAction]) { a in
                Label(a.displayName, systemImage: a.iconName).tag(a)
            }
        }
        .pickerStyle(.menu)
    }

    // MARK: - Keyboard shortcut

    private var keyboardEditor: some View {
        // Extract current values as bindings
        let currentCombo: KeyCombo = {
            if case .keyboard(let k) = action { return k }
            return KeyCombo()
        }()

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Modifiers:")
                Spacer()
                Toggle("⌘", isOn: modifierBinding(.command))
                Toggle("⌥", isOn: modifierBinding(.option))
                Toggle("⌃", isOn: modifierBinding(.control))
                Toggle("⇧", isOn: modifierBinding(.shift))
            }
            .font(.callout)

            HStack {
                Text("Key Code:")
                Spacer()
                TextField("Code", text: keyCodeBinding)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 100)
                    .multilineTextAlignment(.trailing)
                Text(keyNameForCode(currentCombo.keyCode))
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .frame(width: 60, alignment: .leading)
            }

            HStack {
                Text("Label (optional):")
                Spacer()
                TextField("e.g. Copy", text: keyLabelBinding)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 140)
            }
            .font(.callout)

            if currentCombo.keyCode != 0 || !currentCombo.label.isEmpty {
                Text(displayedCombo(currentCombo))
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.top, 2)
            }

            Text("Common key codes: Return=36, Tab=48, Space=49, Delete=51, Esc=53, Arrows=123–126, A=0, S=1, D=2, F=3, H=4, G=5, Z=6, X=7, C=8, V=9")
                .font(.caption2)
                .foregroundColor(.secondary)
                .lineLimit(2)
        }
    }

    // Proper bindings that read/write through the action binding
    private var keyCodeBinding: Binding<String> {
        Binding(
            get: {
                if case .keyboard(let k) = action { return String(k.keyCode) }
                return "0"
            },
            set: {
                if case .keyboard(var k) = action {
                    k.keyCode = CGKeyCode(Int($0) ?? 0)
                    action = .keyboard(k)
                }
            }
        )
    }

    private var keyLabelBinding: Binding<String> {
        Binding(
            get: {
                if case .keyboard(let k) = action { return k.label }
                return ""
            },
            set: {
                if case .keyboard(var k) = action {
                    k.label = $0
                    action = .keyboard(k)
                }
            }
        )
    }

    private func displayedCombo(_ k: KeyCombo) -> String {
        var parts: [String] = []
        let flags = NSEvent.ModifierFlags(rawValue: k.modifierFlags)
        if flags.contains(.command) { parts.append("⌘") }
        if flags.contains(.option) { parts.append("⌥") }
        if flags.contains(.control) { parts.append("⌃") }
        if flags.contains(.shift) { parts.append("⇧") }
        if !parts.isEmpty { parts.append("") }
        parts.append(keyNameForCode(k.keyCode))
        return parts.joined(separator: " ")
    }

    private func keyNameForCode(_ code: CGKeyCode) -> String {
        switch code {
        case 0: return "A"
        case 1: return "S"
        case 2: return "D"
        case 3: return "F"
        case 4: return "H"
        case 5: return "G"
        case 6: return "Z"
        case 7: return "X"
        case 8: return "C"
        case 9: return "V"
        case 11: return "B"
        case 12: return "Q"
        case 13: return "W"
        case 14: return "E"
        case 15: return "R"
        case 16: return "Y"
        case 17: return "T"
        case 18: return "1"
        case 19: return "2"
        case 20: return "3"
        case 21: return "4"
        case 22: return "6"
        case 23: return "5"
        case 24: return "="
        case 25: return "9"
        case 26: return "7"
        case 27: return "-"
        case 28: return "8"
        case 29: return "0"
        case 30: return "]"
        case 31: return "O"
        case 32: return "U"
        case 33: return "["
        case 34: return "I"
        case 35: return "P"
        case 36: return "Return"
        case 37: return "L"
        case 38: return "J"
        case 39: return "\\"
        case 40: return "K"
        case 41: return ";"
        case 42: return "'"
        case 43: return ","
        case 44: return "/"
        case 45: return "N"
        case 46: return "M"
        case 47: return "."
        case 48: return "Tab"
        case 49: return "Space"
        case 50: return "`"
        case 51: return "Delete"
        case 53: return "Escape"
        case 55: return "Cmd"
        case 56: return "Option"
        case 57: return "Shift"
        case 58: return "Caps Lock"
        case 59: return "Ctrl"
        case 60: return "Fn"
        case 62: return "Ctrl (right)"
        case 63: return "Shift (right)"
        case 64: return "Option (right)"
        case 65: return "Alt (right)"
        case 67: return "Num"
        case 69: return "Help"
        case 96: return "F5"
        case 97: return "F6"
        case 98: return "F7"
        case 99: return "F3"
        case 100: return "F8"
        case 101: return "F9"
        case 103: return "F11"
        case 109: return "F10"
        case 111: return "F12"
        case 117: return "Fwd Delete"
        case 118: return "F4"
        case 120: return "F2"
        case 122: return "F1"
        case 123: return "Left"
        case 124: return "Right"
        case 125: return "Down"
        case 126: return "Up"
        default: return "\(code)"
        }
    }

    private func modifierBinding(_ flag: NSEvent.ModifierFlags) -> Binding<Bool> {
        Binding(
            get: {
                guard case .keyboard(let k) = action else { return false }
                return NSEvent.ModifierFlags(rawValue: k.modifierFlags).contains(flag)
            },
            set: { on in
                guard case .keyboard(var k) = action else { return }
                var flags = NSEvent.ModifierFlags(rawValue: k.modifierFlags)
                if on { flags.insert(flag) } else { flags.remove(flag) }
                k.modifierFlags = flags.rawValue
                action = .keyboard(k)
            }
        )
    }

    // MARK: - Shell command

    private var shellEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Type:", selection: shellTypeBinding) {
                Text("Shell Command").tag(ShellCommandType.shellScript)
                Text("Executable + Args").tag(ShellCommandType.executableWithArgs)
            }
            .pickerStyle(.segmented)

            if case .shell(let t, _, _) = action {
                switch t {
                case .shellScript:
                    VStack(alignment: .leading, spacing: 4) {
                        TextField("echo hello", text: shellCommandBinding)
                            .textFieldStyle(.roundedBorder)
                        Text("Runs the text as a `bash -c` command in the background.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                case .executableWithArgs:
                    VStack(alignment: .leading, spacing: 4) {
                        TextField("/usr/bin/true", text: shellPathBinding)
                            .textFieldStyle(.roundedBorder)
                        TextField("arguments (space separated)", text: shellArgsBinding)
                            .textFieldStyle(.roundedBorder)
                        Text("Executes the binary directly with the specified arguments.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
    }

    private var shellTypeBinding: Binding<ShellCommandType> {
        Binding(
            get: {
                if case .shell(let t, _, _) = action { return t }
                return .shellScript
            },
            set: { newType in
                let cmd = shellCommandValue()
                let args = shellArgsValue()
                action = .shell(newType, cmd, args)
            }
        )
    }

    private var shellCommandBinding: Binding<String> {
        Binding(
            get: { shellCommandValue() },
            set: { action = .shell(.shellScript, $0, nil) }
        )
    }

    private var shellPathBinding: Binding<String> {
        Binding(
            get: { shellCommandValue() },
            set: {
                let args = shellArgsValue() ?? []
                action = .shell(.executableWithArgs, $0, args)
            }
        )
    }

    private var shellArgsBinding: Binding<String> {
        Binding(
            get: { shellArgsValue()?.joined(separator: " ") ?? "" },
            set: {
                let path = shellCommandValue()
                let args = $0.split(separator: " ").map(String.init)
                action = .shell(.executableWithArgs, path, args.isEmpty ? nil : args)
            }
        )
    }

    private func shellCommandValue() -> String {
        if case .shell(_, let cmd, _) = action { return cmd }
        return ""
    }

    private func shellArgsValue() -> [String]? {
        if case .shell(_, _, let args) = action { return args }
        return nil
    }

    // MARK: - Launch App

    private var launchAppEditor: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField("Application name or bundle ID", text: Binding(
                get: {
                    if case .launchApp(let name) = action { return name }
                    return ""
                },
                set: { action = .launchApp($0) }
            ))
            .textFieldStyle(.roundedBorder)
            Text("Enter the app name (e.g. \"Safari\") or bundle ID (e.g. \"com.apple.Safari\").")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    // MARK: - Open URL

    private var openURLEditor: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField("https://example.com", text: Binding(
                get: {
                    if case .openURL(let url) = action { return url }
                    return ""
                },
                set: { action = .openURL($0) }
            ))
            .textFieldStyle(.roundedBorder)
            Text("Opens the URL in the default browser.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    // MARK: - Open File

    private var openFileEditor: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField("/path/to/file", text: Binding(
                get: {
                    if case .openFile(let path) = action { return path }
                    return ""
                },
                set: { action = .openFile($0) }
            ))
            .textFieldStyle(.roundedBorder)
            Text("Opens the file or folder at the given path.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }
}
