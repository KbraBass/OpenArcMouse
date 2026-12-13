import SwiftUI
import AppKit
import ArcCore
import ArcEngine
import ArcHID

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var monitorWindow: NSWindow?
    private var aboutWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var settingsWindowDelegate: SettingsWindowDelegate?
    private var monitorWindowDelegate: MonitorWindowDelegate?

    /// OpenArcMouse is a menu-bar-resident app: closing any window (Settings,
    /// Live Event Monitor, or a dismissed MenuBarExtra `.window`-style panel)
    /// must NEVER quit the app. Without this override, AppKit's default
    /// "terminate after last window closed" behavior silently kills it hours
    /// into a session whenever the last window happens to close — which looked
    /// like random "crashes after a couple hours" (clean NSApplication
    /// termination in the unified log, no crash report).
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Initialize device watcher, event tap, and hardware monitor
        _ = DeviceWatcher.shared
        _ = EventTapManager.shared
        ArcSeizedDeviceDriver.shared.start()

        // Native trackpad 3-/4-finger tap actions (observes the private
        // MultitouchSupport framework; inert when unavailable or disabled).
        TrackpadTapMonitor.shared.start()

        // Hide dock icon so it runs purely as a menu bar extra
        NSApp.setActivationPolicy(.accessory)

        #if DEBUG
        // Debug hook: OAM_AUTO_OPEN_SETTINGS=1 opens the settings window on launch.
        if ProcessInfo.processInfo.environment["OAM_AUTO_OPEN_SETTINGS"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                self?.showSettingsWindow()
            }
        }
        #endif

        // Sync Launch at Login with macOS Login Items when running as an app bundle.
        if #available(macOS 13.0, *), Bundle.main.bundleURL.pathExtension == "app" {
            let desired = ArcConfig.shared.launchAtLogin
            if AutoLaunchManager.isRegistered != desired {
                let ok = AutoLaunchManager.updateLaunchAtLogin(enabled: desired)
                if !ok && desired {
                    ArcConfig.shared.launchAtLogin = false
                }
            }
        }

        // Handle first-launch update prompt or automated launch check
        if !ArcConfig.shared.hasPromptedForUpdates {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                self?.promptForUpdatePreference()
            }
        } else if ArcConfig.shared.checkForUpdatesOnLaunch {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                UpdateChecker.shared.checkForUpdates(isUserInitiated: false)
            }
        }
    }

    private func promptForUpdatePreference() {
        let alert = NSAlert()
        alert.messageText = "Check for Updates Automatically?"
        alert.informativeText = "OpenArcMouse can automatically check for updates on launch to keep your driver and gestures up to date.\n\nYou can change this preference anytime in Settings."
        alert.addButton(withTitle: "Check Automatically")
        alert.addButton(withTitle: "Don't Check")
        alert.alertStyle = .informational

        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        let enableUpdates = (response == .alertFirstButtonReturn)

        ArcConfig.shared.checkForUpdatesOnLaunch = enableUpdates
        ArcConfig.shared.hasPromptedForUpdates = true

        if enableUpdates {
            UpdateChecker.shared.checkForUpdates(isUserInitiated: false)
        }
    }

    func showAboutWindow() {
        if let window = aboutWindow {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 480),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.center()
        window.title = "About OpenArcMouse"
        window.contentView = NSHostingView(rootView: AboutView())
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.aboutWindow = window
    }

    func showMonitorWindow() {
        // Diagnostics are collected only while this window is open; opening
        // it (fresh or previously closed) restarts collection with an empty
        // buffer.
        ArcEventMonitor.shared.startCollecting()
        if let window = monitorWindow {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 460),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.center()
        window.title = "OpenArcMouse - Live Event Monitor"
        window.contentView = NSHostingView(rootView: EventMonitorWindowView())
        window.isReleasedWhenClosed = false
        let delegate = MonitorWindowDelegate {
            ArcEventMonitor.shared.stopCollecting()
        }
        window.delegate = delegate
        monitorWindowDelegate = delegate
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.monitorWindow = window
    }

    /// Opens the preferences window, owned by us as a plain NSWindow so the
    /// resize behavior can exactly mirror System Settings: the width is
    /// locked (contentMin.width == contentMax.width) while the height stays
    /// freely resizable. SwiftUI's `Settings` scene re-applies its own
    /// window style after any NSWindow-level tweak, so it cannot express
    /// one-axis resize reliably.
    func showSettingsWindow() {
        if let window = settingsWindow {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 620),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "OpenArcMouse Settings"
        window.contentView = NSHostingView(rootView: SettingsWindowView())
        window.isReleasedWhenClosed = false
        // System-Settings-style resize policy: horizontally locked, vertically free.
        let delegate = SettingsWindowDelegate(fixedWidth: 760)
        window.delegate = delegate
        settingsWindowDelegate = delegate
        window.contentMinSize = NSSize(width: 760, height: 540)
        window.contentMaxSize = NSSize(width: 760, height: CGFloat.greatestFiniteMagnitude)
        window.collectionBehavior.insert(.fullScreenNone)
        window.standardWindowButton(.zoomButton)?.isEnabled = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow = window
    }
}

/// Stops diagnostic collection when the Live Event Monitor window is closed,
/// so an idle app does no logging work and retains no buffered events.
final class MonitorWindowDelegate: NSObject, NSWindowDelegate {
    private let onClose: () -> Void

    init(onClose: @escaping () -> Void) {
        self.onClose = onClose
    }

    func windowWillClose(_ notification: Notification) {
        onClose()
    }
}

/// Enforces the System-Settings-style one-axis resize policy on the
/// preferences window: the width is locked, the height stays free.
/// `contentMaxSize` alone does not constrain programmatic/AX resizes, but
/// the resize delegate hook does.
final class SettingsWindowDelegate: NSObject, NSWindowDelegate {
    private let fixedWidth: CGFloat

    init(fixedWidth: CGFloat) {
        self.fixedWidth = fixedWidth
    }

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        NSSize(width: fixedWidth, height: frameSize.height)
    }
}

@main
struct OpenArcMouseApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        MenuBarExtra("OpenArcMouse", systemImage: "computermouse.fill") {
            MenuBarContentView(openSettings: {
                appDelegate.showSettingsWindow()
            }, openMonitor: {
                appDelegate.showMonitorWindow()
            }, openAbout: {
                appDelegate.showAboutWindow()
            })
        }
        .menuBarExtraStyle(.window)
    }
}
