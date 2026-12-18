import Testing
@testable import TM_OSC_HUD

@Suite("Legacy OSC volume")
struct LegacyVolumeTests {
    @Test("TotalMix 1.96 volume strings are parsed",
          arguments: [
            ("-27.4 dB", "-27.4 dB", -27.4),
            ("+6.0 dB", "+6.0 dB", 6.0),
            ("0.0 dB", "0.0 dB", 0.0),
            ("-27.4", "-27.4 dB", -27.4),
            (" -12.0 dB ", "-12.0 dB", -12.0),
            ("-oo", "-∞ dB", -100),
            ("-oo dB", "-∞ dB", -100),
            ("-∞ dB", "-∞ dB", -100),
          ])
    func parses(raw: String, display: String, db: Double) {
        #expect(LegacyVolume.parse(raw) == LegacyVolume(display: display, db: db))
    }

    @Test("Strings that aren't a volume are ignored", arguments: ["", "dB", "MAIN", "nan", "inf"])
    func rejectsGarbage(raw: String) {
        #expect(LegacyVolume.parse(raw) == nil)
    }
}

@Suite("Level meter")
struct SegmentedMeterTests {
    @Test("Lit segments follow the fader: off at the bottom, all lit at +6 dB",
          arguments: [(-100.0, 0), (-65.0, 0), (-64.5, 0), (-64.0, 1), (-30.0, 35), (0.0, 65), (6.0, 71), (20.0, 71)])
    func activeSegments(db: Double, expected: Int) {
        let meter = SegmentedMeterView(rawValue: db, theme: .classicBlue)
        #expect(meter.activeSegments == expected)
        #expect(meter.activeSegments <= meter.totalSegments)
    }
}
