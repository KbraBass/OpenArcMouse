import SwiftUI
import ArcCore
import ArcEngine
import ArcHID

public struct MenuBarContentView: View {
    @ObservedObject var config = ArcConfig.shared
    @ObservedObject var driver = ArcSeizedDeviceDriver.shared
    @ObservedObject var watcher = DeviceWatcher.shared
    @ObservedObject var tapManager = EventTapManager.shared

    var openSettings: () -> Void
    var openMonitor: () -> Void
    var openAbout: () -> Void

    /// The Arc Mouse counts as connected when the raw driver has seized it,
    /// or when the sender-ID watcher sees it (covers the case where the user
    /// disabled Input Monitoring in Settings).
    private var isMouseConnected: Bool {
        driver.isSeized || watcher.isConnected
    }

    public init(openSettings: @escaping () -> Void, openMonitor: @escaping () -> Void, openAbout: @escaping () -> Void) {
        self.openSettings = openSettings
        self.openMonitor = openMonitor
        self.openAbout = openAbout
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Status Header
            HStack {
                Circle()
                    .fill(isMouseConnected ? Color.green : Color.gray)
                    .frame(width: 8, height: 8)
                Text(isMouseConnected ? (driver.deviceName.isEmpty ? "Microsoft Arc Mouse" : driver.deviceName) : "Arc Mouse Disconnected")
                    .font(.subheadline)
                    .bold()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)

            Divider()

            // Natural Scrolling (Arc Mouse Only)
            Toggle("Natural Scrolling (Arc Only)", isOn: $config.naturalScroll)
                .padding(.horizontal, 10)
                .help("Inverts scroll direction strictly on the Arc Mouse. Does not affect trackpads or other mice.")

            Divider()

            // Gestures
            VStack(alignment: .leading, spacing: 2) {
                Text("Gestures (Button 2 + Swipe)")
                    .font(.caption)
                    .bold()
                Text("Hold Button 2 with one finger, swipe strip with another")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 10)

            Toggle("Side Swipe → Desktops", isOn: $config.horizontalFlickEnabled)
                .padding(.horizontal, 10)

            Toggle("Swipe Up → Mission Control", isOn: $config.swipeUpEnabled)
                .padding(.horizontal, 10)

            Toggle("Swipe Down → Apps", isOn: $config.swipeDownEnabled)
                .padding(.horizontal, 10)

            Divider()

            HStack {
                Text("3-Finger Double-Click:")
                    .font(.subheadline)
                Spacer()
                Text(config.threeFingerDoubleTapAction.displayName)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 10)

            Divider()

            Button(action: openMonitor) {
                Label("Live Event Monitor...", systemImage: "waveform.path.ecg")
            }
            .padding(.horizontal, 10)

            if !tapManager.hasAccessibilityPermission {
                Button(action: {
                    tapManager.requestPermission()
                }) {
                    Label("Grant Accessibility...", systemImage: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                }
                .padding(.horizontal, 10)
            }

            if config.inputMonitoringEnabled && !driver.hasInputMonitoringPermission {
                Button(action: {
                    driver.requestInputMonitoringPermission()
                }) {
                    Label("Grant Input Monitoring...", systemImage: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                }
                .padding(.horizontal, 10)
            }

            Button(action: openSettings) {
                Label("Settings...", systemImage: "slider.horizontal.3")
            }
            .padding(.horizontal, 10)

            Button(action: openAbout) {
                Label("About OpenArcMouse...", systemImage: "info.circle")
            }
            .padding(.horizontal, 10)

            Divider()

            Toggle("Check for Updates on Launch", isOn: $config.checkForUpdatesOnLaunch)
                .padding(.horizontal, 10)

            Button(action: {
                UpdateChecker.shared.checkForUpdates(isUserInitiated: true)
            }) {
                Label("Check for Updates...", systemImage: "arrow.triangle.2.circlepath")
            }
            .padding(.horizontal, 10)

            Divider()

            Button("Quit OpenArcMouse") {
                NSApplication.shared.terminate(nil)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 4)
        }
        .frame(width: 270)
        .padding(.vertical, 6)
    }
}
