import Foundation

public final class ArcConfig: ObservableObject {
    public static let shared = ArcConfig()

    private let defaults = UserDefaults.standard

    // Keys
    private let kConfigVersion = "arc_config_version_v6"
    private let kSmoothScrollEnabled = "arc_smooth_scroll_enabled"
    private let kScrollSpeed = "arc_scroll_speed"
    private let kMomentumDecay = "arc_momentum_decay"
    private let kNaturalScroll = "arc_natural_scroll"
    private let kHorizontalFlickEnabled = "arc_horizontal_flick_enabled"
    private let kFlickLeftAction = "arc_flick_left_action"
    private let kFlickRightAction = "arc_flick_right_action"
    private let kSwipeUpEnabled = "arc_swipe_up_enabled"
    private let kSwipeUpAction = "arc_swipe_up_action"
    private let kSwipeDownEnabled = "arc_swipe_down_enabled"
    private let kSwipeDownAction = "arc_swipe_down_action"
    private let kGestureCooldownMs = "arc_gesture_cooldown_ms"
    private let kThreeFingerTapAction = "arc_three_finger_tap_action"
    private let kThreeFingerDoubleTapAction = "arc_three_finger_double_tap_action"
    private let kButton1ScrollEnabled = "arc_button1_scroll_enabled"
    private let kButton1ScrollAction = "arc_button1_scroll_action"
    private let kButton3ScrollEnabled = "arc_button3_scroll_enabled"
    private let kButton3ScrollAction = "arc_button3_scroll_action"
    private let kLaunchAtLogin = "arc_launch_at_login"
    private let kCheckForUpdatesOnLaunch = "arc_check_for_updates_on_launch"
    private let kHasPromptedForUpdates = "arc_has_prompted_for_updates"
    private let kSeizureTestModeEnabled = "arc_seizure_test_mode_enabled"
    private static let kAdvancedActionsKey = "arc_advanced_actions"

    // MARK: - Published properties

    @Published public var checkForUpdatesOnLaunch: Bool {
        didSet { defaults.set(checkForUpdatesOnLaunch, forKey: kCheckForUpdatesOnLaunch) }
    }

    @Published public var hasPromptedForUpdates: Bool {
        didSet { defaults.set(hasPromptedForUpdates, forKey: kHasPromptedForUpdates) }
    }

    @Published public var isSeizureTestModeEnabled: Bool {
        didSet { defaults.set(isSeizureTestModeEnabled, forKey: kSeizureTestModeEnabled) }
    }

    @Published public var smoothScrollEnabled: Bool {
        didSet { defaults.set(smoothScrollEnabled, forKey: kSmoothScrollEnabled) }
    }

    @Published public var scrollSpeed: Double {
        didSet { defaults.set(scrollSpeed, forKey: kScrollSpeed) }
    }

    @Published public var momentumDecay: Double {
        didSet { defaults.set(momentumDecay, forKey: kMomentumDecay) }
    }

    @Published public var naturalScroll: Bool {
        didSet { defaults.set(naturalScroll, forKey: kNaturalScroll) }
    }

    @Published public var horizontalFlickEnabled: Bool {
        didSet { defaults.set(horizontalFlickEnabled, forKey: kHorizontalFlickEnabled) }
    }

    @Published public var flickLeftAction: GestureAction = .switchSpaceLeft {
        didSet  { ArcConfig.saveAction(flickLeftAction, forKey: kFlickLeftAction) }
    }

    @Published public var flickRightAction: GestureAction = .switchSpaceRight {
        didSet  { ArcConfig.saveAction(flickRightAction, forKey: kFlickRightAction) }
    }

    @Published public var swipeUpEnabled: Bool {
        didSet { defaults.set(swipeUpEnabled, forKey: kSwipeUpEnabled) }
    }

    @Published public var swipeUpAction: GestureAction = .missionControl {
        didSet  { ArcConfig.saveAction(swipeUpAction, forKey: kSwipeUpAction) }
    }

    @Published public var swipeDownEnabled: Bool {
        didSet { defaults.set(swipeDownEnabled, forKey: kSwipeDownEnabled) }
    }

    @Published public var swipeDownAction: GestureAction = .launchpad {
        didSet  { ArcConfig.saveAction(swipeDownAction, forKey: kSwipeDownAction) }
    }

    @Published public var gestureCooldownMs: Double {
        didSet { defaults.set(gestureCooldownMs, forKey: kGestureCooldownMs) }
    }

    @Published public var threeFingerTapAction: GestureAction = .middleClick {
        didSet  { ArcConfig.saveAction(threeFingerTapAction, forKey: kThreeFingerTapAction) }
    }

    @Published public var threeFingerDoubleTapAction: GestureAction = .missionControl {
        didSet  { ArcConfig.saveAction(threeFingerDoubleTapAction, forKey: kThreeFingerDoubleTapAction) }
    }

    @Published public var button1ScrollEnabled: Bool {
        didSet { defaults.set(button1ScrollEnabled, forKey: kButton1ScrollEnabled) }
    }

    @Published public var button1ScrollAction: GestureAction = .none {
        didSet  { ArcConfig.saveAction(button1ScrollAction, forKey: kButton1ScrollAction) }
    }

    @Published public var button3ScrollEnabled: Bool {
        didSet { defaults.set(button3ScrollEnabled, forKey: kButton3ScrollEnabled) }
    }

    @Published public var button3ScrollAction: GestureAction = .none {
        didSet  { ArcConfig.saveAction(button3ScrollAction, forKey: kButton3ScrollAction) }
    }

    @Published public var advancedActions: [AdvancedActionEntry] = [] {
        didSet  { ArcConfig.saveAdvancedActions(advancedActions) }
    }

    @Published public var launchAtLogin: Bool {
        didSet { defaults.set(launchAtLogin, forKey: kLaunchAtLogin) }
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
        renumberLabels()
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
        entry.action = action
        advancedActions[index] = entry
    }

    private func renumberLabels() {
        for (index, entry) in advancedActions.enumerated() {
            var e = entry
            e.label = AdvancedActionEntry.defaultLabel(for: index + 1)
            advancedActions[index] = e
        }
    }

    public func advancedAction(for id: UUID) -> GestureAction? {
        advancedActions.first { $0.id == id }?.action
    }

    // MARK: - Persistence helpers

    private static func saveAction(_ action: GestureAction, forKey key: String) {
        if let data = try? JSONEncoder().encode(action) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private static func loadAction(forKey key: String, default fallback: GestureAction) -> GestureAction {
        let defaults = UserDefaults.standard

        // Try JSON first (new format)
        if let data = defaults.data(forKey: key),
           let action = try? JSONDecoder().decode(GestureAction.self, from: data) {
            return action
        }

        // Fall back to legacy string format and migrate
        if let raw = defaults.string(forKey: key),
           let legacy = GestureAction.legacy(from: raw) {
            saveAction(legacy, forKey: key)  // Migrate to JSON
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

    // MARK: - Init

    private init() {
        let isMigrated = defaults.object(forKey: kConfigVersion) as? Bool ?? false
        if !isMigrated {
            defaults.set(true, forKey: kSwipeUpEnabled)
            defaults.set(true, forKey: kSwipeDownEnabled)
            defaults.set(800.0, forKey: kGestureCooldownMs)
            defaults.set(false, forKey: kSmoothScrollEnabled)
            defaults.set(true, forKey: kNaturalScroll)
            defaults.set(false, forKey: kButton1ScrollEnabled)
            defaults.set(false, forKey: kButton3ScrollEnabled)
            defaults.set(true, forKey: kConfigVersion)
        }

        self.smoothScrollEnabled = defaults.object(forKey: kSmoothScrollEnabled) as? Bool ?? false
        self.scrollSpeed = defaults.object(forKey: kScrollSpeed) as? Double ?? 1.0
        self.momentumDecay = defaults.object(forKey: kMomentumDecay) as? Double ?? 0.92
        self.naturalScroll = defaults.object(forKey: kNaturalScroll) as? Bool ?? true
        self.horizontalFlickEnabled = defaults.object(forKey: kHorizontalFlickEnabled) as? Bool ?? true

        self.flickLeftAction = ArcConfig.loadAction(forKey: kFlickLeftAction, default: .switchSpaceLeft)
        self.flickRightAction = ArcConfig.loadAction(forKey: kFlickRightAction, default: .switchSpaceRight)

        self.swipeUpEnabled = defaults.object(forKey: kSwipeUpEnabled) as? Bool ?? true
        self.swipeUpAction = ArcConfig.loadAction(forKey: kSwipeUpAction, default: .missionControl)

        self.swipeDownEnabled = defaults.object(forKey: kSwipeDownEnabled) as? Bool ?? true
        self.swipeDownAction = ArcConfig.loadAction(forKey: kSwipeDownAction, default: .launchpad)

        self.gestureCooldownMs = defaults.object(forKey: kGestureCooldownMs) as? Double ?? 800.0

        self.threeFingerTapAction = ArcConfig.loadAction(forKey: kThreeFingerTapAction, default: .middleClick)
        self.threeFingerDoubleTapAction = ArcConfig.loadAction(forKey: kThreeFingerDoubleTapAction, default: .missionControl)

        self.button1ScrollEnabled = defaults.object(forKey: kButton1ScrollEnabled) as? Bool ?? false
        self.button1ScrollAction = ArcConfig.loadAction(forKey: kButton1ScrollAction, default: .none)

        self.button3ScrollEnabled = defaults.object(forKey: kButton3ScrollEnabled) as? Bool ?? false
        self.button3ScrollAction = ArcConfig.loadAction(forKey: kButton3ScrollAction, default: .none)

        // Load advanced actions
        var entries = ArcConfig.loadAdvancedActions()
        // Ensure labels are correct (default to "Advanced N" where N is 1-based index)
        for (index, entry) in entries.enumerated() {
            if entry.label == AdvancedActionEntry.defaultLabel(for: index + 1) || entry.label.isEmpty {
                entries[index] = AdvancedActionEntry(
                    id: entry.id,
                    label: AdvancedActionEntry.defaultLabel(for: index + 1),
                    action: entry.action
                )
            }
        }
        self.advancedActions = entries

        self.launchAtLogin = defaults.object(forKey: kLaunchAtLogin) as? Bool ?? true
        self.checkForUpdatesOnLaunch = defaults.object(forKey: kCheckForUpdatesOnLaunch) as? Bool ?? true
        self.hasPromptedForUpdates = defaults.object(forKey: kHasPromptedForUpdates) as? Bool ?? false
        self.isSeizureTestModeEnabled = defaults.object(forKey: kSeizureTestModeEnabled) as? Bool ?? false
    }
}
