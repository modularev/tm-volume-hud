import AppKit

/// Preset HUD positions offered in the settings.
enum HUDAnchor: String, CaseIterable, Identifiable {
    case center, top, bottom, topLeft, topRight, bottomLeft, bottomRight

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .center: return "Center"
        case .top: return "Top Center"
        case .bottom: return "Bottom Center"
        case .topLeft: return "Top Left"
        case .topRight: return "Top Right"
        case .bottomLeft: return "Bottom Left"
        case .bottomRight: return "Bottom Right"
        }
    }
}

/// Decides where the HUD goes, so it always ends up fully visible on a connected screen.
///
/// The user's saved position is kept as a preference and re-applied each time the HUD appears:
/// if that screen is unplugged the HUD falls back to the main screen, and when the screen is
/// connected again the HUD returns to where the user put it.
enum HUDPlacement {
    /// Parses a frame saved with `NSStringFromRect`. Returns nil for missing, malformed or empty values
    /// (`NSRectFromString` silently returns a zero rect for garbage, which would pin the HUD to a corner).
    static func savedFrame(from string: String?) -> NSRect? {
        guard let string, !string.isEmpty else { return nil }
        let rect = NSRectFromString(string)
        let values = [rect.origin.x, rect.origin.y, rect.width, rect.height]
        guard values.allSatisfy(\.isFinite), rect.width > 0, rect.height > 0 else { return nil }
        return rect
    }

    /// The frame to show the HUD at.
    ///
    /// - Parameters:
    ///   - preferred: Where the user last put the HUD (its origin is used), or nil for the default position.
    ///   - size: The HUD's current size.
    ///   - screens: Visible frames of all connected screens, main screen first (as `NSScreen.screens`).
    static func frame(preferred: NSRect?, size: NSSize, screens: [NSRect]) -> NSRect {
        guard let main = screens.first else {
            return NSRect(origin: preferred?.origin ?? .zero, size: size)
        }
        if let preferred {
            let proposed = NSRect(origin: preferred.origin, size: size)
            // A HUD that is entirely off-screen gets the default spot.
            if let screen = screen(showing: proposed, in: screens) {
                return clamp(proposed, into: screen)
            }
        }
        return defaultFrame(size: size, on: main)
    }

    /// The screen showing most of the rect, or nil if it's on none of them.
    static func screen(showing rect: NSRect, in screens: [NSRect]) -> NSRect? {
        let best = screens.max { overlap($0, rect) < overlap($1, rect) }
        guard let best, overlap(best, rect) > 0 else { return nil }
        return best
    }

    /// Distance from the screen edges for the preset positions.
    static let margin: CGFloat = 24

    /// A preset position on the given screen.
    static func frame(for anchor: HUDAnchor, size: NSSize, on screen: NSRect) -> NSRect {
        let left = screen.minX + margin
        let right = screen.maxX - margin - size.width
        let centerX = (screen.midX - size.width / 2).rounded()
        let top = screen.maxY - margin - size.height
        let bottom = screen.minY + margin
        let centerY = (screen.midY - size.height / 2).rounded()

        let origin: NSPoint
        switch anchor {
        case .center: origin = NSPoint(x: centerX, y: centerY)
        case .top: origin = NSPoint(x: centerX, y: top)
        case .bottom: origin = NSPoint(x: centerX, y: bottom)
        case .topLeft: origin = NSPoint(x: left, y: top)
        case .topRight: origin = NSPoint(x: right, y: top)
        case .bottomLeft: origin = NSPoint(x: left, y: bottom)
        case .bottomRight: origin = NSPoint(x: right, y: bottom)
        }
        return clamp(NSRect(origin: origin, size: size), into: screen)
    }

    /// Centered on the screen.
    static func defaultFrame(size: NSSize, on screen: NSRect) -> NSRect {
        let origin = NSPoint(x: (screen.midX - size.width / 2).rounded(),
                             y: (screen.midY - size.height / 2).rounded())
        return clamp(NSRect(origin: origin, size: size), into: screen)
    }

    /// Moves the rect so it lies completely inside the screen. A rect larger than the screen is pinned to its top left.
    static func clamp(_ rect: NSRect, into screen: NSRect) -> NSRect {
        var origin = rect.origin
        origin.x = max(screen.minX, min(origin.x, screen.maxX - rect.width))
        origin.y = min(screen.maxY - rect.height, max(origin.y, screen.minY))
        if rect.height > screen.height { origin.y = screen.maxY - rect.height }
        return NSRect(origin: origin, size: rect.size)
    }

    private static func overlap(_ a: NSRect, _ b: NSRect) -> CGFloat {
        let intersection = a.intersection(b)
        return intersection.isNull ? 0 : intersection.width * intersection.height
    }
}
