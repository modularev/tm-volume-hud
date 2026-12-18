import SwiftUI
import Combine
import OSCKit

enum DefaultsKeys {
    static let theme = "selected_Theme"
    static let oscAddress = "TM_OSC_Address"
    static let oscPort = "TM_OSC_Port"
    static let totalMixPort = "TM_OSC_TotalMix_Port"
    static let compatibility = "TM_OSC_Compatibility"
    static let hudFrame = "HUD_Frame"
    static let displayDuration = "HUD_Display_Duration"
}

/// Mirrors the "Compatibility" setting of the OSC remote in TotalMix FX.
enum CompatibilityMode: String, CaseIterable, Identifiable {
    /// TotalMix FX 2.1+: every output by absolute number, with names.
    case global
    /// TotalMix FX 1.96 and newer in classic mode: main volume only (`/1/mastervolumeVal`).
    case legacy

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .global: return "Global OSC (TotalMix 2.1+)"
        case .legacy: return "Legacy (TotalMix 1.96+)"
        }
    }

    var shortName: String {
        switch self {
        case .global: return "Global OSC"
        case .legacy: return "Legacy"
        }
    }
}

@main
struct TMOSCHUDApp: App {
    @StateObject private var oscManager = OSCManager()
    
    init() {
        let urls = ["Michroma-Regular", "ShareTechMono-Regular"]
                    .compactMap { Bundle.main.url(forResource: $0, withExtension: "ttf") }
                
                CTFontManagerRegisterFontURLs(urls as CFArray, .process, true) { errors, _ in
                    CFArrayGetCount(errors) > 0
                }
    }
    
    var body: some Scene {
        MenuBarExtra(oscManager.lastDbString) {
            MenuContent(oscManager: oscManager)
        }

        Settings {
            SettingsView(oscManager: oscManager)
        }
    }
}

/// The menu bar menu: status, quick style switch, settings and quit.
private struct MenuContent: View {
    @ObservedObject var oscManager: OSCManager
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Text("\(oscManager.compatibility.shortName) · Port \(String(oscManager.oscPort))")

        Divider()

        Picker("Style", selection: $oscManager.theme) {
            ForEach(HUDTheme.allCases) { theme in
                Text(theme.displayName).tag(theme)
            }
        }
        .pickerStyle(.inline)

        Divider()

        Button("Settings…") {
            // Menu bar apps aren't active by default, so bring the settings window to the front.
            NSApp.activate()
            openSettings()
        }
        .keyboardShortcut(",")

        Button("Quit") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }
}

class OSCManager: NSObject, ObservableObject {
    static let defaultOSCAddress = "/1/mastervolumeVal"

    private var server: OSCUDPServer?
    private let client = OSCUDPClient()
    private let hud: HUDController

    /// Global OSC (TotalMix FX 2.1+) output state: names, volumes and monitor assignments.
    private var outputs = TotalMixOutputs()
    private var lastStateRequest = Date.distantPast

    /// Legacy OSC: whether Speaker B is the active monitor (`/1/mainSpeakerB`), used for the HUD label.
    private var isLegacySpeakerBActive = false

    @AppStorage(DefaultsKeys.theme) var theme: HUDTheme = .classicBlue {
        // Re-render right away so a style change is visible while the HUD is open.
        didSet { hud.update(theme: theme) }
    }
    @AppStorage(DefaultsKeys.compatibility) var compatibility: CompatibilityMode = .global {
        didSet { compatibilityChanged() }
    }
    @AppStorage(DefaultsKeys.oscAddress) var oscAddress: String = OSCManager.defaultOSCAddress
    @AppStorage(DefaultsKeys.oscPort) var oscPort: Int = 9001
    @AppStorage(DefaultsKeys.totalMixPort) var totalMixPort: Int = 7001
    /// Seconds the HUD stays on screen after the last change.
    @AppStorage(DefaultsKeys.displayDuration) var displayDuration: Double = 2.5 {
        didSet { hud.timing.display = displayDuration }
    }
    static let displayDurationRange: ClosedRange<Double> = 1...6
    @Published var lastDbString: String = "-∞ dB"

    /// The protocol TotalMix was last seen sending, to help spot a mismatched compatibility setting.
    @Published private(set) var detectedProtocol: CompatibilityMode?
    @Published private(set) var lastMessageDate: Date?
    /// Set when the listening port can't be opened, e.g. because another app already uses it.
    @Published private(set) var listenError: String?

    init(hud: HUDController = HUDController()) {
        self.hud = hud
        super.init()
        hud.timing.display = displayDuration
        // Unit tests run inside the app; don't take the port from a running copy or talk to TotalMix.
        if !Self.isRunningTests { setupServer(port: oscPort) }
    }

    private static var isRunningTests: Bool {
        let environment = ProcessInfo.processInfo.environment
        return environment["XCTestConfigurationFilePath"] != nil || environment["XCTestBundlePath"] != nil
    }

    // MARK: Settings

    func updateAddress(_ newAddress: String) {
        let trimmed = newAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { self.oscAddress = trimmed }
    }

    func updatePort(_ newPort: Int) {
        guard Self.isValidPort(newPort), newPort != oscPort else { return }
        oscPort = newPort
        detectedProtocol = nil
        lastMessageDate = nil
        setupServer(port: newPort)
    }

    func updateTotalMixPort(_ newPort: Int) {
        guard Self.isValidPort(newPort) else { return }
        totalMixPort = newPort
        requestState(force: true)
    }

    /// Keeps the HUD visible as a live preview, e.g. while the settings window is in front.
    func setHUDPreview(_ enabled: Bool) {
        hud.setPinned(enabled)
    }

    func moveHUD(to anchor: HUDAnchor) { hud.move(to: anchor) }

    func resetHUDPosition() { hud.resetPosition() }

    nonisolated static func isValidPort(_ port: Int) -> Bool { (1...65535).contains(port) }

    /// Asks TotalMix (Global OSC mode) to send its complete state, which includes all output names.
    /// Rate limited, since TotalMix answers with a large burst of messages.
    func requestState(force: Bool = false) {
        guard compatibility == .global,
              force || Date().timeIntervalSince(lastStateRequest) > 5,
              Self.isValidPort(totalMixPort) else { return }
        lastStateRequest = Date()
        try? client.send(OSCMessage("/sendall"), to: "127.0.0.1", port: UInt16(totalMixPort))
    }

    private func compatibilityChanged() {
        outputs = TotalMixOutputs()
        isLegacySpeakerBActive = false
        requestState(force: true)
    }

    // MARK: Receiving

    private func setupServer(port: Int) {
        server?.stop()
        server = OSCUDPServer(port: UInt16(port))
        server?.setReceiveHandler { [weak self] message, _, _, _ in
            let address = message.addressPattern.description
            let value = message.values.first
            // DispatchQueue keeps messages in the order TotalMix sent them.
            DispatchQueue.main.async { [weak self] in
                self?.handle(address: address, value: value)
            }
        }
        do {
            try server?.start()
            listenError = nil
        } catch {
            listenError = error.localizedDescription
        }
        requestState(force: true)
    }

    func handle(address: String, value: Any?) {
        let isGlobal = TotalMixOutputs.isGlobalAddress(address)
        // Classic addresses start with a page number, e.g. "/1/mastervolume".
        let isLegacy = address.split(separator: "/").first.map { Int($0) != nil } ?? false
        if isGlobal || isLegacy {
            let seen: CompatibilityMode = isGlobal ? .global : .legacy
            if detectedProtocol != seen { detectedProtocol = seen }
            // Avoid republishing on every message; a coarse timestamp is enough for the status display.
            if lastMessageDate.map({ Date().timeIntervalSince($0) > 1 }) ?? true { lastMessageDate = Date() }
        }

        switch compatibility {
        case .global:
            if isGlobal { handleGlobal(address: address, value: value) }
        case .legacy:
            if address == "/1/mainSpeakerB", let on = value as? Float32 {
                isLegacySpeakerBActive = on >= 0.5
            } else if address == oscAddress, let dbString = value as? String {
                handleLegacy(dbString: dbString)
            }
        }
    }

    /// Global OSC: any output fader change shows the HUD with that output's name.
    private func handleGlobal(address: String, value: Any?) {
        // TotalMix may have been started after the HUD, so names could still be unknown.
        // Ask right away instead of waiting for a second fader move (requestState is rate limited).
        if let index = TotalMixOutputs.volumeIndex(of: address), outputs.isMissingName(for: index) {
            requestState()
        }

        let change = outputs.apply(address: address, value: value)

        // Keep the menu bar showing the active monitor, even for silent state updates.
        let activeIndex = outputs.activeMonitorIndex
        if address == "/output/\(activeIndex)/volume", let db = outputs.volumes[activeIndex] {
            lastDbString = TotalMixOutputs.format(db: db)
        }

        guard let change else { return }

        hud.show(HUDContent(dbValue: change.dbString, rawValue: change.db, label: change.label,
                            isMuted: change.isMuted, isDimmed: change.isDimmed),
                 theme: theme)
    }

    /// Legacy OSC (TotalMix 1.96 behaviour): only the main volume, sent as a dB string like "-27.4 dB".
    private func handleLegacy(dbString rawString: String) {
        guard let volume = LegacyVolume.parse(rawString) else { return }
        lastDbString = volume.display
        // The master fader controls whichever speaker set is active.
        let label = isLegacySpeakerBActive ? "SPEAKER B" : "MAIN OUT"
        hud.show(HUDContent(dbValue: volume.display, rawValue: volume.db, label: label), theme: theme)
    }
}
