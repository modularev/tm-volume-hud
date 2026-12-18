import Foundation

/// A change on a TotalMix hardware output that the HUD should display: a fader move, or Mute/Dim switching.
struct OutputVolumeChange: Equatable {
    let index: Int
    let label: String
    let db: Double

    /// True when this output is the monitor that currently drives the main speakers.
    let isActiveMonitor: Bool
    let isMuted: Bool
    /// Control room Dim; only ever true for the active monitor.
    let isDimmed: Bool

    /// Formats the value the same way classic TotalMix OSC does ("-27.4 dB", "-∞ dB").
    var dbString: String { TotalMixOutputs.format(db: db) }
}

/// Tracks TotalMix FX 2.1+ "Global OSC" state for hardware outputs.
///
/// Relevant messages, as sent by TotalMix (values are floats unless noted):
/// - `/output/<n>/volume`   fader level in dB. `n` is the 0-based index of the left channel of a stereo pair.
/// - `/output/<n>/name`     channel name (string).
/// - `/controlroom/mainout`, `/controlroom/mainoutb`, `/controlroom/phones1...4`
///                          index of the output assigned to that role, or -1 if unassigned.
/// - `/controlroom/speakerb` 1 when Speaker B is the active monitor.
/// - `/controlroom/linkab`   1 when Main and Speaker B volumes are linked (both faders move together).
/// - `/output/<n>/mute`     1 when the output is muted.
/// - `/controlroom/dim`     1 while Dim is on. TotalMix also sends the lowered volume of the active monitor,
///                          just before this message (e.g. -10 → -30 dB with a Dim reduction of -20 dB).
struct TotalMixOutputs {
    private(set) var names: [Int: String] = [:]
    private(set) var volumes: [Int: Double] = [:]
    private(set) var mutes: [Int: Bool] = [:]
    /// nil until TotalMix has sent it, so the initial state doesn't show the HUD.
    private var dimState: Bool?
    private(set) var mainOut: Int = 0
    private(set) var mainOutB: Int = -1
    private(set) var phones: [Int] = [-1, -1, -1, -1]
    private(set) var isSpeakerBActive = false
    private(set) var isABLinked = false

    /// Changes smaller than this are treated as repeats (e.g. values re-sent by `/sendall`).
    private let changeThreshold = 0.05

    var isDimmed: Bool { dimState ?? false }

    /// The output index currently feeding the monitors (Main Out or Speaker B).
    var activeMonitorIndex: Int {
        isSpeakerBActive && mainOutB >= 0 ? mainOutB : mainOut
    }

    /// Returns true if the address belongs to the Global OSC protocol.
    static func isGlobalAddress(_ address: String) -> Bool {
        address.hasPrefix("/output/") || address.hasPrefix("/controlroom/")
    }

    /// Applies one incoming message and returns a change if a fader actually moved and should be shown.
    ///
    /// The first value seen for an output is stored silently, so the full state dump TotalMix sends
    /// in response to `/sendall` (or when it starts) doesn't pop up the HUD.
    mutating func apply(address: String, value: Any?) -> OutputVolumeChange? {
        let parts = address.split(separator: "/")
        guard parts.count >= 2 else { return nil }

        if parts[0] == "controlroom" {
            let wasDimmed = dimState
            applyControlRoom(key: String(parts[1]), value: value)
            // Dim switched (not the first report): show the monitor it applies to.
            guard parts[1] == "dim", let wasDimmed, wasDimmed != dimState else { return nil }
            return change(for: activeMonitorIndex)
        }

        guard parts[0] == "output", parts.count == 3, let index = Int(parts[1]) else { return nil }

        switch parts[2] {
        case "name":
            if let name = value as? String { names[index] = name }
            return nil
        case "mute":
            guard let number = Self.number(value) else { return nil }
            let previous = mutes[index]
            mutes[index] = number >= 0.5
            guard let previous, previous != mutes[index] else { return nil }
            return change(for: index)
        case "volume":
            guard let db = Self.number(value) else { return nil }
            let previous = volumes[index]
            volumes[index] = db
            guard let previous, abs(previous - db) >= changeThreshold else { return nil }

            // With Main/Speaker B linked, TotalMix moves both faders together.
            // Only report the one that is actually audible to avoid flickering between them.
            let monitorPair = [mainOut, mainOutB]
            if isABLinked, mainOutB >= 0, monitorPair.contains(index), index != activeMonitorIndex {
                return nil
            }
            return change(for: index)
        default:
            return nil
        }
    }

    /// The current state of an output for display, or nil if its volume isn't known yet.
    private func change(for index: Int) -> OutputVolumeChange? {
        guard let db = volumes[index] else { return nil }
        let isActive = index == activeMonitorIndex
        return OutputVolumeChange(index: index, label: label(for: index), db: db, isActiveMonitor: isActive,
                                  isMuted: mutes[index] ?? false, isDimmed: isActive && isDimmed)
    }

    /// True if a volume arrived for an output whose name we haven't received yet.
    func isMissingName(for index: Int) -> Bool { names[index] == nil }

    /// Display label for an output: its monitor role, plus the TotalMix name when that adds information.
    /// e.g. "MAIN OUT", "SPEAKER B", "PHONES 1", "SPEAKER B · AN 1/2", "ADAT 3/4".
    func label(for index: Int) -> String {
        let name = names[index]?.trimmingCharacters(in: .whitespaces).uppercased() ?? ""
        let role = role(for: index)

        switch (role, name.isEmpty) {
        case (nil, true):
            return "OUT \(index + 1)"
        case (nil, false):
            return name
        case (let role?, true):
            return role
        case (let role?, false):
            // Avoid redundant labels like "MAIN OUT · MAIN" or "PHONES 1 · PHONES 1".
            if role.contains(name) || name.contains(role) { return role }
            return "\(role) · \(name)"
        }
    }

    private func role(for index: Int) -> String? {
        if index == mainOut { return "MAIN OUT" }
        if index == mainOutB { return "SPEAKER B" }
        if let slot = phones.firstIndex(of: index) { return "PHONES \(slot + 1)" }
        return nil
    }

    private mutating func applyControlRoom(key: String, value: Any?) {
        guard let number = Self.number(value) else { return }
        let index = Int(number.rounded())
        switch key {
        case "mainout": mainOut = index
        case "mainoutb": mainOutB = index
        case "phones1": phones[0] = index
        case "phones2": phones[1] = index
        case "phones3": phones[2] = index
        case "phones4": phones[3] = index
        case "speakerb": isSpeakerBActive = number >= 0.5
        case "linkab": isABLinked = number >= 0.5
        case "dim": dimState = number >= 0.5
        default: break
        }
    }

    /// OSC values may arrive as Float32, Double or Int depending on the sender.
    private static func number(_ value: Any?) -> Double? {
        switch value {
        case let v as Float32: return Double(v)
        case let v as Double: return v
        case let v as Int32: return Double(v)
        case let v as Int: return Double(v)
        default: return nil
        }
    }

    /// TotalMix's fader bottom is -65 dB; anything below that is off.
    static func format(db: Double) -> String {
        if db <= -65 { return "-∞ dB" }
        let rounded = (db * 10).rounded() / 10
        let sign = rounded > 0 ? "+" : ""
        return sign + String(format: "%.1f dB", rounded == 0 ? 0 : rounded)
    }
}

extension TotalMixOutputs {
    /// The output index of a `/output/<n>/volume` address, or nil for any other address.
    static func volumeIndex(of address: String) -> Int? {
        let parts = address.split(separator: "/")
        guard parts.count == 3, parts[0] == "output", parts[2] == "volume" else { return nil }
        return Int(parts[1])
    }
}

/// Classic (TotalMix FX 1.96) OSC main volume, sent as a string like "-27.4 dB", "+6.0 dB" or "-oo".
struct LegacyVolume: Equatable {
    /// Text for the HUD and menu bar, e.g. "-27.4 dB" or "-∞ dB".
    let display: String
    /// Level in dB; -100 when off.
    let db: Double

    /// Returns nil for strings that aren't a volume, so they don't blank the HUD.
    static func parse(_ raw: String) -> LegacyVolume? {
        let number = raw.replacingOccurrences(of: "dB", with: "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
        if number.hasSuffix("oo") || number.hasSuffix("∞") || number.lowercased() == "-inf" {
            return LegacyVolume(display: "-∞ dB", db: -100)
        }
        guard let db = Double(number), db.isFinite else { return nil }
        return LegacyVolume(display: "\(number) dB", db: db)
    }
}
