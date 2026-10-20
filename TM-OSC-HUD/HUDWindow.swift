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
struct HUDContent {
    var dbValue: String
    var rawValue: Double
    var label: String

    static let placeholder = HUDContent(dbValue: "-∞ dB", rawValue: -100, label: "MAIN OUT")
}

class HUDController {
    private var window: DraggablePanel?
    private var hostingView: NSHostingView<HUDView>?
    private var timer: Timer?
    private var moveObserver: NSObjectProtocol?

    private var content = HUDContent.placeholder
    private var theme: HUDTheme = .classicBlue
    private var port: Int = 9001

    /// While pinned (settings window open) the HUD stays visible as a live preview.
    private var isPinned = false

    deinit {
        if let moveObserver { NotificationCenter.default.removeObserver(moveObserver) }
    }

    /// Shows new values and starts the fade-out timer.
    func show(_ content: HUDContent, theme: HUDTheme, port: Int) {
        self.content = content
        self.theme = theme
        self.port = port
        render()
        bringToFront()
        resetTimer()
    }

    /// Applies a new theme or port immediately. Shows the HUD briefly so the change is visible.
    func update(theme: HUDTheme, port: Int) {
        self.theme = theme
        self.port = port
        render()
        bringToFront()
        resetTimer()
    }

    /// Keeps the HUD on screen without fading, e.g. while the settings window is open.
    func setPinned(_ pinned: Bool) {
        isPinned = pinned
        if pinned {
            timer?.invalidate()
            render()
            bringToFront()
        } else {
            resetTimer()
        }
    }

    private func render() {
        if window == nil { setupWindow() }
        let view = HUDView(dbValue: content.dbValue, rawValue: content.rawValue, label: content.label,
                           theme: theme, port: port)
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
        window?.orderFrontRegardless()
        setOpaqueImmediately()
    }

    /// Sets full opacity, cancelling a fade-out that may be in progress.
    private func setOpaqueImmediately() {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            window?.animator().alphaValue = 1.0
        }
    }
    
    private func resetTimer(after delay: TimeInterval = 2.5) {
        timer?.invalidate()
        guard !isPinned else { return }
        timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.6
                self?.window?.animator().alphaValue = 0
            }, completionHandler: {
                // Remove the invisible panel so it doesn't block clicks on whatever is underneath.
                guard let window = self?.window, window.alphaValue == 0 else { return }
                window.orderOut(nil)
            })
        }
    }
    
    private func savePosition() {
        guard let window = window else { return }
        UserDefaults.standard.set(NSStringFromRect(window.frame), forKey: DefaultsKeys.hudFrame)
    }
    
    private func setupWindow() {
        var initialRect = NSRect(x: 0, y: 0, width: 340, height: 140)
        if let savedFrame = UserDefaults.standard.string(forKey: DefaultsKeys.hudFrame) {
            initialRect = NSRectFromString(savedFrame)
        }
        let panel = DraggablePanel(contentRect: initialRect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .mainMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isMovable = true
        // Keep the HUD visible while it's being grabbed; it fades again a while after the last move.
        panel.onMouseDown = { [weak self] in
            self?.setOpaqueImmediately()
            self?.resetTimer(after: 4)
        }
        moveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification, object: panel, queue: .main
        ) { [weak self] _ in
            self?.savePosition()
            self?.resetTimer(after: 4)
        }
        if UserDefaults.standard.string(forKey: DefaultsKeys.hudFrame) == nil { panel.center() }
        self.window = panel
    }
}
