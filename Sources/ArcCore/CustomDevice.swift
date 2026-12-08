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
        sanitized = sanitized.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return "name:" + (sanitized.isEmpty ? "device" : sanitized)
    }
}

/// Two physical buttons (2…8) pressed together. The pair is unordered.
public struct CustomChord: Identifiable, Hashable, Codable {
    public var id: UUID
    public var buttonA: Int
    public var buttonB: Int
    public var action: GestureAction

    public init(id: UUID = UUID(), buttonA: Int = 3, buttonB: Int = 5, action: GestureAction = .none) {
        self.id = id
        self.buttonA = min(max(buttonA, 2), 8)
        self.buttonB = min(max(buttonB, 2), 8)
        self.action = action
    }

    /// True when `pressed` completes this chord: the pressed button is one half of the
    /// pair and the other half is currently in `held` (held already contains `pressed`).
    public func matches(pressed: Int, held: Set<Int>) -> Bool {
        guard buttonA != buttonB else { return false }
        if pressed == buttonA { return held.contains(buttonB) }
        if pressed == buttonB { return held.contains(buttonA) }
        return false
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
    /// action pickers for buttons 2...buttonCount.
    public var buttonCount: Int
    /// Actions bound to buttons. Keys are CG mouse button numbers (1=left, 2=right,
    /// 3=middle, 4+ = extra/side buttons). Only keys in 2...8 are retained; button 1
    /// is never mapped (it is always a plain left click owned by the gesture engine).
    public var buttonActions: [Int: GestureAction]
    /// Per-device natural scrolling override; nil = follow the global (Arc) toggle.
    public var naturalScroll: Bool?
    /// Action on a double click (down, clickCount == 2). Keys 2…8.
    public var doubleClickActions: [Int: GestureAction]
    /// Action while the button is held and the wheel scrolls. Keys 2…8.
    public var holdScrollActions: [Int: GestureAction]
    /// Two-button chord bindings.
    public var chords: [CustomChord]

    public init(id: UUID = UUID(), deviceKey: String, productName: String, transport: String? = nil,
                gesturesEnabled: Bool = true, buttonCount: Int = 3,
                buttonActions: [Int: GestureAction] = [:], naturalScroll: Bool? = nil,
                doubleClickActions: [Int: GestureAction] = [:], holdScrollActions: [Int: GestureAction] = [:],
                chords: [CustomChord] = []) {
        self.id = id
        self.deviceKey = deviceKey
        self.productName = productName
        self.transport = transport
        self.gesturesEnabled = gesturesEnabled
        self.buttonCount = min(max(buttonCount, 1), 8)
        self.buttonActions = Self.filterKeys(buttonActions)
        self.naturalScroll = naturalScroll
        self.doubleClickActions = Self.filterKeys(doubleClickActions)
        self.holdScrollActions = Self.filterKeys(holdScrollActions)
        self.chords = chords
    }

    // MARK: - Coding

    private enum CodingKeys: String, CodingKey {
        case id, deviceKey, productName, transport, gesturesEnabled, buttonCount, buttonActions,
             naturalScroll, doubleClickActions, holdScrollActions, chords
    }

    /// Decodes a binding, tolerating JSON saved by earlier versions (v9 and older) that
    /// lacks the newer fields: every new (and previously optional-defaulted) field falls
    /// back to the same defaults as the memberwise init, so existing user bindings
    /// survive an upgrade instead of `ArcConfig.loadCustomDevices` dropping all of them.
    /// Only `deviceKey` and `productName` are required.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.deviceKey = try container.decode(String.self, forKey: .deviceKey)
        self.productName = try container.decode(String.self, forKey: .productName)
        self.transport = try container.decodeIfPresent(String.self, forKey: .transport)
        self.gesturesEnabled = try container.decodeIfPresent(Bool.self, forKey: .gesturesEnabled) ?? true
        self.buttonCount = min(max(try container.decodeIfPresent(Int.self, forKey: .buttonCount) ?? 3, 1), 8)
        self.buttonActions = Self.filterKeys(try container.decodeIfPresent([Int: GestureAction].self, forKey: .buttonActions) ?? [:])
        self.naturalScroll = try container.decodeIfPresent(Bool.self, forKey: .naturalScroll)
        self.doubleClickActions = Self.filterKeys(try container.decodeIfPresent([Int: GestureAction].self, forKey: .doubleClickActions) ?? [:])
        self.holdScrollActions = Self.filterKeys(try container.decodeIfPresent([Int: GestureAction].self, forKey: .holdScrollActions) ?? [:])
        self.chords = try container.decodeIfPresent([CustomChord].self, forKey: .chords) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(deviceKey, forKey: .deviceKey)
        try container.encode(productName, forKey: .productName)
        try container.encodeIfPresent(transport, forKey: .transport)
        try container.encode(gesturesEnabled, forKey: .gesturesEnabled)
        try container.encode(buttonCount, forKey: .buttonCount)
        try container.encode(buttonActions, forKey: .buttonActions)
        try container.encodeIfPresent(naturalScroll, forKey: .naturalScroll)
        try container.encode(doubleClickActions, forKey: .doubleClickActions)
        try container.encode(holdScrollActions, forKey: .holdScrollActions)
        try container.encode(chords, forKey: .chords)
    }

    // MARK: - Key filtering

    /// Trigger maps are keyed by CG mouse button number 2…8. Button 1 (left) is never
    /// mapped — it is always a plain left click owned by the gesture engine — and keys
    /// outside 2…8 cannot address a real button, so they are dropped.
    private static func filterKeys(_ actions: [Int: GestureAction]) -> [Int: GestureAction] {
        actions.filter { $0.key >= 2 && $0.key <= 8 }
    }
}
