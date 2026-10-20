import SwiftUI
import ServiceManagement

/// Settings window, opened from the menu bar ("Settings…").
///
/// While it's open the HUD stays on screen as a live preview, so style changes are visible
/// immediately and the HUD can be dragged into place.
struct SettingsView: View {
    @ObservedObject var oscManager: OSCManager

    @State private var isStartAtLoginEnabled = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            generalSection
            connectionSection
            setupSection
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { oscManager.setHUDPreview(true) }
        .onDisappear { oscManager.setHUDPreview(false) }
    }

    // MARK: General

    private var generalSection: some View {
        Section("General") {
            Toggle("Start at login", isOn: Binding(
                get: { isStartAtLoginEnabled },
                set: { setLaunchAtLogin($0) }
            ))
            if let loginError {
                Text(loginError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            Picker("HUD style", selection: $oscManager.theme) {
                ForEach(HUDTheme.allCases) { theme in
                    Text(theme.displayName).tag(theme)
                }
            }
        }
    }

    // MARK: Connection

    private var connectionSection: some View {
        Section {
            Picker("Compatibility", selection: $oscManager.compatibility) {
                ForEach(CompatibilityMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }

            PortField(title: "Listening port", value: oscManager.oscPort) { oscManager.updatePort($0) }

            switch oscManager.compatibility {
            case .global:
                PortField(title: "TotalMix port", value: oscManager.totalMixPort) {
                    oscManager.updateTotalMixPort($0)
                }
                LabeledContent("Output names") {
                    Button("Reload") { oscManager.requestState(force: true) }
                }
            case .legacy:
                AddressField(address: oscManager.oscAddress,
                             defaultAddress: OSCManager.defaultOSCAddress) { oscManager.updateAddress($0) }
            }

            LabeledContent("Status") {
                ConnectionStatusView(oscManager: oscManager)
            }
        } header: {
            Text("TotalMix Connection")
        } footer: {
            Text(connectionFooter)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var connectionFooter: String {
        switch oscManager.compatibility {
        case .global:
            return "Shows every output with its TotalMix name. The TotalMix port is used to request output names."
        case .legacy:
            return "Shows the main volume only, like TotalMix FX 1.96. Works with any TotalMix version in classic mode."
        }
    }

    // MARK: Setup help

    private var setupSection: some View {
        Section("TotalMix Setup (Options › Settings › OSC)") {
            LabeledContent("Remote Controller Address", value: "127.0.0.1")
            LabeledContent("Port outgoing", value: String(oscManager.oscPort))
            if oscManager.compatibility == .global {
                LabeledContent("Port incoming", value: String(oscManager.totalMixPort))
                LabeledContent("Compatibility", value: "Global OSC, Send changes on")
            } else {
                LabeledContent("Compatibility", value: "1.96 or newer")
            }
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        let service = SMAppService.mainApp
        do {
            if enabled { try service.register() } else { try service.unregister() }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        isStartAtLoginEnabled = service.status == .enabled
    }
}

/// Shows which protocol TotalMix is sending and warns when it doesn't match the selected mode.
private struct ConnectionStatusView: View {
    @ObservedObject var oscManager: OSCManager

    var body: some View {
        if let detected = oscManager.detectedProtocol {
            if detected == oscManager.compatibility {
                Label("Receiving \(detected.shortName)", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                Label("TotalMix is sending \(detected.shortName)", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .help("Change Compatibility here or in TotalMix so both match.")
            }
        } else {
            Label("Waiting for TotalMix…", systemImage: "antenna.radiowaves.left.and.right")
                .foregroundStyle(.secondary)
        }
    }
}

/// Numeric port entry that applies on Return or when focus leaves the field.
private struct PortField: View {
    let title: String
    let value: Int
    let onCommit: (Int) -> Void

    @State private var text = ""
    @FocusState private var isFocused: Bool

    private var isValid: Bool { Int(text).map(OSCManager.isValidPort) ?? false }

    var body: some View {
        TextField(title, text: $text)
            .multilineTextAlignment(.trailing)
            .focused($isFocused)
            .foregroundStyle(isValid ? .primary : Color.red)
            .onAppear { text = String(value) }
            .onChange(of: value) { _, newValue in text = String(newValue) }
            .onChange(of: isFocused) { _, focused in if !focused { commit() } }
            .onSubmit(commit)
    }

    private func commit() {
        guard let port = Int(text), OSCManager.isValidPort(port) else {
            text = String(value)
            return
        }
        onCommit(port)
    }
}

/// OSC address entry for Legacy mode, with a reset button.
private struct AddressField: View {
    let address: String
    let defaultAddress: String
    let onCommit: (String) -> Void

    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        LabeledContent("OSC address") {
            HStack {
                TextField("OSC address", text: $text)
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .focused($isFocused)
                    .onSubmit { onCommit(text) }
                    .onChange(of: isFocused) { _, focused in if !focused { onCommit(text) } }
                Button {
                    text = defaultAddress
                    onCommit(defaultAddress)
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .buttonStyle(.borderless)
                .help("Restore default (\(defaultAddress))")
                .disabled(text == defaultAddress)
            }
        }
        .onAppear { text = address }
        .onChange(of: address) { _, newValue in text = newValue }
    }
}

#Preview {
    SettingsView(oscManager: OSCManager())
}
