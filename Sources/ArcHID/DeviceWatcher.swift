import Foundation
import IOKit
import IOKit.hid
import CoreGraphics
import ArcCore

@_silgen_name("CGEventCopyIOHIDEvent")
private func CGEventCopyIOHIDEvent(_ event: CGEvent) -> CFTypeRef?

@_silgen_name("IOHIDEventGetSenderID")
private func IOHIDEventGetSenderID(_ event: CFTypeRef) -> UInt64

/// Classification of an event's originating device for the event-tap gate.
public struct ManagedEventInfo: Equatable {
    /// True for the first-class Microsoft Arc Mouse; false for a user-bound custom device.
    public let isArc: Bool
    /// The CustomDeviceKey identity of the device (used to look up its binding).
    public let deviceKey: String
    /// Display name, for diagnostics.
    public let productName: String
}

/// A currently-connected, bindable pointing device (for the Settings UI). The Arc Mouse and trackpads are excluded.
public struct ConnectedDeviceInfo: Identifiable, Hashable {
    public let id: String        // = deviceKey
    public let deviceKey: String
    public let productName: String
    public let vendorName: String
    public let transport: String // "Bluetooth", "USB", … ("" if unknown)
}

public final class DeviceWatcher: ObservableObject {
    public static let shared = DeviceWatcher()

    @Published public private(set) var isConnected: Bool = false
    @Published public private(set) var deviceName: String = ""
    @Published public private(set) var connectedDevices: [ConnectedDeviceInfo] = []
    public private(set) var arcMouseSenderIDs = Set<UInt64>()

    /// Cached senderID → device identity. A cached `nil` means the registry walk completed
    /// without finding an identity (a valid negative result). Binding membership is never
    /// cached — it is checked live against ArcConfig on every event because the user can
    /// add/remove bindings at runtime.
    private var identityCache: [UInt64: DeviceIdentity?]

    private struct DeviceIdentity {
        let vendorId: Int
        let productId: Int
        let product: String
        let key: String
        let isArc: Bool
    }

    /// A resolved device identity plus the registry properties used for the Settings UI display.
    private struct ResolvedDevice {
        let identity: DeviceIdentity
        let manufacturer: String  // from "Manufacturer", "" if absent
        let transport: String     // from "Transport", "" if absent
    }

    private var hidManager: IOHIDManager?
    public var onConnectionChanged: ((Bool) -> Void)?

    private init() {
        identityCache = [:]
        setupManager()
        refreshArcMouseSenderIDs()
    }

    private func setupManager() {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        self.hidManager = manager

        let matchingDicts: [[String: Any]] = [
            [kIOHIDVendorIDKey: ArcDeviceDefinition.microsoftVendorId],
            [kIOHIDDeviceUsagePageKey: 0x01, kIOHIDDeviceUsageKey: 0x02] // Generic Desktop Mouse
        ]
        IOHIDManagerSetDeviceMatchingMultiple(manager, matchingDicts as CFArray)

        let context = Unmanaged.passUnretained(self).toOpaque()

        let matchingCallback: IOHIDDeviceCallback = { context, result, sender, device in
            guard let context = context else { return }
            let watcher = Unmanaged<DeviceWatcher>.fromOpaque(context).takeUnretainedValue()
            watcher.handleDeviceMatched(device)
        }

        let removalCallback: IOHIDDeviceCallback = { context, result, sender, device in
            guard let context = context else { return }
            let watcher = Unmanaged<DeviceWatcher>.fromOpaque(context).takeUnretainedValue()
            watcher.handleDeviceRemoved(device)
        }

        IOHIDManagerRegisterDeviceMatchingCallback(manager, matchingCallback, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, removalCallback, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        _ = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        refreshConnectedDevices()
    }

    /// Queries IORegistry directly for all AppleUserHIDEventService instances associated with Microsoft Arc Mouse
    public func refreshArcMouseSenderIDs() {
        var ids = Set<UInt64>()

        if let matching = IOServiceMatching("AppleUserHIDEventService") as NSMutableDictionary? {
            var iterator: io_iterator_t = 0
            if IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == kIOReturnSuccess {
                var entry = IOIteratorNext(iterator)
                while entry != 0 {
                    let product = IORegistryEntryCreateCFProperty(entry, "Product" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String ?? ""
                    let vid = IORegistryEntryCreateCFProperty(entry, "VendorID" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int ?? 0
                    let pid = IORegistryEntryCreateCFProperty(entry, "ProductID" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int ?? 0

                    if ArcDeviceDefinition.isArcMouse(vendorId: vid, productId: pid, productName: product) {
                        var id: UInt64 = 0
                        if IORegistryEntryGetRegistryEntryID(entry, &id) == kIOReturnSuccess {
                            ids.insert(id)
                        }
                    }
                    IOObjectRelease(entry)
                    entry = IOIteratorNext(iterator)
                }
                IOObjectRelease(iterator)
            }
        }

        self.arcMouseSenderIDs = ids
        if !ids.isEmpty {
            self.isConnected = true
            self.deviceName = "Microsoft Arc Mouse"
            self.onConnectionChanged?(true)
        }

        refreshConnectedDevices()
    }

    private func handleDeviceMatched(_ device: IOHIDDevice) {
        let product = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String ?? ""
        let vendorId = (IOHIDDeviceGetProperty(device, kIOHIDVendorIDKey as CFString) as? NSNumber)?.intValue ?? 0
        let productId = (IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? NSNumber)?.intValue ?? 0

        if ArcDeviceDefinition.isArcMouse(vendorId: vendorId, productId: productId, productName: product) {
            refreshArcMouseSenderIDs()
            DispatchQueue.main.async {
                self.objectWillChange.send()
            }
        }

        // The matching dict includes usage page 1 / usage 2, so this fires for ANY mouse.
        refreshConnectedDevices()
    }

    private func handleDeviceRemoved(_ device: IOHIDDevice) {
        let product = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String ?? ""
        let vendorId = (IOHIDDeviceGetProperty(device, kIOHIDVendorIDKey as CFString) as? NSNumber)?.intValue ?? 0
        let productId = (IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? NSNumber)?.intValue ?? 0

        if ArcDeviceDefinition.isArcMouse(vendorId: vendorId, productId: productId, productName: product) {
            arcMouseSenderIDs.removeAll()
            self.isConnected = false
            self.deviceName = ""
            self.onConnectionChanged?(false)

            DispatchQueue.main.async {
                self.objectWillChange.send()
            }
        }

        // The matching dict includes usage page 1 / usage 2, so this fires for ANY mouse.
        refreshConnectedDevices()
    }

    /// Rebuilds the list of currently-connected, bindable pointing devices for the Settings UI.
    /// Enumerates the IORegistry directly (`IOHIDEventService` matching), so the list does
    /// NOT depend on the TCC-gated IOHID manager, which fails to open without Input
    /// Monitoring permission. The first-class Arc Mouse and Apple trackpads/touchpads are
    /// excluded; duplicate deviceKeys (two identical mice) collapse to one entry. Does not
    /// touch `arcMouseSenderIDs`, `isConnected`, or `deviceName`.
    public func refreshConnectedDevices() {
        guard let matching = IOServiceMatching("IOHIDEventService") as NSMutableDictionary? else { return }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == kIOReturnSuccess else { return }

        var seenKeys = Set<String>()
        var rebuilt: [ConnectedDeviceInfo] = []

        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            let next = IOIteratorNext(iterator)

            // Keep only mouse event services (Generic Desktop / Mouse).
            let usagePage = IORegistryEntryCreateCFProperty(entry, "PrimaryUsagePage" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int ?? 0
            let usage = IORegistryEntryCreateCFProperty(entry, "PrimaryUsage" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int ?? 0

            if usagePage == 1 && usage == 2 {
                // resolveDevice consumes `entry`'s reference on every exit path.
                let resolved = resolveDevice(from: entry)
                entry = 0 // reference already consumed; nothing left to release

                if let resolved, !resolved.identity.isArc {
                    // Trackpads are never bindable.
                    let lowered = resolved.identity.product.lowercased()
                    if !lowered.contains("trackpad") && !lowered.contains("touchpad") {
                        let key = resolved.identity.key
                        if !seenKeys.contains(key) {
                            seenKeys.insert(key)
                            rebuilt.append(ConnectedDeviceInfo(
                                id: key,
                                deviceKey: key,
                                productName: resolved.identity.product,
                                vendorName: resolved.manufacturer,
                                transport: resolved.transport
                            ))
                        }
                    }
                }
            }

            if entry != 0 {
                IOObjectRelease(entry)
            }
            entry = next
        }
        IOObjectRelease(iterator)

        DispatchQueue.main.async {
            self.objectWillChange.send()
            self.connectedDevices = rebuilt
        }
    }

    /// Walks up the service plane from `entry` (CONSUMES that reference), stopping at the
    /// first level with non-zero "VendorID" or non-empty "Product". Returns nil when no
    /// identity is found within the depth limit.
    private func resolveDevice(from entry: io_registry_entry_t) -> ResolvedDevice? {
        var current = entry
        var depth = 0

        while true {
            if depth >= 8 {
                IOObjectRelease(current)
                return nil
            }

            let vid = IORegistryEntryCreateCFProperty(current, "VendorID" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int ?? 0
            let pid = IORegistryEntryCreateCFProperty(current, "ProductID" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int ?? 0
            let product = IORegistryEntryCreateCFProperty(current, "Product" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String ?? ""

            if vid != 0 || !product.isEmpty {
                let manufacturer = IORegistryEntryCreateCFProperty(current, "Manufacturer" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String ?? ""
                let transport = IORegistryEntryCreateCFProperty(current, "Transport" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String ?? ""
                let identity = DeviceIdentity(
                    vendorId: vid,
                    productId: pid,
                    product: product,
                    key: CustomDeviceKey.make(vendorId: vid, productId: pid, productName: product),
                    isArc: ArcDeviceDefinition.isArcMouse(vendorId: vid, productId: pid, productName: product)
                )
                IOObjectRelease(current)
                return ResolvedDevice(identity: identity, manufacturer: manufacturer, transport: transport)
            }

            var parent: io_registry_entry_t = 0
            if IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent) == kIOReturnSuccess {
                IOObjectRelease(current)
                current = parent
                depth += 1
            } else {
                IOObjectRelease(current)
                return nil
            }
        }
    }

    /// The event-tap gate: classifies an event as coming from the first-class Arc Mouse or a
    /// user-bound custom device. Returns nil for events OpenArcMouse must not manage.
    /// All ArcConfig reads here run on the main thread (the event tap callback runs on the
    /// main run loop).
    public func managedInfo(for event: CGEvent) -> ManagedEventInfo? {
        // Event MUST have an underlying IOHIDEvent (filters out remote sessions, VNC, virtual mice)
        guard let hidEvent = CGEventCopyIOHIDEvent(event) else {
            return nil
        }

        let senderID = IOHIDEventGetSenderID(hidEvent)
        guard senderID != 0 else { return nil }

        // Native trackpads always emit continuous scroll events
        if event.type == .scrollWheel,
           event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0 {
            return nil // Apple trackpad
        }

        guard let identity = resolveIdentity(senderID: senderID) else {
            return nil
        }

        if identity.isArc {
            return ManagedEventInfo(isArc: true, deviceKey: identity.key, productName: identity.product)
        }
        if ArcConfig.shared.binding(forDeviceKey: identity.key) != nil {
            return ManagedEventInfo(isArc: false, deviceKey: identity.key, productName: identity.product)
        }
        return nil
    }

    /// Resolves the device identity for a senderID by walking its IORegistry hierarchy, caching
    /// the result in `identityCache` (a `nil` is a valid cached negative result). When the
    /// identity is the Arc Mouse, also keeps the existing `arcMouseSenderIDs` set and the
    /// connection status side effects in sync.
    private func resolveIdentity(senderID: UInt64) -> DeviceIdentity? {
        if let cached = identityCache[senderID] {
            return cached
        }

        let matching = IORegistryEntryIDMatching(senderID) as NSMutableDictionary
        let entry = IOServiceGetMatchingService(kIOMainPortDefault, matching)

        var identity: DeviceIdentity?
        if entry != 0 {
            // resolveDevice consumes `entry`'s reference on every exit path.
            identity = resolveDevice(from: entry)?.identity
        }

        // Keep the existing Arc senderID set (and its status side effects) in sync.
        if let identity, identity.isArc {
            arcMouseSenderIDs.insert(senderID)
            self.isConnected = true
            self.deviceName = identity.product
        }

        identityCache.updateValue(identity, forKey: senderID)
        return identity
    }

}
