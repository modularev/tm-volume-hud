import SwiftUI
import AppKit

/// Borderless panel that can be dragged anywhere.
///
/// `isMovableByWindowBackground` doesn't work reliably here because the SwiftUI hosting view
/// swallows the mouse-down, so the drag is started explicitly from the window's event stream.
class DraggablePanel: NSPanel {
    var onMouseDown: (() -> Void)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown {
            onMouseDown?()
            // Hands the drag to the window server. Returns immediately; mouse-up may not be delivered,
            // so position saving happens in response to the window's move notification instead.
            performDrag(with: event)
            return
        }
        super.sendEvent(event)
    }
}

/// What the HUD currently displays, kept so it can be re-rendered (e.g. after a theme change).
struct HUDContent: Equatable {
    var dbValue: String
    var rawValue: Double
    var label: String
    var isMuted = false
    var isDimmed = false

    static let placeholder = HUDContent(dbValue: "-∞ dB", rawValue: -100, label: "MAIN OUT")
}

class HUDController {
    struct Timing {
        /// How long the HUD stays fully visible after the last change.
        var display: TimeInterval = 2.5
        /// How long it stays after being grabbed or moved.
        var afterDrag: TimeInterval = 4
        /// Length of the fade-out.
        var fade: TimeInterval = 0.6
    }

    private(set) var window: DraggablePanel?
    private var hostingView: NSHostingView<HUDView>?
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    private(set) var content = HUDContent.placeholder
    private var theme: HUDTheme = .classicBlue

    /// Can be changed at any time; applies from the next change shown.
    var timing: Timing
    private let defaults: UserDefaults
    private let screenFrames: () -> [NSRect]

    /// While pinned (settings window in front) the HUD stays visible as a live preview and can be dragged.
    /// Otherwise it lets clicks pass through to whatever is underneath.
    private(set) var isPinned = false

    /// Bumped whenever the HUD is made opaque again, so a fade that was already running
    /// doesn't remove the window when it completes.
    private var fadeGeneration = 0

    /// True while the HUD is moved by code, so only moves made by the user are saved.
    private var isPositioning = false

    init(timing: Timing = Timing(),
         defaults: UserDefaults = .standard,
         screenFrames: @escaping () -> [NSRect] = { NSScreen.screens.map(\.visibleFrame) }) {
        self.timing = timing
        self.defaults = defaults
        self.screenFrames = screenFrames
    }

    deinit {
        timer?.invalidate()
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    /// True while the HUD is on screen and not completely faded out.
    var isVisible: Bool {
        guard let window else { return false }
        return window.isVisible && window.alphaValue > 0
    }

    /// Shows new values and starts the fade-out timer.
    func show(_ content: HUDContent, theme: HUDTheme) {
        self.content = content
        self.theme = theme
        render()
        bringToFront()
        scheduleFade(after: timing.display)
    }

    /// Applies a new theme immediately. Shows the HUD briefly so the change is visible.
    func update(theme: HUDTheme) {
        show(content, theme: theme)
    }

    /// Keeps the HUD on screen without fading, e.g. while the settings window is in front.
    func setPinned(_ pinned: Bool) {
        guard pinned != isPinned else { return }
        isPinned = pinned
        window?.ignoresMouseEvents = !pinned
        if pinned {
            timer?.invalidate()
            timer = nil
            render()
            bringToFront()
        } else {
            scheduleFade(after: timing.display)
        }
    }

    /// Re-checks the position against the connected screens, e.g. after a display was unplugged.
    func screensChanged() {
        guard let window, window.isVisible else { return }
        applyPlacement()
    }

    /// Moves the HUD to a preset position on the screen it's on, and remembers it.
    func move(to anchor: HUDAnchor) {
        render()
        guard let window else { return }
        window.layoutIfNeeded()
        let screens = screenFrames()
        guard let screen = HUDPlacement.screen(showing: window.frame, in: screens) ?? screens.first else { return }
        let frame = HUDPlacement.frame(for: anchor, size: window.frame.size, on: screen)
        isPositioning = true
        window.setFrameOrigin(frame.origin)
        isPositioning = false
        defaults.set(NSStringFromRect(frame), forKey: DefaultsKeys.hudFrame)
        bringToFront()
        scheduleFade(after: timing.afterDrag)
    }

    /// Forgets the saved position and centers the HUD on the main screen.
    func resetPosition() {
        defaults.removeObject(forKey: DefaultsKeys.hudFrame)
        render()
        guard let window else { return }
        window.layoutIfNeeded()
        applyPlacement()
        bringToFront()
        scheduleFade(after: timing.afterDrag)
    }

    // MARK: Rendering

    private func render() {
        if window == nil { setupWindow() }
        let view = HUDView(content: content, theme: theme)
        // Update the existing hosting view rather than replacing it, so a drag in progress isn't interrupted.
        if let hostingView {
            hostingView.rootView = view
        } else {
            let hostingView = NSHostingView(rootView: view)
            window?.contentView = hostingView
            self.hostingView = hostingView
        }
    }

    private func bringToFront() {
        guard let window else { return }
        if !window.isVisible {
            // Size the window to its content first, so it's clamped with its real size.
            window.layoutIfNeeded()
            applyPlacement()
        }
        window.orderFrontRegardless()
        setOpaqueImmediately()
    }

    /// Sets full opacity, cancelling a fade-out that may be in progress.
    private func setOpaqueImmediately() {
        fadeGeneration += 1
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            window?.animator().alphaValue = 1.0
        }
    }

    // MARK: Fading

    private func scheduleFade(after delay: TimeInterval) {
        timer?.invalidate()
        timer = nil
        guard !isPinned else { return }
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.fadeOut() }
        }
        // Common modes, so the HUD also fades while the menu bar menu is open or during a drag.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func fadeOut() {
        guard let window, !isPinned else { return }
        fadeGeneration += 1
        let generation = fadeGeneration
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = timing.fade
            window.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                // Shown again while fading: leave it on screen.
                guard let self, self.fadeGeneration == generation else { return }
                // Remove the invisible panel so it doesn't block clicks on whatever is underneath.
                window.orderOut(nil)
            }
        })
    }

    // MARK: Position

    /// Puts the HUD at the user's saved position, moved onto a connected screen if needed.
    private func applyPlacement() {
        guard let window else { return }
        let preferred = HUDPlacement.savedFrame(from: defaults.string(forKey: DefaultsKeys.hudFrame))
        let frame = HUDPlacement.frame(preferred: preferred, size: window.frame.size, screens: screenFrames())
        guard frame.origin != window.frame.origin else { return }
        isPositioning = true
        window.setFrameOrigin(frame.origin)
        isPositioning = false
    }

    private func windowDidMove() {
        // Don't overwrite the user's position with a fallback chosen because a screen is missing.
        guard !isPositioning, let window else { return }
        defaults.set(NSStringFromRect(window.frame), forKey: DefaultsKeys.hudFrame)
        // Keep the HUD visible for a while after it was moved.
        if window.isVisible { scheduleFade(after: timing.afterDrag) }
    }

    private func setupWindow() {
        let panel = DraggablePanel(contentRect: NSRect(x: 0, y: 0, width: 340, height: 140),
                                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .mainMenu
        // Also show over full-screen apps, and stay out of Mission Control and window cycling.
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        // NSPanel hides itself when its app deactivates; a HUD must not depend on which app is active.
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isMovable = true
        panel.ignoresMouseEvents = !isPinned
        // Keep the HUD visible while it's being grabbed; it fades again a while after the last move.
        panel.onMouseDown = { [weak self] in
            guard let self else { return }
            self.setOpaqueImmediately()
            self.scheduleFade(after: self.timing.afterDrag)
        }
        // Delivered synchronously (queue: nil), so programmatic moves are recognised by `isPositioning`.
        observers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification, object: panel, queue: nil
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.windowDidMove() }
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        })
        self.window = panel
    }
}
