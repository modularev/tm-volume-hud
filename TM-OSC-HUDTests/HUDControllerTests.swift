import AppKit
import Testing
@testable import TM_OSC_HUD

/// Tests the real HUD panel: that it appears, fades out on its own, stays while pinned,
/// and is placed on a connected screen. Uses short timings and a fake screen layout.
@Suite("HUD window", .serialized)
@MainActor
final class HUDControllerTests {
    let defaults: UserDefaults
    let suiteName = "TM-OSC-HUD-Tests.\(UUID().uuidString)"
    var screens: [NSRect] = [NSRect(x: 0, y: 0, width: 1512, height: 944)]
    var controllers: [HUDController] = []

    let content = HUDContent(dbValue: "-27.4 dB", rawValue: -27.4, label: "MAIN OUT")

    init() {
        defaults = UserDefaults(suiteName: suiteName)!
    }

    deinit {
        // Swift Testing may release the suite off the main thread; clean up the windows on main.
        nonisolated(unsafe) let controllers = controllers
        let suiteName = suiteName
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                controllers.forEach { $0.window?.orderOut(nil) }
                UserDefaults.standard.removePersistentDomain(forName: suiteName)
            }
        }
    }

    func makeHUD(display: TimeInterval = 0.3, afterDrag: TimeInterval = 0.6, fade: TimeInterval = 0.1) -> HUDController {
        let hud = HUDController(timing: .init(display: display, afterDrag: afterDrag, fade: fade),
                                defaults: defaults,
                                screenFrames: { [unowned self] in self.screens })
        controllers.append(hud)
        return hud
    }

    func show(_ hud: HUDController) {
        hud.show(content, theme: .classicBlue)
    }

    /// Polls until the condition holds, letting the main run loop process timers and animations.
    func waitUntil(timeout: Duration = .seconds(3), _ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    func sleep(_ seconds: Double) async {
        try? await Task.sleep(for: .milliseconds(Int(seconds * 1000)))
    }

    // MARK: Disappearing

    @Test("The HUD appears, then fades out and leaves the screen on its own")
    func hidesAutomatically() async {
        let hud = makeHUD()
        show(hud)
        #expect(hud.isVisible)
        #expect(hud.window?.alphaValue == 1)

        #expect(await waitUntil { hud.window?.isVisible == false })
        // Ordered out, not just transparent, so it can't block clicks.
        #expect(!hud.isVisible)
    }

    @Test("Turning the knob keeps the HUD up; it hides after the last change")
    func repeatedChangesExtendDisplay() async {
        let hud = makeHUD(display: 0.3, fade: 0.1)
        for step in 0..<5 {
            hud.show(HUDContent(dbValue: "-\(30 - step).0 dB", rawValue: Double(-30 + step), label: "MAIN OUT"),
                     theme: .classicBlue)
            await sleep(0.15)
        }
        // 0.75 s after the first change, well past one display period.
        #expect(hud.isVisible)
        #expect(hud.content.dbValue == "-26.0 dB")
        #expect(await waitUntil { !hud.isVisible })
    }

    @Test("A change during the fade-out brings the HUD back and it stays")
    func showDuringFadeCancelsHide() async throws {
        let hud = makeHUD(display: 0.5, fade: 0.5)
        show(hud)
        await sleep(0.75)  // halfway through the fade (0.5–1.0 s)
        #expect(try #require(hud.window).alphaValue < 1)
        show(hud)
        await sleep(0.35)  // past the end of the first fade, before the next one starts (1.25 s)
        #expect(hud.isVisible)
        #expect(hud.window?.alphaValue == 1)
        #expect(await waitUntil { !hud.isVisible })
    }

    @Test("The HUD comes back after it has fully hidden")
    func showsAgainAfterHiding() async {
        let hud = makeHUD()
        show(hud)
        #expect(await waitUntil { hud.window?.isVisible == false })
        show(hud)
        #expect(hud.isVisible)
        #expect(hud.window?.alphaValue == 1)
    }

    @Test("A theme change shows the HUD briefly, then it hides")
    func themeChangeHides() async {
        let hud = makeHUD()
        hud.update(theme: .dark)
        #expect(hud.isVisible)
        #expect(await waitUntil { !hud.isVisible })
    }

    // MARK: Pinning (settings preview)

    @Test("While pinned the HUD stays visible, and hides again after unpinning")
    func pinnedStaysVisible() async {
        let hud = makeHUD()
        hud.setPinned(true)
        #expect(hud.isVisible)
        show(hud)
        await sleep(0.8)
        #expect(hud.isVisible)

        hud.setPinned(false)
        #expect(await waitUntil { !hud.isVisible })
    }

    @Test("Pinning during the fade-out keeps the HUD visible")
    func pinDuringFade() async {
        let hud = makeHUD(display: 0.2, fade: 0.5)
        show(hud)
        await sleep(0.4)
        hud.setPinned(true)
        await sleep(0.6)
        #expect(hud.isVisible)
        #expect(hud.window?.alphaValue == 1)
    }

    @Test("Unpinning twice still hides the HUD")
    func unpinIsIdempotent() async {
        let hud = makeHUD()
        hud.setPinned(true)
        hud.setPinned(false)
        hud.setPinned(false)
        #expect(await waitUntil { !hud.isVisible })
    }

    // MARK: Position

    @Test("A saved position on a disconnected display is moved onto the screen")
    func offScreenSavedPositionIsRepaired() throws {
        let saved = "{{5000, 5000}, {340, 140}}"
        defaults.set(saved, forKey: DefaultsKeys.hudFrame)
        let hud = makeHUD()
        show(hud)
        let frame = try #require(hud.window?.frame)
        #expect(screens[0].contains(frame))
        // The fallback isn't saved, so the HUD can return when the display is reconnected.
        #expect(defaults.string(forKey: DefaultsKeys.hudFrame) == saved)
    }

    @Test("The HUD returns to the external display when it is connected again")
    func returnsToReconnectedScreen() async throws {
        let external = NSRect(x: 1512, y: 0, width: 2560, height: 1415)
        screens.append(external)
        defaults.set("{{3000, 800}, {340, 140}}", forKey: DefaultsKeys.hudFrame)
        let hud = makeHUD()

        show(hud)
        #expect(external.contains(try #require(hud.window?.frame)))
        #expect(await waitUntil { hud.window?.isVisible == false })

        screens.removeLast()   // display unplugged
        show(hud)
        #expect(screens[0].contains(try #require(hud.window?.frame)))
        #expect(await waitUntil { hud.window?.isVisible == false })

        screens.append(external)   // plugged in again
        show(hud)
        #expect(hud.window?.frame.origin == NSPoint(x: 3000, y: 800))
    }

    @Test("Unplugging a display while the HUD is visible moves it right away")
    func screenChangeWhileVisible() throws {
        let external = NSRect(x: 1512, y: 0, width: 2560, height: 1415)
        screens.append(external)
        defaults.set("{{3000, 800}, {340, 140}}", forKey: DefaultsKeys.hudFrame)
        let hud = makeHUD()
        show(hud)

        screens.removeLast()
        hud.screensChanged()
        #expect(screens[0].contains(try #require(hud.window?.frame)))
    }

    @Test("Moving the HUD saves the position and keeps it visible a little longer")
    func userMoveIsSaved() async throws {
        let hud = makeHUD(display: 0.2, afterDrag: 0.8, fade: 0.1)
        show(hud)
        let window = try #require(hud.window)
        window.setFrameOrigin(NSPoint(x: 120, y: 340))   // same notification as a drag

        let saved = HUDPlacement.savedFrame(from: defaults.string(forKey: DefaultsKeys.hudFrame))
        #expect(saved?.origin == NSPoint(x: 120, y: 340))

        await sleep(0.5)   // longer than `display`
        #expect(hud.isVisible)
        #expect(await waitUntil { !hud.isVisible })
    }

    @Test("A saved position is restored on the next launch")
    func restoresSavedPosition() throws {
        defaults.set("{{200, 300}, {340, 140}}", forKey: DefaultsKeys.hudFrame)
        let hud = makeHUD()
        show(hud)
        #expect(hud.window?.frame.origin == NSPoint(x: 200, y: 300))
    }

    @Test("Preset positions move the HUD on its screen and are remembered",
          arguments: HUDAnchor.allCases)
    func movesToPreset(anchor: HUDAnchor) throws {
        let hud = makeHUD()
        hud.move(to: anchor)
        let frame = try #require(hud.window?.frame)
        #expect(frame == HUDPlacement.frame(for: anchor, size: frame.size, on: screens[0]))
        #expect(HUDPlacement.savedFrame(from: defaults.string(forKey: DefaultsKeys.hudFrame)) == frame)
        #expect(hud.isVisible)
    }

    @Test("A preset uses the screen the HUD is on")
    func presetStaysOnCurrentScreen() throws {
        let external = NSRect(x: 1512, y: 0, width: 2560, height: 1415)
        screens.append(external)
        defaults.set("{{3000, 800}, {340, 140}}", forKey: DefaultsKeys.hudFrame)
        let hud = makeHUD()
        show(hud)
        hud.move(to: .bottomRight)
        let frame = try #require(hud.window?.frame)
        #expect(frame.maxX == external.maxX - HUDPlacement.margin)
        #expect(frame.minY == external.minY + HUDPlacement.margin)
    }

    @Test("Reset forgets the saved position and centers the HUD on the main screen")
    func resetPosition() throws {
        defaults.set("{{40, 40}, {340, 140}}", forKey: DefaultsKeys.hudFrame)
        let hud = makeHUD()
        show(hud)
        hud.resetPosition()
        let frame = try #require(hud.window?.frame)
        #expect(defaults.string(forKey: DefaultsKeys.hudFrame) == nil)
        #expect(frame.midX == screens[0].midX)
    }

    // MARK: Display time

    @Test("The display time can be changed while running")
    func displayDuration() async {
        let hud = makeHUD(display: 0.2)
        hud.timing.display = 1.0
        show(hud)
        await sleep(0.6)
        #expect(hud.isVisible)
        #expect(await waitUntil { !hud.isVisible })
    }

    // MARK: Clicks

    @Test("Clicks pass through the HUD, except while the settings preview pins it")
    func clickThrough() throws {
        let hud = makeHUD()
        show(hud)
        let window = try #require(hud.window)
        #expect(window.ignoresMouseEvents)
        hud.setPinned(true)
        #expect(!window.ignoresMouseEvents)
        hud.setPinned(false)
        #expect(window.ignoresMouseEvents)
    }

    @Test("A HUD first created by the settings preview can be dragged")
    func pinnedFromStartIsDraggable() throws {
        let hud = makeHUD()
        hud.setPinned(true)
        #expect(try #require(hud.window).ignoresMouseEvents == false)
    }

    // MARK: Window setup

    @Test("The panel shows on every Space, over full-screen apps, and regardless of the active app")
    func panelConfiguration() throws {
        let hud = makeHUD()
        show(hud)
        let window = try #require(hud.window)
        #expect(window.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(window.collectionBehavior.contains(.fullScreenAuxiliary))
        #expect(!window.hidesOnDeactivate)
        #expect(!window.canBecomeKey)
        #expect(window.level >= .mainMenu)
    }
}
