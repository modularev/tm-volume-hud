import Testing
@testable import TM_OSC_HUD

@Suite("Global OSC outputs")
struct TotalMixOutputsTests {
    /// Applies messages and returns the change from the last one.
    @discardableResult
    func apply(_ outputs: inout TotalMixOutputs, _ messages: [(String, Any?)]) -> OutputVolumeChange? {
        var last: OutputVolumeChange?
        for (address, value) in messages { last = outputs.apply(address: address, value: value) }
        return last
    }

    @Test("The first value of an output is stored silently, like the /sendall state dump")
    func firstValueIsSilent() {
        var outputs = TotalMixOutputs()
        #expect(outputs.apply(address: "/output/0/volume", value: Float32(-20)) == nil)
        #expect(outputs.volumes[0] == -20)
    }

    @Test("A fader move is reported with its label and formatted value")
    func reportsChange() throws {
        var outputs = TotalMixOutputs()
        let change = try #require(apply(&outputs, [("/output/0/volume", Float32(-20)),
                                                  ("/output/0/volume", Float32(-18.5))]))
        #expect(change.index == 0)
        #expect(change.label == "MAIN OUT")
        #expect(change.dbString == "-18.5 dB")
        #expect(change.isActiveMonitor)
    }

    @Test("Re-sent values below the threshold don't pop up the HUD")
    func ignoresRepeats() {
        var outputs = TotalMixOutputs()
        let change = apply(&outputs, [("/output/0/volume", Float32(-20)), ("/output/0/volume", Float32(-20.01))])
        #expect(change == nil)
    }

    @Test("Numbers are accepted as Float32, Double, Int32 and Int; other types are ignored")
    func valueTypes() {
        var outputs = TotalMixOutputs()
        outputs.apply(address: "/output/2/volume", value: Double(-10))
        #expect(outputs.apply(address: "/output/2/volume", value: Int32(-5))?.db == -5)
        #expect(outputs.apply(address: "/output/2/volume", value: -3)?.db == -3)
        #expect(outputs.apply(address: "/output/2/volume", value: "loud") == nil)
        #expect(outputs.apply(address: "/output/2/volume", value: nil) == nil)
        #expect(outputs.volumes[2] == -3)
    }

    @Test("Malformed and unrelated addresses are ignored",
          arguments: ["/output", "/output/x/volume", "/output/1/volume/extra", "/output/1/mute", "/input/1/volume", "/"])
    func ignoresMalformed(address: String) {
        var outputs = TotalMixOutputs()
        outputs.apply(address: address, value: Float32(-10))
        #expect(outputs.apply(address: address, value: Float32(0)) == nil)
    }

    // MARK: Labels

    @Test("Labels combine the monitor role and the TotalMix name")
    func labels() {
        var outputs = TotalMixOutputs()
        apply(&outputs, [
            ("/controlroom/mainout", Float32(0)),
            ("/controlroom/mainoutb", Float32(2)),
            ("/controlroom/phones1", Float32(8)),
            ("/output/0/name", "Main"),
            ("/output/2/name", "AN 3/4"),
            ("/output/8/name", "Phones 1"),
            ("/output/10/name", " adat 3/4 "),
        ])
        #expect(outputs.label(for: 0) == "MAIN OUT")          // name is redundant
        #expect(outputs.label(for: 2) == "SPEAKER B · AN 3/4")
        #expect(outputs.label(for: 8) == "PHONES 1")
        #expect(outputs.label(for: 10) == "ADAT 3/4")         // trimmed and uppercased
        #expect(outputs.label(for: 12) == "OUT 13")           // no name, no role
    }

    @Test("Phones slots 1–4 get their own role")
    func phonesSlots() {
        var outputs = TotalMixOutputs()
        apply(&outputs, [("/controlroom/phones3", Float32(14)), ("/controlroom/phones4", Float32(16))])
        #expect(outputs.label(for: 14) == "PHONES 3")
        #expect(outputs.label(for: 16) == "PHONES 4")
    }

    @Test("Missing names are detected so they can be requested from TotalMix")
    func missingNames() {
        var outputs = TotalMixOutputs()
        #expect(outputs.isMissingName(for: 4))
        outputs.apply(address: "/output/4/name", value: "SPDIF")
        #expect(!outputs.isMissingName(for: 4))
    }

    // MARK: Speaker B

    @Test("Speaker B switches the active monitor")
    func speakerB() {
        var outputs = TotalMixOutputs()
        apply(&outputs, [("/controlroom/mainoutb", Float32(2))])
        #expect(outputs.activeMonitorIndex == 0)
        apply(&outputs, [("/controlroom/speakerb", Float32(1))])
        #expect(outputs.activeMonitorIndex == 2)
    }

    @Test("Speaker B without an assigned output keeps Main as the active monitor")
    func speakerBUnassigned() {
        var outputs = TotalMixOutputs()
        apply(&outputs, [("/controlroom/speakerb", Float32(1))])
        #expect(outputs.activeMonitorIndex == 0)
    }

    @Test("With Main and Speaker B linked, only the audible one is shown")
    func linkedOnlyShowsActive() {
        var outputs = TotalMixOutputs()
        apply(&outputs, [
            ("/controlroom/mainoutb", Float32(2)),
            ("/controlroom/linkab", Float32(1)),
            ("/output/0/volume", Float32(-20)),
            ("/output/2/volume", Float32(-20)),
        ])
        #expect(outputs.apply(address: "/output/0/volume", value: Float32(-19))?.index == 0)
        #expect(outputs.apply(address: "/output/2/volume", value: Float32(-19)) == nil)

        apply(&outputs, [("/controlroom/speakerb", Float32(1))])
        #expect(outputs.apply(address: "/output/0/volume", value: Float32(-18)) == nil)
        #expect(outputs.apply(address: "/output/2/volume", value: Float32(-18))?.label == "SPEAKER B")
    }

    @Test("Without the link, both monitor faders are shown")
    func unlinkedShowsBoth() {
        var outputs = TotalMixOutputs()
        apply(&outputs, [
            ("/controlroom/mainoutb", Float32(2)),
            ("/output/0/volume", Float32(-20)),
            ("/output/2/volume", Float32(-20)),
        ])
        let b = outputs.apply(address: "/output/2/volume", value: Float32(-19))
        #expect(b?.label == "SPEAKER B")
        #expect(b?.isActiveMonitor == false)
    }

    // MARK: Dim and Mute

    /// The control room part of the state TotalMix sent in response to /sendall (captured from a real TotalMix FX 2.1).
    func capturedState() -> TotalMixOutputs {
        var outputs = TotalMixOutputs()
        apply(&outputs, [
            ("/output/0/volume", Float32(-10)), ("/output/0/name", "MAIN"), ("/output/0/mute", Float32(0)),
            ("/output/8/volume", Float32(-20)), ("/output/8/name", "Phones 1"), ("/output/8/mute", Float32(0)),
            ("/controlroom/linkab", Float32(1)), ("/controlroom/mainout", Float32(0)),
            ("/controlroom/mainoutb", Float32(-1)), ("/controlroom/phones1", Float32(8)),
            ("/controlroom/speakerb", Float32(0)), ("/controlroom/dim", Float32(0)),
            ("/controlroom/dimreduction", Float32(-20)),
        ])
        return outputs
    }

    @Test("The initial state from TotalMix doesn't show the HUD")
    func initialStateIsSilent() {
        var outputs = TotalMixOutputs()
        #expect(outputs.apply(address: "/controlroom/dim", value: Float32(0)) == nil)
        #expect(outputs.apply(address: "/output/0/mute", value: Float32(1)) == nil)
        #expect(outputs.mutes[0] == true)
    }

    @Test("Pressing Dim shows the lowered volume marked as dimmed, and releasing it clears the mark")
    func dim() throws {
        var outputs = capturedState()
        // As captured: TotalMix sends the lowered volume first, then the Dim state.
        let lowered = outputs.apply(address: "/output/0/volume", value: Float32(-30))
        #expect(lowered?.dbString == "-30.0 dB")
        let dimmedResult = outputs.apply(address: "/controlroom/dim", value: Float32(1))
        let dimmed = try #require(dimmedResult)
        #expect(dimmed.isDimmed)
        #expect(dimmed.dbString == "-30.0 dB")
        #expect(dimmed.label == "MAIN OUT")

        outputs.apply(address: "/output/0/volume", value: Float32(-10))
        let restoredResult = outputs.apply(address: "/controlroom/dim", value: Float32(0))
        let restored = try #require(restoredResult)
        #expect(!restored.isDimmed)
        #expect(restored.dbString == "-10.0 dB")
    }

    @Test("Dim only marks the active monitor, not the phones")
    func dimOnlyAffectsMonitor() {
        var outputs = capturedState()
        apply(&outputs, [("/controlroom/dim", Float32(1))])
        let phones = outputs.apply(address: "/output/8/volume", value: Float32(-15))
        #expect(phones?.label == "PHONES 1")
        #expect(phones?.isDimmed == false)
    }

    @Test("Muting and unmuting an output shows it")
    func mute() throws {
        var outputs = capturedState()
        let mutedResult = outputs.apply(address: "/output/0/mute", value: Float32(1))
        let muted = try #require(mutedResult)
        #expect(muted.isMuted)
        #expect(muted.label == "MAIN OUT")
        #expect(muted.dbString == "-10.0 dB")
        #expect(outputs.apply(address: "/output/0/mute", value: Float32(1)) == nil)   // repeat
        #expect(outputs.apply(address: "/output/0/mute", value: Float32(0))?.isMuted == false)
    }

    @Test("Turning a muted output keeps the mute mark")
    func volumeWhileMuted() {
        var outputs = capturedState()
        apply(&outputs, [("/output/8/mute", Float32(1))])
        let change = outputs.apply(address: "/output/8/volume", value: Float32(-12))
        #expect(change?.isMuted == true)
        #expect(change?.label == "PHONES 1")
    }

    @Test("Mute or Dim before any volume is known shows nothing")
    func noVolumeYet() {
        var outputs = TotalMixOutputs()
        apply(&outputs, [("/output/4/mute", Float32(0)), ("/controlroom/dim", Float32(0))])
        #expect(outputs.apply(address: "/output/4/mute", value: Float32(1)) == nil)
        #expect(outputs.apply(address: "/controlroom/dim", value: Float32(1)) == nil)
    }

    // MARK: Addresses and formatting

    @Test("Global OSC addresses are recognised")
    func globalAddresses() {
        #expect(TotalMixOutputs.isGlobalAddress("/output/0/volume"))
        #expect(TotalMixOutputs.isGlobalAddress("/controlroom/speakerb"))
        #expect(!TotalMixOutputs.isGlobalAddress("/1/mastervolumeVal"))
    }

    @Test("Volume addresses give their output index")
    func volumeIndex() {
        #expect(TotalMixOutputs.volumeIndex(of: "/output/6/volume") == 6)
        #expect(TotalMixOutputs.volumeIndex(of: "/output/6/name") == nil)
        #expect(TotalMixOutputs.volumeIndex(of: "/output/x/volume") == nil)
        #expect(TotalMixOutputs.volumeIndex(of: "/1/mastervolumeVal") == nil)
    }

    @Test("dB values are formatted like TotalMix",
          arguments: [
            (-27.44, "-27.4 dB"), (-27.46, "-27.5 dB"), (0, "0.0 dB"), (-0.04, "0.0 dB"),
            (6, "+6.0 dB"), (0.05, "+0.1 dB"), (-64.9, "-64.9 dB"), (-65, "-∞ dB"), (-100, "-∞ dB"),
          ])
    func format(db: Double, expected: String) {
        #expect(TotalMixOutputs.format(db: db) == expected)
    }
}
