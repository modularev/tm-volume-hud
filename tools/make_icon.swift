// Renders the TM-OSC-HUD app icon (1024×1024 PNG): a volume knob with an LED ring, in the HUD's Pro style.
// Usage: swift tools/make_icon.swift icon.png, then scale it into TM-OSC-HUD/Assets.xcassets/AppIcon.appiconset
// (e.g. `sips -z 512 512 icon.png --out icon_512.png` for each size listed in its Contents.json).
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let out = CommandLine.arguments[1]
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [r, g, b, a])!
}
func gray(_ w: CGFloat, _ a: CGFloat = 1) -> CGColor { rgb(w, w, w, a) }

let orange = rgb(0.93, 0.74, 0.35)       // HUDTheme.proOrange foreground
let hot = rgb(1.0, 0.6, 0.0)              // warning
let center = CGPoint(x: 512, y: 512)

// macOS icon grid: 824×824 body centered on the 1024 canvas.
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)

// Drop shadow under the body.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: gray(0, 0.45))
ctx.addPath(bodyPath)
ctx.setFillColor(gray(0.15))
ctx.fillPath()
ctx.restoreGState()

// Body: dark graphite gradient, like the HUD's Pro background.
ctx.saveGState()
ctx.addPath(bodyPath)
ctx.clip()
let bg = CGGradient(colorsSpace: space, colors: [gray(0.30), gray(0.13)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
// Subtle top highlight.
let sheen = CGGradient(colorsSpace: space, colors: [gray(1, 0.10), gray(1, 0)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(sheen, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 600), options: [])
ctx.restoreGState()

// Inner rim of the body.
ctx.addPath(CGPath(roundedRect: body.insetBy(dx: 2, dy: 2), cornerWidth: 183, cornerHeight: 183, transform: nil))
ctx.setStrokeColor(gray(1, 0.12))
ctx.setLineWidth(4)
ctx.strokePath()

// LED ring: 270° from bottom left, clockwise to bottom right. 70% lit, the top end in the warning color.
let segments = 25
let lit = 18
let startAngle: CGFloat = 225, sweep: CGFloat = 270
let ringInner: CGFloat = 268, ringOuter: CGFloat = 330
for i in 0..<segments {
    let angle = (startAngle - sweep * CGFloat(i) / CGFloat(segments - 1)) * .pi / 180
    let isLit = i < lit
    let color: CGColor = isLit ? (i >= lit - 3 ? hot : orange) : gray(1, 0.13)
    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y)
    ctx.rotate(by: angle)
    let bar = CGRect(x: ringInner, y: -11, width: ringOuter - ringInner, height: 22)
    if isLit { ctx.setShadow(offset: .zero, blur: 18, color: rgb(1, 0.7, 0.3, 0.55)) }
    ctx.addPath(CGPath(roundedRect: bar, cornerWidth: 6, cornerHeight: 6, transform: nil))
    ctx.setFillColor(color)
    ctx.fillPath()
    ctx.restoreGState()
}

// Knob: shadow, metallic body, and a lighter top face.
let knobRadius: CGFloat = 205
let knobRect = CGRect(x: center.x - knobRadius, y: center.y - knobRadius, width: knobRadius * 2, height: knobRadius * 2)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -16), blur: 30, color: gray(0, 0.6))
ctx.addEllipse(in: knobRect)
ctx.setFillColor(gray(0.12))
ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addEllipse(in: knobRect)
ctx.clip()
let knobGradient = CGGradient(colorsSpace: space, colors: [gray(0.42), gray(0.16)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(knobGradient, start: CGPoint(x: 512, y: 512 + knobRadius), end: CGPoint(x: 512, y: 512 - knobRadius), options: [])
ctx.restoreGState()

let faceRadius: CGFloat = 170
let faceRect = CGRect(x: center.x - faceRadius, y: center.y - faceRadius, width: faceRadius * 2, height: faceRadius * 2)
ctx.saveGState()
ctx.addEllipse(in: faceRect)
ctx.clip()
let face = CGGradient(colorsSpace: space, colors: [gray(0.24), gray(0.30)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(face, start: CGPoint(x: 512, y: 512 + faceRadius), end: CGPoint(x: 512, y: 512 - faceRadius), options: [])
ctx.restoreGState()
ctx.addEllipse(in: faceRect)
ctx.setStrokeColor(gray(1, 0.10))
ctx.setLineWidth(3)
ctx.strokePath()

// Indicator line pointing at the last lit segment.
let indicatorAngle = (startAngle - sweep * CGFloat(lit - 1) / CGFloat(segments - 1)) * .pi / 180
ctx.saveGState()
ctx.translateBy(x: center.x, y: center.y)
ctx.rotate(by: indicatorAngle)
ctx.setShadow(offset: .zero, blur: 14, color: rgb(1, 0.7, 0.3, 0.6))
ctx.addPath(CGPath(roundedRect: CGRect(x: 70, y: -13, width: 90, height: 26), cornerWidth: 13, cornerHeight: 13, transform: nil))
ctx.setFillColor(orange)
ctx.fillPath()
ctx.restoreGState()

let image = ctx.makeImage()!
let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out) as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, image, nil)
CGImageDestinationFinalize(dest)
print("wrote \(out)")
