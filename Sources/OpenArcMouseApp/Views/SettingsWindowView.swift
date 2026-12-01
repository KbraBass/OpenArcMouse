import SwiftUI
import ArcCore
import ArcEngine
import ArcHID

public struct SettingsWindowView: View {
    @ObservedObject var config = ArcConfig.shared
    @ObservedObject var driver = ArcSeizedDeviceDriver.shared
    @ObservedObject var watcher = DeviceWatcher.shared
    @State private var launchAtLoginFailed: Bool = false

    /// The Arc Mouse is considered connected when the raw driver has seized it,
    /// or when the sender-ID watcher sees it (covers the case where the
    /// user disabled Input Monitoring).
    private var isMouseConnected: Bool {
        driver.isSeized || watcher.isConnected
    }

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
                Text("Hold Button 2 (Secondary / Right-Click) down with one finger, then swipe along the capacitive touch strip with another finger (e.g., hold Button 2 with your middle finger and swipe the strip with your index finger). Holding the capacitive surface button (Button 3) instead of Button 2 works the same way. Performing both actions with a single finger does not glide smoothly.")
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
                Toggle("Button 1 + Touch Strip Gestures", isOn: $config.button1StripEnabled)

                if config.button1StripEnabled {
                    Text("Hold the primary (left) button and swipe the capacitive strip — the same chord as the Button-2 family above, but with the left button. A plain left click is unaffected; scrolling passes through until a swipe is recognized. Note that the left click itself still registers where the cursor is when you press.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    actionPicker("Swipe Left:", selection: $config.button1StripLeftAction)
                    actionPicker("Swipe Right:", selection: $config.button1StripRightAction)
                    actionPicker("Swipe Up:", selection: $config.button1StripUpAction)
                    actionPicker("Swipe Down:", selection: $config.button1StripDownAction)
                }
            } header: {
                Text("Button 1 + Touch Strip")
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
            // If no advanced actions are configured, show a non-selectable hint
            if config.advancedActions.isEmpty {
                Text("Add advanced actions below to configure them.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    private var generalTab: some View {
        Form {
            Section {
                HStack {
                    Circle()
                        .fill(isMouseConnected ? Color.green : Color.gray)
                        .frame(width: 10, height: 10)
                    Text(isMouseConnected ? (driver.deviceName.isEmpty ? "Microsoft Arc Mouse" : driver.deviceName) : "Disconnected")
                        .font(.headline)
                }

                HStack {
                    Text("Driver Engine:")
                    Spacer()
                    if driver.isSeized {
                        Label("Full monitoring (raw + session)", systemImage: "checkmark.shield.fill")
                            .foregroundColor(.green)
                    } else if isMouseConnected {
                        Label("Session monitoring only (Input Monitoring off)", systemImage: "checkmark.shield")
                            .foregroundColor(.blue)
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
                    .onChange(of: config.launchAtLogin) { newValue in
                        launchAtLoginFailed = false
                        if #available(macOS 13.0, *) {
                            let ok = AutoLaunchManager.updateLaunchAtLogin(enabled: newValue)
                            launchAtLoginFailed = !ok
                            if !ok {
                                // Revert the toggle so the UI matches reality.
                                config.launchAtLogin = !newValue
                            }
                        }
                    }

                if launchAtLoginFailed {
                    Label("Could not register the login item. Quit OpenArcMouse, ensure it lives in /Applications, then try again.", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundColor(.orange)
                }

                Toggle("Enable 3-Finger Gestures (Input Monitoring)", isOn: $config.inputMonitoringEnabled)
                    .onChange(of: config.inputMonitoringEnabled) { _ in
                        ArcSeizedDeviceDriver.shared.syncWithConfig()
                    }

                Text(config.inputMonitoringEnabled
                     ? "Uses the Input Monitoring permission for the 3-finger gestures and the raw hardware events in the Live Event Monitor."
                     : "Input Monitoring is OFF: the app will not ask for that permission. 3-finger gestures and raw hardware diagnostics are disabled. Natural scrolling and all Button-2 gestures keep working (they only need Accessibility).")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if !config.inputMonitoringEnabled && !driver.hasInputMonitoringPermission {
                    // nothing to show — the feature is off
                } else if config.inputMonitoringEnabled && !driver.hasInputMonitoringPermission {
                    Button(action: {
                        ArcSeizedDeviceDriver.shared.requestInputMonitoringPermission()
                    }) {
                        Label("Grant Input Monitoring...", systemImage: "exclamationmark.triangle.fill")
                            .foregroundColor(.orange)
                    }
                    .buttonStyle(.borderless)
                }

                Divider()

                Toggle("Switch Spaces via System Events", isOn: $config.systemEventsSpaceSwitch)

                Text(config.systemEventsSpaceSwitch
                     ? "Space switching uses the System Events scripting helper, which works reliably on recent macOS. On first use, macOS may ask permission for OpenArcMouse to control System Events (Apple Events). If the space doesn't change, grant the permission below."
                     : "Uses synthetic Ctrl+Arrow key events instead of System Events. On recent macOS these are frequently ignored, so space switching may not work — the System Events method is recommended.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button(action: {
                    SpaceSwitcher.promptForAppleEventsPermission()
                }) {
                    Label("Ask for the System Events Permission...", systemImage: "checkmark.shield")
                        .foregroundColor(.orange)
                }
                .buttonStyle(.borderless)
                .help("Runs a harmless System Events query, which makes macOS show the Apple Events permission dialog if it hasn't been granted yet.")
            } header: {
                Text("System Startup & Permissions")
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
