import Foundation

/// Stable identity for a pointing device, used to bind non-Arc mice to OpenArcMouse.
public enum CustomDeviceKey {
    /// "vidhex:pidhex" (lowercase, no 0x), e.g. "046d:406a".
    /// Falls back to "name:<sanitized product name>" for devices that report no VID/PID.
    public static func make(vendorId: Int, productId: Int, productName: String) -> String {
        if vendorId != 0 || productId != 0 {
            return String(format: "%04x:%04x", vendorId, productId)
        }
        var sanitized = ""
        for character in productName.lowercased() {
            if character.isLetter || character.isNumber {
                sanitized.append(character)
            } else if !sanitized.hasSuffix("-") {
                sanitized.append("-")
            }
        }
        return "name:" + (sanitized.isEmpty ? "device" : sanitized)
    }
}

/// A user binding of a non-Arc mouse to OpenArcMouse (persisted in ArcConfig).
public struct CustomDeviceBinding: Identifiable, Hashable, Codable {
    public let id: UUID
    /// Identity from CustomDeviceKey.make — the matching key for events.
    public var deviceKey: String
    public var productName: String
    /// Display-only transport hint ("Bluetooth", "USB", …). Not part of the binding identity.
    public var transport: String?
    /// Whether the Button-2/3 chord + swipe gesture families also apply to this device.
    public var gesturesEnabled: Bool
    /// Total physical button count of the device (clamped to 1...8). The UI exposes
    /// action pickers for buttons 4...buttonCount.
    public var buttonCount: Int
    /// Actions bound to extra buttons. Keys are CG mouse button numbers (1=left, 2=middle,
    /// 3=right, 4+ = extra/side buttons); only keys in 4...8 are retained.
    public var buttonActions: [Int: GestureAction]

    public init(id: UUID = UUID(), deviceKey: String, productName: String, transport: String? = nil,
                gesturesEnabled: Bool = true, buttonCount: Int = 3, buttonActions: [Int: GestureAction] = [:]) {
        self.id = id
        self.deviceKey = deviceKey
        self.productName = productName
        self.transport = transport
        self.gesturesEnabled = gesturesEnabled
        self.buttonCount = min(max(buttonCount, 1), 8)
        self.buttonActions = buttonActions.filter { $0.key >= 4 && $0.key <= 8 }
    }
}
