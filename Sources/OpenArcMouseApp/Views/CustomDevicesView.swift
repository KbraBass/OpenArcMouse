import SwiftUI
import ArcCore
import ArcHID
import ArcEngine

/// Settings tab content for binding non-Arc mice to OpenArcMouse.
public struct CustomDevicesView: View {
    @ObservedObject var config = ArcConfig.shared
    @ObservedObject var watcher = DeviceWatcher.shared
    @State private var selectedConnectedKey: String?

    public init() {}

    public var body: some View {
        Form {
            aboutSection

            disclaimerSection

            if !config.customDeviceDisclaimerAccepted {
                Section {
                    Text("Accept the disclaimer above to manage devices.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 2)
                }
            } else {
                availableDevicesSection

                ForEach(config.customDevices) { device in
                    boundDeviceSection(device)
                }
            }

            scopeSection
        }
        .formStyle(.grouped)
        .onAppear { watcher.refreshConnectedDevices() }
    }

    // MARK: - About

    private var aboutSection: some View {
        Section {
            Text("OpenArcMouse was designed and tested for the Microsoft Arc Mouse. You can also bind it to your other connected mice. Binding a device applies the features above — per-device natural scrolling, the Button-2 + swipe gesture families, and mapped actions for its buttons (single click, double click, hold + scroll, and two-button chords) — but not all actions are expected to work on other hardware: gesture recognition depends on the device emitting the HID events the engine was built around.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 2)
        } header: {
            Text("About This Feature")
                .font(.headline)
        }
    }

    // MARK: - Risk Disclaimer

    @ViewBuilder
    private var disclaimerSection: some View {
        Section {
            if !config.customDeviceDisclaimerAccepted {
                Text("By binding other devices, OpenArcMouse changes how those mice behave: scroll direction is inverted per device, right-click + swipe triggers gestures, and its buttons can fire single-click, double-click, hold + scroll, and two-button chord actions. Normal macOS behavior for bound devices may surprise you (for example, holding the right button suppresses its normal press). Devices you do NOT bind are never touched.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 2)

                Button(action: {
                    config.customDeviceDisclaimerAccepted = true
                }) {
                    Label("I understand the risks — enable for other devices", systemImage: "exclamationmark.shield")
                        .foregroundColor(.blue)
                }
                .buttonStyle(.borderless)
            } else {
                Label("Risk acknowledged", systemImage: "checkmark.circle.fill")
                    .foregroundColor(.green)

                Button(action: {
                    for device in config.customDevices {
                        EventTapManager.shared.clearHeldButtons(for: device.deviceKey)
                    }
                    config.customDevices = []
                    config.customDeviceDisclaimerAccepted = false
                }) {
                    Label("Revoke (unbind all devices)", systemImage: "xmark.circle")
                        .font(.caption)
                        .foregroundColor(.orange)
                }
                .buttonStyle(.borderless)
            }
        } header: {
            Text("Risk Disclaimer")
                .font(.headline)
        }
    }

    // MARK: - Available Devices

    private var availableDevicesSection: some View {
        Section {
            Picker("Connect a device", selection: $selectedConnectedKey) {
                // Tags are Optional<String> to match the Optional selection type
                // exactly — a non-optional tag would never match at runtime.
                Text("Select a device…").tag(String?.none)

                ForEach(watcher.connectedDevices) { device in
                    let label = device.transport.isEmpty
                        ? device.productName
                        : "\(device.productName) — \(device.transport)"
                    Text(label).tag(Optional(device.deviceKey))
                }
            }

            Button("Add Device") {
                guard let key = selectedConnectedKey,
                      let device = watcher.connectedDevices.first(where: { $0.deviceKey == key }) else { return }
                config.addCustomDevice(
                    productName: device.productName,
                    transport: device.transport.isEmpty ? nil : device.transport,
                    deviceKey: device.deviceKey
                )
                selectedConnectedKey = nil
            }
            .disabled(
                selectedConnectedKey == nil || selectedConnectedKey == "" ||
                config.customDevices.contains { $0.deviceKey == selectedConnectedKey }
            )

            Text("The Arc Mouse is handled separately and is not listed. Two identical mice count as one entry — binding it covers both.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } header: {
            Text("Available Devices")
                .font(.headline)
        }
    }

    // MARK: - Bound Device

    private func boundDeviceSection(_ device: CustomDeviceBinding) -> some View {
        Section {
            Toggle("Natural scrolling (this device)", isOn: naturalScrollBinding(device))
                .help("Independent of the main Arc Mouse toggle in the Scrolling tab. Untouched devices follow the global setting.")

            Toggle("Apply swipe gestures (Button 2 + swipe)", isOn: gesturesBinding(device))

            Picker("Button Count", selection: buttonCountBinding(device)) {
                ForEach(1...8, id: \.self) { n in
                    Text("\(n) button(s)").tag(n)
                }
            }

            Text("Set this to the number of physical buttons your mouse has. Buttons 2 and up can be mapped below; Button 1 (left click) is never mapped.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if device.buttonCount >= 2 {
                ForEach(2...device.buttonCount, id: \.self) { n in
                    Text("Button \(n)")
                        .font(.subheadline.weight(.semibold))

                    ActionPicker(title: "Single Click", selection: triggerActionBinding(device, button: n, map: .single))
                    ActionPicker(title: "Double Click", selection: triggerActionBinding(device, button: n, map: .double))
                    ActionPicker(title: "Hold + Scroll", selection: triggerActionBinding(device, button: n, map: .holdScroll))
                }

                Text("A double click fires its Single Click action first, then its Double Click action — set Single to None for double-only. Chorded buttons also fire their own single-click actions when pressed; set those to None if unwanted.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if device.buttonCount >= 3 {
                    chordSection(device)
                }
            }
        } header: {
            HStack {
                Text(device.productName)
                    .font(.headline)
                if let transport = device.transport, !transport.isEmpty {
                    Text(transport)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button(action: {
                    EventTapManager.shared.clearHeldButtons(for: device.deviceKey)
                    config.removeCustomDevice(id: device.id)
                }) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help("Unbind this device")
            }
        }
    }

    // MARK: - Chords

    private func chordSection(_ device: CustomDeviceBinding) -> some View {
        let chords = liveBinding(device)?.chords ?? []
        return Group {
            ForEach(Array(chords.enumerated()), id: \.element.id) { index, chord in
                VStack(alignment: .leading, spacing: 4) {
                    Text("Chord \(index + 1): two buttons pressed together")
                        .font(.subheadline.weight(.semibold))

                    Picker("Button A", selection: chordButtonBinding(device, chordId: chord.id, slot: .a)) {
                        ForEach(chordButtonOptions(upTo: device.buttonCount, excluding: -1), id: \.self) { n in
                            Text("Button \(n)").tag(n)
                        }
                    }

                    Picker("Button B", selection: chordButtonBinding(device, chordId: chord.id, slot: .b)) {
                        ForEach(chordButtonOptions(upTo: device.buttonCount, excluding: chord.buttonA), id: \.self) { n in
                            Text("Button \(n)").tag(n)
                        }
                    }

                    ActionPicker(title: "Action", selection: chordActionBinding(device, chordId: chord.id))

                    Button(action: {
                        config.updateCustomDevice(device.id) { binding in
                            binding.chords.removeAll { $0.id == chord.id }
                        }
                    }) {
                        Label("Remove Chord", systemImage: "trash")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                    .help("Remove this chord")
                }
            }

            Button("Add Chord") {
                let buttonA = device.buttonCount >= 5 ? 3 : 2
                let buttonB = device.buttonCount >= 5 ? 5 : 3
                config.updateCustomDevice(device.id) {
                    $0.chords.append(CustomChord(buttonA: buttonA, buttonB: buttonB))
                }
            }
            .disabled(chords.count >= 8)
        }
    }

    // MARK: - Scope

    private var scopeSection: some View {
        Section {
            Text("3-finger tap gestures and the raw hardware diagnostics in the Live Event Monitor remain Microsoft Arc Mouse only. Natural scrolling is per-device (each device has its own toggle in its section above) and independent of the main Arc Mouse toggle in the Scrolling tab; the swipe gestures from the Gestures tab apply only where 'Apply swipe gestures' is on.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 2)
        } header: {
            Text("Scope")
                .font(.headline)
        }
    }

    // MARK: - Binding helpers

    private func liveBinding(_ device: CustomDeviceBinding) -> CustomDeviceBinding? {
        config.customDevices.first { $0.id == device.id }
    }

    private func naturalScrollBinding(_ device: CustomDeviceBinding) -> Binding<Bool> {
        Binding(
            get: { liveBinding(device)?.naturalScroll ?? config.naturalScroll },
            set: { newValue in config.updateCustomDevice(device.id) { $0.naturalScroll = newValue } }
        )
    }

    private func gesturesBinding(_ device: CustomDeviceBinding) -> Binding<Bool> {
        Binding(
            get: { liveBinding(device)?.gesturesEnabled ?? true },
            set: { newValue in config.updateCustomDevice(device.id) { $0.gesturesEnabled = newValue } }
        )
    }

    private func buttonCountBinding(_ device: CustomDeviceBinding) -> Binding<Int> {
        Binding(
            get: { liveBinding(device)?.buttonCount ?? 3 },
            set: { newValue in
                let count = min(max(newValue, 1), 8)
                config.updateCustomDevice(device.id) { binding in
                    binding.buttonCount = count
                    // Keep trigger state in sync with the new count: drop mappings
                    // for buttons the device no longer has.
                    binding.buttonActions = binding.buttonActions.filter { $0.key >= 2 && $0.key <= count }
                    binding.doubleClickActions = binding.doubleClickActions.filter { $0.key >= 2 && $0.key <= count }
                    binding.holdScrollActions = binding.holdScrollActions.filter { $0.key >= 2 && $0.key <= count }
                    binding.chords = binding.chords.filter { $0.buttonA <= count && $0.buttonB <= count }
                }
            }
        )
    }

    private enum TriggerMap {
        case single, double, holdScroll
    }

    private func triggerActionBinding(_ device: CustomDeviceBinding, button: Int, map: TriggerMap) -> Binding<GestureAction> {
        Binding(
            get: {
                guard let live = liveBinding(device) else { return .none }
                switch map {
                case .single: return live.buttonActions[button] ?? .none
                case .double: return live.doubleClickActions[button] ?? .none
                case .holdScroll: return live.holdScrollActions[button] ?? .none
                }
            },
            set: { newValue in
                config.updateCustomDevice(device.id) { binding in
                    switch map {
                    case .single: binding.buttonActions[button] = newValue
                    case .double: binding.doubleClickActions[button] = newValue
                    case .holdScroll: binding.holdScrollActions[button] = newValue
                    }
                }
            }
        )
    }

    private enum ChordSlot {
        case a, b
    }

    /// Valid button numbers for a chord picker: 2…buttonCount, optionally excluding
    /// one number (button 1 is never a valid chord member; -1 excludes nothing).
    private func chordButtonOptions(upTo buttonCount: Int, excluding: Int) -> [Int] {
        (2...max(buttonCount, 2)).filter { $0 != excluding }
    }

    private func chordButtonBinding(_ device: CustomDeviceBinding, chordId: UUID, slot: ChordSlot) -> Binding<Int> {
        Binding(
            get: {
                guard let chord = liveBinding(device)?.chords.first(where: { $0.id == chordId }) else { return 2 }
                return slot == .a ? chord.buttonA : chord.buttonB
            },
            set: { newValue in
                let value = min(max(newValue, 2), 8)
                config.updateCustomDevice(device.id) { binding in
                    guard let index = binding.chords.firstIndex(where: { $0.id == chordId }) else { return }
                    if slot == .a {
                        binding.chords[index].buttonA = value
                        if binding.chords[index].buttonB == value,
                           let fallbackB = chordButtonOptions(upTo: binding.buttonCount, excluding: value).first {
                            binding.chords[index].buttonB = fallbackB
                        }
                    } else {
                        binding.chords[index].buttonB = value
                    }
                }
            }
        )
    }

    private func chordActionBinding(_ device: CustomDeviceBinding, chordId: UUID) -> Binding<GestureAction> {
        Binding(
            get: {
                liveBinding(device)?.chords.first(where: { $0.id == chordId })?.action ?? .none
            },
            set: { newValue in
                config.updateCustomDevice(device.id) { binding in
                    guard let index = binding.chords.firstIndex(where: { $0.id == chordId }) else { return }
                    binding.chords[index].action = newValue
                }
            }
        )
    }
}
