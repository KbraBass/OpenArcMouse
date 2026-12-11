import SwiftUI
import ArcCore
import ArcEngine
import ArcHID

/// Panes shown in the System-Settings-style sidebar navigation.
public enum SettingsPane: String, CaseIterable, Identifiable, Hashable {
    case scrolling
    case gestures
    case trackpad
    case otherDevices
    case general
    case about

    public var id: String { rawValue }

    var title: String {
        switch self {
        case .scrolling: return "Scrolling"
        case .gestures: return "Gestures"
        case .trackpad: return "Trackpad"
        case .otherDevices: return "Other Devices"
        case .general: return "General"
        case .about: return "About"
        }
    }

    var systemImage: String {
        switch self {
        case .scrolling: return "arrow.up.and.down"
        case .gestures: return "hand.tap"
        case .trackpad: return "hand.tap.fill"
        case .otherDevices: return "computermouse"
        case .general: return "gearshape"
        case .about: return "info.circle"
        }
    }

    var subtitle: String {
        switch self {
        case .scrolling: return "Control the natural scrolling direction of the Arc Mouse touch strip."
        case .gestures: return "Map button chords and capacitive-strip swipes to system actions."
        case .trackpad: return "Map native trackpad multi-finger taps and force presses to actions."
        case .otherDevices: return "Bind additional connected mice to the engine (beta)."
        case .general: return "Device status, startup, permissions, and updates."
        case .about: return "About OpenArcMouse."
        }
    }
}

public struct SettingsWindowView: View {
    @ObservedObject var config = ArcConfig.shared
    @ObservedObject var driver = ArcSeizedDeviceDriver.shared
    @ObservedObject var watcher = DeviceWatcher.shared
    @State private var launchAtLoginFailed: Bool = false
    @State private var isRevertingLaunchAtLogin: Bool = false
    @State private var selectedPane: SettingsPane = .scrolling

    /// The Arc Mouse is considered connected when the raw driver has seized it,
    /// or when the sender-ID watcher sees it (covers the case where the
    /// user disabled Input Monitoring).
    private var isMouseConnected: Bool {
        driver.isSeized || watcher.isConnected
    }

    public init() {}

    public var body: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            // Sidebar — System-Settings-style vertical tab navigation. The split
            // view provides the native sidebar material, row insets, and thin
            // overlay scrollers for free.
            List(selection: $selectedPane) {
                ForEach(SettingsPane.allCases) { pane in
                    Label(pane.title, systemImage: pane.systemImage)
                        .tag(pane)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 230)
            .hideSidebarToggleIfAvailable()
        } detail: {
            detailPane
        }
        .frame(minWidth: 760, minHeight: 540)
    }

    @ViewBuilder
    private var detailPane: some View {
        switch selectedPane {
        case .about:
            HStack {
                Spacer()
                AboutView()
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .scrolling, .gestures, .trackpad, .otherDevices, .general:
            VStack(alignment: .leading, spacing: 0) {
                paneHeader(selectedPane)
                detailContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 4)
            }
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch selectedPane {
        case .scrolling: scrollingTab
        case .gestures: gesturesTab
        case .trackpad: trackpadTab
        case .otherDevices: CustomDevicesView()
        case .general: generalTab
        case .about: EmptyView()
        }
    }

    /// Centered icon + title + description header inside a rounded card,
    /// mirroring the System Settings pane header.
    private func paneHeader(_ pane: SettingsPane) -> some View {
        VStack(spacing: 6) {
            Image(systemName: pane.systemImage)
                .font(.system(size: 34, weight: .regular))
                .foregroundStyle(.secondary)
                .frame(height: 40)
            Text(pane.title)
                .font(.title)
                .fontWeight(.semibold)
            Text(pane.subtitle)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55))
        )
        .padding(.horizontal, 20)
        .padding(.top, 16)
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
                // NOTE: grouped-form section cards slice the top line of an unpadded
                // bare Text first row; keep this section control-first (or pad
                // text-first sections explicitly).
                Toggle("Side Swipe (Switch Desktops / Spaces)", isOn: $config.horizontalFlickEnabled)

                Text("Hold Button 2 (Secondary / Right-Click) down with one finger, then swipe along the capacitive touch strip with another finger (e.g., hold Button 2 with your middle finger and swipe the strip with your index finger). Holding the capacitive surface button (Button 3) instead of Button 2 works the same way. Performing both actions with a single finger does not glide smoothly.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if config.horizontalFlickEnabled {
                    ActionPicker(title: "Swipe Left:", selection: $config.flickLeftAction)
                    ActionPicker(title: "Swipe Right:", selection: $config.flickRightAction)
                }

                Toggle("Swipe Up (Mission Control)", isOn: $config.swipeUpEnabled)

                if config.swipeUpEnabled {
                    ActionPicker(title: "Swipe Up Action:", selection: $config.swipeUpAction)
                }

                Toggle("Swipe Down (Apps / App Drawer)", isOn: $config.swipeDownEnabled)

                if config.swipeDownEnabled {
                    ActionPicker(title: "Swipe Down Action:", selection: $config.swipeDownAction)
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
                ActionPicker(title: "3-Finger Double-Click:", selection: $config.threeFingerDoubleTapAction)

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

                    ActionPicker(title: "Swipe Left:", selection: $config.button1StripLeftAction)
                    ActionPicker(title: "Swipe Right:", selection: $config.button1StripRightAction)
                    ActionPicker(title: "Swipe Up:", selection: $config.button1StripUpAction)
                    ActionPicker(title: "Swipe Down:", selection: $config.button1StripDownAction)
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

    @ObservedObject private var trackpadMonitor = TrackpadTapMonitor.shared

    private var trackpadTab: some View {
        Form {
            Section {
                // NOTE: grouped-form section cards slice the top line of an unpadded
                // bare Text first row; keep this section control-first.
                Toggle("Enable 3-/4-Finger Tap Actions", isOn: $config.trackpadGesturesEnabled)
                    .onChange(of: config.trackpadGesturesEnabled) { _ in
                        TrackpadTapMonitor.shared.syncWithConfig()
                    }

                if !TrackpadTapMonitor.isFrameworkAvailable {
                    Label("The private MultitouchSupport framework is unavailable on this system — trackpad tap actions are disabled. This can happen if Apple removes or renames it in a future macOS version.", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundColor(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                } else if config.trackpadGesturesEnabled {
                    HStack {
                        Circle()
                            .fill(trackpadMonitor.isMonitoring ? Color.green : Color.gray)
                            .frame(width: 10, height: 10)
                        Text(trackpadMonitor.deviceCount > 0
                             ? "Monitoring — \(trackpadMonitor.deviceCount) trackpad device(s) observed"
                             : "Monitoring — no trackpad detected yet")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                if config.trackpadGesturesEnabled && TrackpadTapMonitor.isFrameworkAvailable {
                    ActionPicker(title: "3-Finger Tap:", selection: $config.trackpadThreeFingerTapAction)
                    ActionPicker(title: "3-Finger Double-Tap:", selection: $config.trackpadThreeFingerDoubleTapAction)
                    ActionPicker(title: "4-Finger Tap:", selection: $config.trackpadFourFingerTapAction)
                    ActionPicker(title: "4-Finger Double-Tap:", selection: $config.trackpadFourFingerDoubleTapAction)

                    ActionPicker(title: "Force Touch, 2 Fingers:", selection: $config.trackpadForceTwoFingerAction)
                    ActionPicker(title: "Force Touch, 3 Fingers:", selection: $config.trackpadForceThreeFingerAction)
                    ActionPicker(title: "Force Touch, 4 Fingers:", selection: $config.trackpadForceFourFingerAction)

                    Text("Works with any connected Apple trackpad (built-in and Magic Trackpad). OpenArcMouse only observes the raw contact stream — it never intercepts, modifies, or suppresses trackpad events, so scrolling, clicking, and macOS's own trackpad gestures keep working exactly as before.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Text("A double-tap fires the single-tap action on each tap, then the double-tap action on the second — set the single action to None for double-only behavior (same convention as mouse double-clicks). A tap means the fingers leave the surface quickly with little travel; slow holds and swipes are ignored. If macOS's own 3-finger tap gesture is enabled in System Settings, both will fire — disable the system one if you only want the OpenArcMouse action.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Text("Force Touch actions fire when you press down hard with exactly that many fingers (2, 3, or 4) — the trigger is edge-based, so one press fires once, and a force press never also fires the matching tap action. Detection reads the trackpad's raw pressure signal; if it feels too sensitive or not sensitive enough for your press style, the threshold is a small tunable constant.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } header: {
                Text("Native Trackpad — 3 & 4 Fingers")
                    .font(.headline)
            }
        }
        .formStyle(.grouped)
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
                        if isRevertingLaunchAtLogin {
                            isRevertingLaunchAtLogin = false
                            return
                        }
                        launchAtLoginFailed = false
                        if #available(macOS 13.0, *) {
                            let ok = AutoLaunchManager.updateLaunchAtLogin(enabled: newValue)
                            if !ok {
                                launchAtLoginFailed = true
                                isRevertingLaunchAtLogin = true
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

private extension View {
    @ViewBuilder
    func hideSidebarToggleIfAvailable() -> some View {
        if #available(macOS 14.0, *) {
            self.toolbar(removing: .sidebarToggle)
        } else {
            self
        }
    }
}
