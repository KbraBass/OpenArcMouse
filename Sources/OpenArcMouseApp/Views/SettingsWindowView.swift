import SwiftUI
import ArcCore
import ArcEngine
import ArcHID

public struct SettingsWindowView: View {
    @ObservedObject var config = ArcConfig.shared
    @ObservedObject var driver = ArcSeizedDeviceDriver.shared

    public init() {}

    public var body: some View {
        TabView {
            scrollingTab
                .tabItem {
                    Label("Scrolling", systemImage: "arrow.up.and.down")
                }

            gesturesTab
                .tabItem {
                    Label("Gestures", systemImage: "hand.tap")
                }

            generalTab
                .tabItem {
                    Label("General", systemImage: "gearshape")
                }

            AboutView()
                .tabItem {
                    Label("About", systemImage: "info.circle")
                }
        }
        .frame(minWidth: 560, minHeight: 500)
        .padding(16)
    }

    private var scrollingTab: some View {
        Form {
            Section {
                Toggle("Natural Scrolling Direction (Arc Mouse Only)", isOn: $config.naturalScroll)
                Text("Inverts scroll direction strictly for the Arc Mouse. Does NOT affect your MacBook trackpad or other connected mice. Uses macOS native display pipeline for maximum smoothness.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                Text("Arc Mouse Scrolling")
                    .font(.headline)
            }
        }
        .formStyle(.grouped)
    }

    private var gesturesTab: some View {
        Form {
            Section {
                Text("Hold Button 2 (Secondary / Right-Click) down with one finger, then swipe along the capacitive touch strip with another finger (e.g., hold Button 2 with your middle finger and swipe the strip with your index finger). Performing both actions with a single finger does not glide smoothly.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Toggle("Side Swipe (Switch Desktops / Spaces)", isOn: $config.horizontalFlickEnabled)

                if config.horizontalFlickEnabled {
                    actionPicker("Swipe Left:", selection: $config.flickLeftAction)
                    actionPicker("Swipe Right:", selection: $config.flickRightAction)
                }

                Toggle("Swipe Up (Mission Control)", isOn: $config.swipeUpEnabled)

                if config.swipeUpEnabled {
                    actionPicker("Swipe Up Action:", selection: $config.swipeUpAction)
                }

                Toggle("Swipe Down (Apps / App Drawer)", isOn: $config.swipeDownEnabled)

                if config.swipeDownEnabled {
                    actionPicker("Swipe Down Action:", selection: $config.swipeDownAction)
                }
            } header: {
                Text("Button-2 + Touch Strip Gestures")
                    .font(.headline)
            }

            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Cooldown Duration:")
                        Spacer()
                        TextField("ms", value: $config.gestureCooldownMs, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 75)
                            .multilineTextAlignment(.trailing)
                        Text("ms")
                            .foregroundColor(.secondary)
                    }

                    Slider(value: $config.gestureCooldownMs, in: 200...2000, step: 50) {
                        Text("Cooldown")
                    } minimumValueLabel: {
                        Text("200ms").font(.caption).foregroundColor(.secondary)
                    } maximumValueLabel: {
                        Text("2000ms").font(.caption).foregroundColor(.secondary)
                    }

                    Text("Filters out residual momentum scroll ticks from the capacitive touch strip so actions like Mission Control don't repeatedly open and close.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } header: {
                Text("Gesture Momentum & Cooldown Filter")
                    .font(.headline)
            }

            Section {
                actionPicker("3-Finger Double-Click:", selection: $config.threeFingerDoubleTapAction)

                Text("Single click acts as standard native Middle-Click (Button 3). Double-clicking within 380ms triggers the selected action.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                Text("Three-Finger Gestures (Surface Tap / Click)")
                    .font(.headline)
            }

            Section {
                Toggle("Button 1 + Scroll", isOn: $config.button1ScrollEnabled)
                if config.button1ScrollEnabled {
                    actionPicker("Action:", selection: $config.button1ScrollAction)
                }
                Text("Hold the primary (left) button and scroll. Normal scrolling works as expected until the swipe threshold is reached, then triggers the chosen action.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                Text("Button 1 + Scroll")
                    .font(.headline)
            }

            Section {
                Toggle("Button 3 + Scroll", isOn: $config.button3ScrollEnabled)
                if config.button3ScrollEnabled {
                    actionPicker("Action:", selection: $config.button3ScrollAction)
                }
                Text("Hold the capacitive surface button (Button 3) and scroll to trigger an action. Requires the Arc Mouse to be connected.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                Text("Button 3 + Scroll")
                    .font(.headline)
            }

            Section {
                VStack(alignment: .leading, spacing: 8) {
                    // List of advanced actions
                    ForEach(config.advancedActions) { entry in
                        AdvancedActionRow(entry: entry)
                    }

                    // Add button
                    Button(action: { config.addAdvancedAction() }) {
                        Label("Add Advanced Action", systemImage: "plus.circle.fill")
                            .font(.callout)
                    }
                    .buttonStyle(.borderless)
                    .foregroundColor(.blue)
                }

                Text("Tap any action preview button to expand the editor. Configure keyboard shortcuts, shell commands, app launching, URLs, files, and more. Then select the desired 'Advanced N: Action' from any gesture dropdown above.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                Text("Advanced")
                    .font(.headline)
            }
        }
        .formStyle(.grouped)
    }

    /// A reusable picker over the preset `GestureAction`s plus any configured
    /// advanced actions.  Each advanced entry is listed as
    /// "Advanced <N>: <action name>" so the user can see which action it points to.
    private func actionPicker(_ title: String, selection: Binding<GestureAction>) -> some View {
        Picker(title, selection: selection) {
            // Preset actions (excluding .none and .advanced)
            ForEach(GestureAction.presets.filter { $0 != .none }) { action in
                Label(action.displayName, systemImage: action.iconName).tag(action)
            }

            // "None" at the bottom
            Label("None", systemImage: GestureAction.none.iconName).tag(GestureAction.none)

            // Spacer
            Text("").frame(height: 4)

            // Configured advanced actions — listed as separate options
            // so the user can pick which advanced action a gesture should use
            ForEach(config.advancedActions) { entry in
                Label("Advanced \(entry.label): \(entry.action.displayName)",
                      systemImage: entry.action.iconName)
                    .tag(GestureAction.gestureAction(forAdvanced: entry.id))
            }
            // If no advanced actions are configured, show a hint
            if config.advancedActions.isEmpty {
                Text("Add advanced actions below to configure them.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .tag(GestureAction.none)
            }
        }
    }

    private var generalTab: some View {
        Form {
            Section {
                HStack {
                    Circle()
                        .fill(driver.isSeized ? Color.green : Color.gray)
                        .frame(width: 10, height: 10)
                    Text(driver.isSeized ? (driver.deviceName.isEmpty ? "Microsoft Arc Mouse" : driver.deviceName) : "Disconnected")
                        .font(.headline)
                }

                HStack {
                    Text("Driver Engine:")
                    Spacer()
                    if driver.isSeized {
                        Label("Arc Mouse Connected & Monitored", systemImage: "checkmark.shield.fill")
                            .foregroundColor(.green)
                    } else {
                        Label("Waiting for Arc Mouse connection...", systemImage: "hourglass")
                            .foregroundColor(.secondary)
                    }
                }
            } header: {
                Text("Device Status")
                    .font(.headline)
            }

            Section {
                Toggle("Launch OpenArcMouse at Login", isOn: $config.launchAtLogin)
            } header: {
                Text("System Startup")
                    .font(.headline)
            }

            Section {
                Toggle("Check for Updates on Launch", isOn: $config.checkForUpdatesOnLaunch)
                Text("Automatically checks GitHub Releases for new versions of OpenArcMouse when the app starts.")
                    .font(.caption)
                    .foregroundColor(.secondary)

                Button(action: {
                    UpdateChecker.shared.checkForUpdates(isUserInitiated: true)
                }) {
                    Label("Check for Updates Now...", systemImage: "arrow.triangle.2.circlepath")
                }
            } header: {
                Text("Updates")
                    .font(.headline)
            }
        }
        .formStyle(.grouped)
    }
}
