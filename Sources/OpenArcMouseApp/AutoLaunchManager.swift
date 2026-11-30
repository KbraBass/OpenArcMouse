import Foundation
import ServiceManagement
import ArcCore

public enum AutoLaunchManager {
    /// Registers or unregisters the app as a login item.
    /// Returns `false` when the operation failed (e.g. the app was launched
    /// from a location where macOS refuses login items, or is still
    /// quarantined) so the UI can report it instead of failing silently.
    @available(macOS 13.0, *)
    public static func updateLaunchAtLogin(enabled: Bool) -> Bool {
        let service = SMAppService.mainApp
        do {
            if enabled {
                if service.status != .enabled {
                    try service.register()
                }
            } else {
                if service.status == .enabled {
                    try service.unregister()
                }
            }
            // Verify the resulting state rather than assuming success.
            return service.status == (enabled ? .enabled : .notRegistered)
        } catch {
            return false
        }
    }
}
