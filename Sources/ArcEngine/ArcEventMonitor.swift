import Foundation
import SwiftUI

public struct ArcDebugEvent: Identifiable {
    public let id = UUID()
    public let timestamp: Date
    public let category: EventCategory
    public let detail: String

    public enum EventCategory: String {
        case verticalScroll = "Scroll"
        case horizontalPan = "Pan"
        case button = "Button"
        case gesture = "Gesture"
        case device = "Device"

        public var color: Color {
            switch self {
            case .verticalScroll: return .blue
            case .horizontalPan: return .purple
            case .button: return .orange
            case .gesture: return .green
            case .device: return .gray
            }
        }

        public var icon: String {
            switch self {
            case .verticalScroll: return "arrow.up.and.down"
            case .horizontalPan: return "arrow.left.and.right"
            case .button: return "cursorarrow.click"
            case .gesture: return "hand.tap.fill"
            case .device: return "computermouse.fill"
            }
        }
    }
}

public final class ArcEventMonitor: ObservableObject {
    public static let shared = ArcEventMonitor()

    @Published public private(set) var events: [ArcDebugEvent] = []
    @Published public private(set) var lastVerticalDelta: Double = 0
    @Published public private(set) var lastHorizontalDelta: Double = 0
    @Published public private(set) var lastAction: String = "None"

    private let maxEvents = 150

    /// Collection gate. Recording is a complete no-op unless the Live Event
    /// Monitor window is open (`startCollecting`/`stopCollecting`). The flag
    /// is lock-guarded because `record(...)` is called from the event tap
    /// thread and MultitouchSupport framework callbacks; the gate check runs
    /// before any allocation so an idle app does zero logging work.
    private let collectLock = NSLock()
    private var _isCollecting = false

    private init() {}

    /// Whether diagnostic events are currently being collected.
    public var isCollecting: Bool {
        collectLock.lock(); defer { collectLock.unlock() }
        return _isCollecting
    }

    /// Starts collecting diagnostic events. Called when the Live Event
    /// Monitor window opens.
    public func startCollecting() {
        collectLock.lock(); _isCollecting = true; collectLock.unlock()
    }

    /// Stops collecting and discards any buffered events, so an idle app
    /// keeps nothing alive. Called when the Live Event Monitor window closes.
    public func stopCollecting() {
        collectLock.lock(); _isCollecting = false; collectLock.unlock()
        clear()
    }

    public func record(category: ArcDebugEvent.EventCategory, detail: String) {
        guard isCollecting else { return }
        let event = ArcDebugEvent(timestamp: Date(), category: category, detail: detail)
        DispatchQueue.main.async {
            self.events.append(event)
            if self.events.count > self.maxEvents {
                self.events.removeFirst(self.events.count - self.maxEvents)
            }
        }
    }

    public func recordVertical(delta: Double) {
        guard isCollecting else { return }
        let dir = delta > 0 ? "UP (+)" : "DOWN (-)"
        record(category: .verticalScroll, detail: String(format: "Delta: %+.1f (%@)", delta, dir))
        DispatchQueue.main.async {
            self.lastVerticalDelta = delta
        }
    }

    public func recordHorizontal(delta: Double) {
        guard isCollecting else { return }
        let dir = delta > 0 ? "RIGHT (+)" : "LEFT (-)"
        record(category: .horizontalPan, detail: String(format: "Delta: %+.1f (%@)", delta, dir))
        DispatchQueue.main.async {
            self.lastHorizontalDelta = delta
        }
    }

    public func recordGesture(action: String) {
        guard isCollecting else { return }
        record(category: .gesture, detail: "Triggered: \(action)")
        DispatchQueue.main.async {
            self.lastAction = action
        }
    }

    public func clear() {
        DispatchQueue.main.async {
            self.events.removeAll()
        }
    }
}
