import SwiftUI
import ArcCore
import ArcHID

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
            Text("OpenArcMouse was designed and tested for the Microsoft Arc Mouse. You can also bind it to your other connected mice. Binding a device applies the features above — independent natural scrolling, the Button-2 + swipe gesture families, and mapped actions for extra buttons — but not all actions are expected to work on other hardware: gesture recognition depends on the device emitting the HID events the engine was built around.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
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
                Text("By binding other devices, OpenArcMouse changes how those mice behave: scroll direction is inverted, right-click + swipe triggers gestures, and side buttons can fire actions. Normal macOS behavior for bound devices may surprise you (for example, holding the right button suppresses its normal press). Devices you do NOT bind are never touched.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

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
            Toggle("Apply swipe gestures (Button 2 + swipe)", isOn: gesturesBinding(device))

            Picker("Button Count", selection: buttonCountBinding(device)) {
                ForEach(1...8, id: \.self) { n in
                    Text("\(n) button(s)").tag(n)
                }
            }

            Text("Set this to the number of physical buttons your mouse has. Buttons 1–3 keep their normal behavior; Button 4 is usually the first side button.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if device.buttonCount >= 4 {
                ForEach(4...device.buttonCount, id: \.self) { n in
                    ActionPicker(title: "Button \(n) Action:", selection: buttonActionBinding(device, button: n))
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
                    config.removeCustomDevice(id: device.id)
                }) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help("Unbind this device")
            }
        }
    }

    // MARK: - Scope

    private var scopeSection: some View {
        Section {
            Text("3-finger tap gestures and the raw hardware diagnostics in the Live Event Monitor remain Microsoft Arc Mouse only. Natural scrolling applies to bound devices; the swipe gestures from the Gestures tab apply only where 'Apply swipe gestures' is on.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } header: {
            Text("Scope")
                .font(.headline)
        }
    }

    // MARK: - Binding helpers

    private func gesturesBinding(_ device: CustomDeviceBinding) -> Binding<Bool> {
        Binding(
            get: { config.customDevices.first { $0.id == device.id }?.gesturesEnabled ?? true },
            set: { newValue in config.updateCustomDevice(device.id) { $0.gesturesEnabled = newValue } }
        )
    }

    private func buttonCountBinding(_ device: CustomDeviceBinding) -> Binding<Int> {
        Binding(
            get: { config.customDevices.first { $0.id == device.id }?.buttonCount ?? 3 },
            set: { newValue in
                config.updateCustomDevice(device.id) { binding in
                    binding.buttonCount = min(max(newValue, 1), 8)
                    binding.buttonActions = binding.buttonActions.filter { entry in entry.key >= 4 && entry.key <= binding.buttonCount }
                }
            }
        )
    }

    private func buttonActionBinding(_ device: CustomDeviceBinding, button: Int) -> Binding<GestureAction> {
        Binding(
            get: { config.customDevices.first { $0.id == device.id }?.buttonActions[button] ?? .none },
            set: { newValue in config.updateCustomDevice(device.id) { $0.buttonActions[button] = newValue } }
        )
    }
}
