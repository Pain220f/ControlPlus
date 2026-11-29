// Draws the Control+ app icon (a glowing sun on a deep blue rounded square) and writes
// Resources/AppIcon.icns. Run from the repo root:  swift scripts/make-icon.swift
import AppKit

let canvas: CGFloat = 1024

func drawIcon(in ctx: CGContext) {
    // macOS icon grid: 824 pt rounded square centred on a 1024 canvas.
    let inset: CGFloat = 100
    let tile = CGRect(x: inset, y: inset, width: canvas - inset * 2, height: canvas - inset * 2)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)
    let space = CGColorSpaceCreateDeviceRGB()

    // Soft drop shadow under the tile.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: CGColor(gray: 0, alpha: 0.35))
    ctx.addPath(tilePath)
    ctx.setFillColor(CGColor(red: 0.08, green: 0.10, blue: 0.22, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    // Background: deep blue gradient.
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()
    let background = CGGradient(colorsSpace: space, colors: [
        CGColor(red: 0.20, green: 0.27, blue: 0.62, alpha: 1),
        CGColor(red: 0.07, green: 0.09, blue: 0.24, alpha: 1),
    ] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(background, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])

    let center = CGPoint(x: canvas / 2, y: canvas / 2)

    // Warm glow behind the sun.
    let glow = CGGradient(colorsSpace: space, colors: [
        CGColor(red: 1.0, green: 0.78, blue: 0.30, alpha: 0.55),
        CGColor(red: 1.0, green: 0.60, blue: 0.20, alpha: 0.0),
    ] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(glow, startCenter: center, startRadius: 0, endCenter: center, endRadius: 400, options: [])

    let sunFill = CGGradient(colorsSpace: space, colors: [
        CGColor(red: 1.0, green: 0.93, blue: 0.55, alpha: 1),
        CGColor(red: 1.0, green: 0.66, blue: 0.18, alpha: 1),
    ] as CFArray, locations: [0, 1])!

    // Rays: 8 rounded capsules.
    ctx.saveGState()
    ctx.setLineCap(.round)
    ctx.setLineWidth(52)
    ctx.setStrokeColor(CGColor(red: 1.0, green: 0.80, blue: 0.32, alpha: 1))
    for i in 0..<8 {
        let angle = CGFloat(i) * .pi / 4
        let inner: CGFloat = 215, outer: CGFloat = 300
        ctx.move(to: CGPoint(x: center.x + cos(angle) * inner, y: center.y + sin(angle) * inner))
        ctx.addLine(to: CGPoint(x: center.x + cos(angle) * outer, y: center.y + sin(angle) * outer))
    }
    ctx.strokePath()
    ctx.restoreGState()

    // Sun disc.
    let radius: CGFloat = 158
    ctx.saveGState()
    ctx.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    ctx.clip()
    ctx.drawLinearGradient(sunFill, start: CGPoint(x: center.x, y: center.y + radius),
                           end: CGPoint(x: center.x, y: center.y - radius), options: [])
    ctx.restoreGState()

    // Subtle top highlight on the tile.
    let sheen = CGGradient(colorsSpace: space, colors: [
        CGColor(gray: 1, alpha: 0.10),
        CGColor(gray: 1, alpha: 0.0),
    ] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(sheen, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.midY), options: [])
    ctx.restoreGState()
}

func png(size: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    ctx.imageInterpolation = .high
    let cg = ctx.cgContext
    let scale = CGFloat(size) / canvas
    cg.scaleBy(x: scale, y: scale)
    drawIcon(in: cg)
    ctx.flushGraphics()
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: iconset)
try! fm.createDirectory(at: iconset, withIntermediateDirectories: true)

for base in [16, 32, 128, 256, 512] {
    try! png(size: base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try! png(size: base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
try! png(size: 1024).write(to: URL(fileURLWithPath: "Resources/AppIcon.png"))

let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try! task.run()
task.waitUntilExit()
try? fm.removeItem(at: iconset)
print(task.terminationStatus == 0 ? "Wrote Resources/AppIcon.icns" : "iconutil failed")
