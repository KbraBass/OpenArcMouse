import SwiftUI
import ArcCore

/// Reusable picker over the preset GestureActions plus any configured advanced actions.
struct ActionPicker: View {
    @ObservedObject var config = ArcConfig.shared
    let title: String
    @Binding var selection: GestureAction

    var body: some View {
        Picker(title, selection: $selection) {
            // Preset actions (excluding .none and .advanced)
            ForEach(GestureAction.presets.filter { $0 != .none }) { action in
                Label(action.displayName, systemImage: action.iconName).tag(action)
            }

            // "None" at the bottom
            Label("None", systemImage: GestureAction.none.iconName).tag(GestureAction.none)

            // Separator
            Divider()

            // Configured advanced actions — listed as separate options
            // so the user can pick which advanced action a gesture should use
            ForEach(config.advancedActions) { entry in
                Label("Advanced \(entry.label): \(entry.action.displayName)",
                      systemImage: entry.action.iconName)
                    .tag(GestureAction.gestureAction(forAdvanced: entry.id))
            }
            // If no advanced actions are configured, show a non-selectable hint
            if config.advancedActions.isEmpty {
                Text("Add advanced actions below to configure them.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .disabled(true)
            }
        }
    }
}
