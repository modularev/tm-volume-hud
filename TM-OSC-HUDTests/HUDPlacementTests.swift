import AppKit
import Testing
@testable import TM_OSC_HUD

/// Where the HUD ends up for saved positions and screen layouts, without opening windows.
@Suite("HUD placement")
struct HUDPlacementTests {
    let size = NSSize(width: 340, height: 140)
    /// A laptop screen below the menu bar, and an external display to its right.
    let laptop = NSRect(x: 0, y: 0, width: 1512, height: 944)
    let external = NSRect(x: 1512, y: -200, width: 2560, height: 1415)

    func isInside(_ rect: NSRect, _ screen: NSRect) -> Bool {
        screen.contains(rect)
    }

    @Test("No saved position centers the HUD on the main screen")
    func defaultIsCentered() {
        let frame = HUDPlacement.frame(preferred: nil, size: size, screens: [laptop, external])
        #expect(frame.size == size)
        #expect(frame.midX == laptop.midX)
        #expect(abs(frame.midY - laptop.midY) <= 1)
    }

    @Test("A saved position on screen is kept exactly")
    func keepsValidPosition() {
        let saved = NSRect(x: 100, y: 600, width: 340, height: 140)
        let frame = HUDPlacement.frame(preferred: saved, size: size, screens: [laptop])
        #expect(frame == saved)
    }

    @Test("A saved position on the external display is kept while it is connected")
    func keepsSecondScreenPosition() {
        let saved = NSRect(x: 3000, y: 900, width: 340, height: 140)
        let frame = HUDPlacement.frame(preferred: saved, size: size, screens: [laptop, external])
        #expect(frame == saved)
    }

    @Test("Unplugging the display the HUD was on brings it back to the main screen")
    func disconnectedScreenFallsBack() {
        let saved = NSRect(x: 3000, y: 900, width: 340, height: 140)
        let frame = HUDPlacement.frame(preferred: saved, size: size, screens: [laptop])
        #expect(isInside(frame, laptop))
    }

    @Test("A HUD hanging off an edge is pulled fully onto that screen",
          arguments: [
            NSPoint(x: -200, y: 300),    // off the left
            NSPoint(x: 1400, y: 300),    // across the right edge into nothing below the external screen
            NSPoint(x: 600, y: 900),     // under the menu bar
            NSPoint(x: 600, y: -100),    // below the Dock
          ])
    func partiallyOffScreenIsClamped(origin: NSPoint) {
        let saved = NSRect(origin: origin, size: size)
        let frame = HUDPlacement.frame(preferred: saved, size: size, screens: [laptop])
        #expect(isInside(frame, laptop))
        #expect(frame.size == size)
    }

    @Test("A HUD straddling two screens goes to the one showing most of it")
    func straddlingPicksLargestOverlap() {
        // 300 of 340 points are on the external display.
        let saved = NSRect(x: laptop.maxX - 40, y: 500, width: 340, height: 140)
        let frame = HUDPlacement.frame(preferred: saved, size: size, screens: [laptop, external])
        #expect(isInside(frame, external))
    }

    @Test("A HUD bigger than the screen is pinned to its top left")
    func largerThanScreen() {
        let tiny = NSRect(x: 0, y: 0, width: 200, height: 100)
        let frame = HUDPlacement.frame(preferred: NSRect(x: 50, y: 50, width: 340, height: 140),
                                       size: size, screens: [tiny])
        #expect(frame.minX == tiny.minX)
        #expect(frame.maxY == tiny.maxY)
    }

    @Test("A changed HUD size is clamped with the new size")
    func usesCurrentSize() {
        let saved = NSRect(x: 1512 - 340, y: 100, width: 340, height: 140)
        let bigger = NSSize(width: 420, height: 160)
        let frame = HUDPlacement.frame(preferred: saved, size: bigger, screens: [laptop])
        #expect(frame.size == bigger)
        #expect(isInside(frame, laptop))
    }

    @Test("No screens at all doesn't crash and keeps the saved origin")
    func noScreens() {
        let saved = NSRect(x: 10, y: 20, width: 340, height: 140)
        #expect(HUDPlacement.frame(preferred: saved, size: size, screens: []).origin == saved.origin)
    }

    @Test("Preset positions sit inside the screen, a margin away from the edges", arguments: HUDAnchor.allCases)
    func presets(anchor: HUDAnchor) {
        let frame = HUDPlacement.frame(for: anchor, size: size, on: external)
        let inset = external.insetBy(dx: HUDPlacement.margin, dy: HUDPlacement.margin)
        #expect(inset.contains(frame))
        #expect(frame.size == size)
    }

    @Test("Preset positions land where their names say")
    func presetCorners() {
        let m = HUDPlacement.margin
        let topLeft = HUDPlacement.frame(for: .topLeft, size: size, on: laptop)
        #expect(topLeft.minX == laptop.minX + m && topLeft.maxY == laptop.maxY - m)
        let bottomRight = HUDPlacement.frame(for: .bottomRight, size: size, on: laptop)
        #expect(bottomRight.maxX == laptop.maxX - m && bottomRight.minY == laptop.minY + m)
        let bottom = HUDPlacement.frame(for: .bottom, size: size, on: laptop)
        #expect(bottom.midX == laptop.midX && bottom.minY == laptop.minY + m)
    }

    @Test("Saved frame strings are parsed, garbage is ignored",
          arguments: [
            ("{{100, 200}, {340, 140}}", NSRect(x: 100, y: 200, width: 340, height: 140) as NSRect?),
            ("{{-1600, 300}, {340, 140}}", NSRect(x: -1600, y: 300, width: 340, height: 140)),
            ("", nil),
            ("not a rect", nil),
            ("{{0, 0}, {0, 0}}", nil),
          ])
    func parsesSavedFrame(string: String, expected: NSRect?) {
        #expect(HUDPlacement.savedFrame(from: string) == expected)
    }

    @Test("Missing saved frame is nil")
    func missingSavedFrame() {
        #expect(HUDPlacement.savedFrame(from: nil) == nil)
    }
}
