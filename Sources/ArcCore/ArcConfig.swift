import Foundation

public final class ArcConfig: ObservableObject {
    public static let shared = ArcConfig()

    private let defaults = UserDefaults.standard

    // MARK: - Keys

    private let kConfigVersion = "arc_config_version_v11"
    private let kNaturalScroll = "arc_natural_scroll"
    private let kHorizontalFlickEnabled = "arc_horizontal_flick_enabled"
    private let kFlickLeftAction = "arc_flick_left_action"
    private let kFlickRightAction = "arc_flick_right_action"
    private let kSwipeUpEnabled = "arc_swipe_up_enabled"
    private let kSwipeUpAction = "arc_swipe_up_action"
    private let kSwipeDownEnabled = "arc_swipe_down_enabled"
    private let kSwipeDownAction = "arc_swipe_down_action"
    private let kGestureCooldownMs = "arc_gesture_cooldown_ms"
    private let kThreeFingerDoubleTapAction = "arc_three_finger_double_tap_action"
    private let kButton1StripEnabled = "arc_button1_strip_enabled"
    private let kButton1StripLeftAction = "arc_button1_strip_left_action"
    private let kButton1StripRightAction = "arc_button1_strip_right_action"
    private let kButton1StripUpAction = "arc_button1_strip_up_action"
    private let kButton1StripDownAction = "arc_button1_strip_down_action"
    private let kSystemEventsSpaceSwitch = "arc_system_events_space_switch"
    // Retired in v8 (Button 1/3 + Scroll, replaced by the Button 1 strip family).
    // Kept only so the v8 migration can delete them from existing user defaults.
    private let kButton1ScrollEnabled = "arc_button1_scroll_enabled"
    private let kButton1ScrollAction = "arc_button1_scroll_action"
    private let kButton3ScrollEnabled = "arc_button3_scroll_enabled"
    private let kButton3ScrollAction = "arc_button3_scroll_action"
    private let kInputMonitoringEnabled = "arc_input_monitoring_enabled"
    private let kLaunchAtLogin = "arc_launch_at_login"
    private let kCheckForUpdatesOnLaunch = "arc_check_for_updates_on_launch"
    private let kHasPromptedForUpdates = "arc_has_prompted_for_updates"
    private let kSeizureTestModeEnabled = "arc_seizure_test_mode_enabled"
    private static let kAdvancedActionsKey = "arc_advanced_actions"
    private let kCustomDeviceDisclaimerAccepted = "arc_custom_device_disclaimer_accepted"
    private static let kCustomDevicesKey = "arc_custom_devices"
    // Native trackpad multi-finger tap actions (config v11).
    private let kTrackpadGesturesEnabled = "arc_trackpad_gestures_enabled"
    private let kTrackpadThreeFingerTapAction = "arc_trackpad_three_finger_tap_action"
    private let kTrackpadThreeFingerDoubleTapAction = "arc_trackpad_three_finger_double_tap_action"
    private let kTrackpadFourFingerTapAction = "arc_trackpad_four_finger_tap_action"
    private let kTrackpadFourFingerDoubleTapAction = "arc_trackpad_four_finger_double_tap_action"
    // Native trackpad force-touch actions (2/3/4-finger force press).
    private let kTrackpadForceTwoFingerAction = "arc_trackpad_force_two_finger_action"
    private let kTrackpadForceThreeFingerAction = "arc_trackpad_force_three_finger_action"
    private let kTrackpadForceFourFingerAction = "arc_trackpad_force_four_finger_action"

    // MARK: - Published properties

    /// Inverts scroll direction for the Arc Mouse only (per-device natural scrolling).
    @Published public var naturalScroll: Bool {
        didSet { defaults.set(naturalScroll, forKey: kNaturalScroll) }
    }

    /// Horizontal swipe (Button 2 held) toggles Desktops/Spaces.
    @Published public var horizontalFlickEnabled: Bool {
        didSet { defaults.set(horizontalFlickEnabled, forKey: kHorizontalFlickEnabled) }
    }

    @Published public var flickLeftAction: GestureAction = .switchSpaceLeft {
        didSet { ArcConfig.saveAction(flickLeftAction, forKey: kFlickLeftAction) }
    }

    @Published public var flickRightAction: GestureAction = .switchSpaceRight {
        didSet { ArcConfig.saveAction(flickRightAction, forKey: kFlickRightAction) }
    }

    @Published public var swipeUpEnabled: Bool {
        didSet { defaults.set(swipeUpEnabled, forKey: kSwipeUpEnabled) }
    }

    @Published public var swipeUpAction: GestureAction = .missionControl {
        didSet { ArcConfig.saveAction(swipeUpAction, forKey: kSwipeUpAction) }
    }

    @Published public var swipeDownEnabled: Bool {
        didSet { defaults.set(swipeDownEnabled, forKey: kSwipeDownEnabled) }
    }

    @Published public var swipeDownAction: GestureAction = .launchpad {
        didSet { ArcConfig.saveAction(swipeDownAction, forKey: kSwipeDownAction) }
    }

    /// Cooldown filter (ms) for gesture triggers.
    @Published public var gestureCooldownMs: Double {
        didSet { defaults.set(gestureCooldownMs, forKey: kGestureCooldownMs) }
    }

    /// Action for a 3-finger *double* click. A single 3-finger click always
    /// passes through natively as a standard middle click.
    @Published public var threeFingerDoubleTapAction: GestureAction = .missionControl {
        didSet { ArcConfig.saveAction(threeFingerDoubleTapAction, forKey: kThreeFingerDoubleTapAction) }
    }

    /// Master switch for the Button 1 (primary) + touch strip gesture family
    /// (the same chord mechanics as Button 2, but using the left button).
    /// Disabled by default: holding the left button is a normal click.
    @Published public var button1StripEnabled: Bool {
        didSet { defaults.set(button1StripEnabled, forKey: kButton1StripEnabled) }
    }

    /// Button 1 + horizontal strip swipe, leftward.
    @Published public var button1StripLeftAction: GestureAction = .switchSpaceLeft {
        didSet { ArcConfig.saveAction(button1StripLeftAction, forKey: kButton1StripLeftAction) }
    }

    /// Button 1 + horizontal strip swipe, rightward.
    @Published public var button1StripRightAction: GestureAction = .switchSpaceRight {
        didSet { ArcConfig.saveAction(button1StripRightAction, forKey: kButton1StripRightAction) }
    }

    /// Button 1 + vertical strip swipe, upward.
    @Published public var button1StripUpAction: GestureAction = .missionControl {
        didSet { ArcConfig.saveAction(button1StripUpAction, forKey: kButton1StripUpAction) }
    }

    /// Button 1 + vertical strip swipe, downward.
    @Published public var button1StripDownAction: GestureAction = .launchpad {
        didSet { ArcConfig.saveAction(button1StripDownAction, forKey: kButton1StripDownAction) }
    }

    /// Space switching is performed with the System Events scripting helper
    /// (`osascript`, i.e. an Apple Events call) instead of synthetic key
    /// injection. Synthetic Ctrl+Arrow is unreliable/ignored by recent macOS,
    /// while System Events works. Requires the "control System Events"
    /// (Apple Events) permission on first use. Enabled by default.
    @Published public var systemEventsSpaceSwitch: Bool {
        didSet { defaults.set(systemEventsSpaceSwitch, forKey: kSystemEventsSpaceSwitch) }
    }

    /// Toggles the raw IOHID device driver, which powers the 3-finger gestures
    /// and the raw diagnostic events in the Live Event Monitor. Turning it off
    /// stops OpenArcMouse from using (or asking for) the Input Monitoring
    /// permission.
    @Published public var inputMonitoringEnabled: Bool {
        didSet { defaults.set(inputMonitoringEnabled, forKey: kInputMonitoringEnabled) }
    }

    /// User-defined advanced actions that can be assigned to any gesture.
    @Published public var advancedActions: [AdvancedActionEntry] = [] {
        didSet { ArcConfig.saveAdvancedActions(advancedActions) }
    }

    /// Whether the user accepted the non-Arc device disclaimer. Gates the
    /// "Other Devices" feature behind an explicit acknowledgment.
    @Published public var customDeviceDisclaimerAccepted: Bool {
        didSet { defaults.set(customDeviceDisclaimerAccepted, forKey: kCustomDeviceDisclaimerAccepted) }
    }

    /// The list of non-Arc mice the user has bound to OpenArcMouse.
    @Published public var customDevices: [CustomDeviceBinding] = [] {
        didSet { ArcConfig.saveCustomDevices(customDevices) }
    }

    /// Master switch for the native trackpad multi-finger tap feature
    /// (3-/4-finger tap + double-tap actions, observed via the private
    /// MultitouchSupport framework). Observation-only: no trackpad event is
    /// ever intercepted, modified, or suppressed.
    @Published public var trackpadGesturesEnabled: Bool {
        didSet { defaults.set(trackpadGesturesEnabled, forKey: kTrackpadGesturesEnabled) }
    }

    /// Action for a 3-finger tap on a native trackpad. Default .none: the
    /// user opts in explicitly.
    @Published public var trackpadThreeFingerTapAction: GestureAction = .none {
        didSet { ArcConfig.saveAction(trackpadThreeFingerTapAction, forKey: kTrackpadThreeFingerTapAction) }
    }

    /// Action for a 3-finger double-tap. Fires in addition to the single-tap
    /// action on the second tap of the pair (same semantics as mouse double
    /// clicks — set the single action to None for double-only behavior).
    @Published public var trackpadThreeFingerDoubleTapAction: GestureAction = .none {
        didSet { ArcConfig.saveAction(trackpadThreeFingerDoubleTapAction, forKey: kTrackpadThreeFingerDoubleTapAction) }
    }

    /// Action for a 4-finger tap on a native trackpad.
    @Published public var trackpadFourFingerTapAction: GestureAction = .none {
        didSet { ArcConfig.saveAction(trackpadFourFingerTapAction, forKey: kTrackpadFourFingerTapAction) }
    }

    /// Action for a 4-finger double-tap.
    @Published public var trackpadFourFingerDoubleTapAction: GestureAction = .none {
        didSet { ArcConfig.saveAction(trackpadFourFingerDoubleTapAction, forKey: kTrackpadFourFingerDoubleTapAction) }
    }

    /// Action for a force-touch press with exactly 2 fingers on the trackpad.
    /// Detected from the raw contact pressure stream (edge-triggered with
    /// hysteresis); a force press never also fires the matching tap action.
    @Published public var trackpadForceTwoFingerAction: GestureAction = .none {
        didSet { ArcConfig.saveAction(trackpadForceTwoFingerAction, forKey: kTrackpadForceTwoFingerAction) }
    }

    /// Action for a force-touch press with exactly 3 fingers.
    @Published public var trackpadForceThreeFingerAction: GestureAction = .none {
        didSet { ArcConfig.saveAction(trackpadForceThreeFingerAction, forKey: kTrackpadForceThreeFingerAction) }
    }

    /// Action for a force-touch press with exactly 4 fingers.
    @Published public var trackpadForceFourFingerAction: GestureAction = .none {
        didSet { ArcConfig.saveAction(trackpadForceFourFingerAction, forKey: kTrackpadForceFourFingerAction) }
    }

    @Published public var launchAtLogin: Bool {
        didSet { defaults.set(launchAtLogin, forKey: kLaunchAtLogin) }
    }

    @Published public var checkForUpdatesOnLaunch: Bool {
        didSet { defaults.set(checkForUpdatesOnLaunch, forKey: kCheckForUpdatesOnLaunch) }
    }

    @Published public var hasPromptedForUpdates: Bool {
        didSet { defaults.set(hasPromptedForUpdates, forKey: kHasPromptedForUpdates) }
    }

    /// Mutes all event synthesis (seizure lock test). When enabled, every
    /// Arc Mouse event passes through untouched and nothing is re-posted.
    @Published public var isSeizureTestModeEnabled: Bool {
        didSet { defaults.set(isSeizureTestModeEnabled, forKey: kSeizureTestModeEnabled) }
    }

    // MARK: - Advanced actions helpers

    @discardableResult
    public func addAdvancedAction() -> Int {
        let index = advancedActions.count
        let newEntry = AdvancedActionEntry(
            label: AdvancedActionEntry.defaultLabel(for: index + 1),
            action: .none
        )
        advancedActions.append(newEntry)
        return index
    }

    public func removeAdvancedAction(id: UUID) {
        advancedActions.removeAll { $0.id == id }

        func resetIfDangling(_ action: inout GestureAction) {
            if case .advanced(let ref) = action, ref == id {
                action = .none
            }
        }

        resetIfDangling(&flickLeftAction)
        resetIfDangling(&flickRightAction)
        resetIfDangling(&swipeUpAction)
        resetIfDangling(&swipeDownAction)
        resetIfDangling(&threeFingerDoubleTapAction)
        resetIfDangling(&button1StripLeftAction)
        resetIfDangling(&button1StripRightAction)
        resetIfDangling(&button1StripUpAction)
        resetIfDangling(&button1StripDownAction)
        resetIfDangling(&trackpadThreeFingerTapAction)
        resetIfDangling(&trackpadThreeFingerDoubleTapAction)
        resetIfDangling(&trackpadFourFingerTapAction)
        resetIfDangling(&trackpadFourFingerDoubleTapAction)
        resetIfDangling(&trackpadForceTwoFingerAction)
        resetIfDangling(&trackpadForceThreeFingerAction)
        resetIfDangling(&trackpadForceFourFingerAction)

        func resetMap(_ map: inout [Int: GestureAction]) {
            map = map.mapValues { action in
                if case .advanced(let ref) = action, ref == id {
                    return GestureAction.none
                }
                return action
            }
        }

        for i in customDevices.indices {
            resetMap(&customDevices[i].buttonActions)
            resetMap(&customDevices[i].doubleClickActions)
            resetMap(&customDevices[i].holdScrollActions)
            for j in customDevices[i].chords.indices {
                resetIfDangling(&customDevices[i].chords[j].action)
            }
        }
    }

    public func updateAdvancedActionLabel(id: UUID, label: String) {
        guard let index = advancedActions.firstIndex(where: { $0.id == id }) else { return }
        var entry = advancedActions[index]
        entry.label = label
        advancedActions[index] = entry
    }

    public func updateAdvancedAction(id: UUID, action: GestureAction) {
        guard let index = advancedActions.firstIndex(where: { $0.id == id }) else { return }
        var entry = advancedActions[index]
        entry.action = AdvancedActionEntry.sanitizeAction(action)
        advancedActions[index] = entry
    }

    public func advancedAction(for id: UUID) -> GestureAction? {
        advancedActions.first { $0.id == id }?.action
    }

    // MARK: - Custom device helpers

    /// Adds a binding for a non-Arc device. Duplicate deviceKeys are rejected; the existing
    /// entry's id is returned instead.
    @discardableResult
    public func addCustomDevice(productName: String, transport: String?, deviceKey: String) -> UUID {
        if let existing = customDevices.first(where: { $0.deviceKey == deviceKey }) { return existing.id }
        let entry = CustomDeviceBinding(deviceKey: deviceKey, productName: productName, transport: transport)
        customDevices.append(entry)
        return entry.id
    }

    public func removeCustomDevice(id: UUID) {
        customDevices.removeAll { $0.id == id }
    }

    public func updateCustomDevice(_ id: UUID, mutate: (inout CustomDeviceBinding) -> Void) {
        guard let index = customDevices.firstIndex(where: { $0.id == id }) else { return }
        mutate(&customDevices[index])
    }

    public func binding(forDeviceKey key: String) -> CustomDeviceBinding? {
        customDevices.first { $0.deviceKey == key }
    }

    // MARK: - Persistence helpers

    private static func saveAction(_ action: GestureAction, forKey key: String) {
        if let data = try? JSONEncoder().encode(action) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private static func loadAction(forKey key: String, default fallback: GestureAction) -> GestureAction {
        let defaults = UserDefaults.standard

        // New JSON format
        if let data = defaults.data(forKey: key),
           let action = try? JSONDecoder().decode(GestureAction.self, from: data) {
            return action
        }

        // Legacy raw-string format (pre-JSON builds): migrate to JSON.
        if let raw = defaults.string(forKey: key),
           let legacy = GestureAction.legacy(from: raw) {
            saveAction(legacy, forKey: key)
            return legacy
        }

        return fallback
    }

    private static func saveAdvancedActions(_ entries: [AdvancedActionEntry]) {
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: ArcConfig.kAdvancedActionsKey)
        }
    }

    private static func loadAdvancedActions() -> [AdvancedActionEntry] {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: ArcConfig.kAdvancedActionsKey),
           let entries = try? JSONDecoder().decode([AdvancedActionEntry].self, from: data) {
            return entries
        }
        return []
    }

    private static func saveCustomDevices(_ entries: [CustomDeviceBinding]) {
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: ArcConfig.kCustomDevicesKey)
        }
    }

    private static func loadCustomDevices() -> [CustomDeviceBinding] {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: ArcConfig.kCustomDevicesKey),
           let entries = try? JSONDecoder().decode([CustomDeviceBinding].self, from: data) {
            return entries
        }
        return []
    }

    /// Seeds a default value only when the key does not exist yet, so that
    /// upgrading from an older release never overwrites user choices.
    private static func setIfMissing(_ key: String, _ value: Any, in defaults: UserDefaults) {
        if defaults.object(forKey: key) == nil {
            defaults.set(value, forKey: key)
        }
    }

    // MARK: - Init

    private init() {
        // Seed defaults for keys that do not exist yet. Values written by any
        // earlier version of OpenArcMouse are always preserved as-is.
        if defaults.object(forKey: kConfigVersion) == nil {
            ArcConfig.setIfMissing(kNaturalScroll, true, in: defaults)
            ArcConfig.setIfMissing(kHorizontalFlickEnabled, true, in: defaults)
            ArcConfig.setIfMissing(kSwipeUpEnabled, true, in: defaults)
            ArcConfig.setIfMissing(kSwipeDownEnabled, true, in: defaults)
            ArcConfig.setIfMissing(kGestureCooldownMs, 800.0, in: defaults)
            ArcConfig.setIfMissing(kButton1StripEnabled, false, in: defaults)
            ArcConfig.setIfMissing(kSystemEventsSpaceSwitch, true, in: defaults)
            ArcConfig.setIfMissing(kInputMonitoringEnabled, true, in: defaults)
            ArcConfig.setIfMissing(kLaunchAtLogin, true, in: defaults)
            ArcConfig.setIfMissing(kCheckForUpdatesOnLaunch, true, in: defaults)
            ArcConfig.setIfMissing(kHasPromptedForUpdates, false, in: defaults)
            ArcConfig.setIfMissing(kSeizureTestModeEnabled, false, in: defaults)
            ArcConfig.setIfMissing(ArcConfig.kAdvancedActionsKey, Data(), in: defaults)
            ArcConfig.setIfMissing(kCustomDeviceDisclaimerAccepted, false, in: defaults)
            ArcConfig.setIfMissing(ArcConfig.kCustomDevicesKey, Data(), in: defaults)
            ArcConfig.setIfMissing(kTrackpadGesturesEnabled, true, in: defaults)

            // v8: the Button 1/3 + Scroll chord families were removed and
            // replaced by the Button 1 + touch strip family. Delete the
            // retired keys so they cannot be resurrected by a downgrade.
            defaults.removeObject(forKey: kButton1ScrollEnabled)
            defaults.removeObject(forKey: kButton1ScrollAction)
            defaults.removeObject(forKey: kButton3ScrollEnabled)
            defaults.removeObject(forKey: kButton3ScrollAction)
        }
        defaults.set(true, forKey: kConfigVersion)

        self.naturalScroll = defaults.object(forKey: kNaturalScroll) as? Bool ?? true
        self.horizontalFlickEnabled = defaults.object(forKey: kHorizontalFlickEnabled) as? Bool ?? true

        self.flickLeftAction = ArcConfig.loadAction(forKey: kFlickLeftAction, default: .switchSpaceLeft)
        self.flickRightAction = ArcConfig.loadAction(forKey: kFlickRightAction, default: .switchSpaceRight)

        self.swipeUpEnabled = defaults.object(forKey: kSwipeUpEnabled) as? Bool ?? true
        self.swipeUpAction = ArcConfig.loadAction(forKey: kSwipeUpAction, default: .missionControl)

        self.swipeDownEnabled = defaults.object(forKey: kSwipeDownEnabled) as? Bool ?? true
        self.swipeDownAction = ArcConfig.loadAction(forKey: kSwipeDownAction, default: .launchpad)

        self.gestureCooldownMs = defaults.object(forKey: kGestureCooldownMs) as? Double ?? 800.0

        self.threeFingerDoubleTapAction = ArcConfig.loadAction(forKey: kThreeFingerDoubleTapAction, default: .missionControl)

        self.button1StripEnabled = defaults.object(forKey: kButton1StripEnabled) as? Bool ?? false

        self.button1StripLeftAction = ArcConfig.loadAction(forKey: kButton1StripLeftAction, default: .switchSpaceLeft)
        self.button1StripRightAction = ArcConfig.loadAction(forKey: kButton1StripRightAction, default: .switchSpaceRight)
        self.button1StripUpAction = ArcConfig.loadAction(forKey: kButton1StripUpAction, default: .missionControl)
        self.button1StripDownAction = ArcConfig.loadAction(forKey: kButton1StripDownAction, default: .launchpad)

        self.systemEventsSpaceSwitch = defaults.object(forKey: kSystemEventsSpaceSwitch) as? Bool ?? true

        self.inputMonitoringEnabled = defaults.object(forKey: kInputMonitoringEnabled) as? Bool ?? true

        var entries = ArcConfig.loadAdvancedActions()
        // Only repair entries with an empty label; user-chosen labels are stable
        // across add/remove so renaming one action never surprises the user.
        for index in entries.indices where entries[index].label.isEmpty {
            entries[index].label = AdvancedActionEntry.defaultLabel(for: index + 1)
        }
        self.advancedActions = entries

        self.launchAtLogin = defaults.object(forKey: kLaunchAtLogin) as? Bool ?? true
        self.checkForUpdatesOnLaunch = defaults.object(forKey: kCheckForUpdatesOnLaunch) as? Bool ?? true
        self.hasPromptedForUpdates = defaults.object(forKey: kHasPromptedForUpdates) as? Bool ?? false
        self.isSeizureTestModeEnabled = defaults.object(forKey: kSeizureTestModeEnabled) as? Bool ?? false
        self.customDeviceDisclaimerAccepted = defaults.object(forKey: kCustomDeviceDisclaimerAccepted) as? Bool ?? false
        self.customDevices = ArcConfig.loadCustomDevices()

        self.trackpadGesturesEnabled = defaults.object(forKey: kTrackpadGesturesEnabled) as? Bool ?? true
        self.trackpadThreeFingerTapAction = ArcConfig.loadAction(forKey: kTrackpadThreeFingerTapAction, default: .none)
        self.trackpadThreeFingerDoubleTapAction = ArcConfig.loadAction(forKey: kTrackpadThreeFingerDoubleTapAction, default: .none)
        self.trackpadFourFingerTapAction = ArcConfig.loadAction(forKey: kTrackpadFourFingerTapAction, default: .none)
        self.trackpadFourFingerDoubleTapAction = ArcConfig.loadAction(forKey: kTrackpadFourFingerDoubleTapAction, default: .none)
        self.trackpadForceTwoFingerAction = ArcConfig.loadAction(forKey: kTrackpadForceTwoFingerAction, default: .none)
        self.trackpadForceThreeFingerAction = ArcConfig.loadAction(forKey: kTrackpadForceThreeFingerAction, default: .none)
        self.trackpadForceFourFingerAction = ArcConfig.loadAction(forKey: kTrackpadForceFourFingerAction, default: .none)
    }
}
