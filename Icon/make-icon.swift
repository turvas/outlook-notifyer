// Draws the app icon (yellow bell in front of a blue calendar) as a 1024×1024 PNG.
// Usage: swift Icon/make-icon.swift <output.png>   (Icon/make-icon.sh builds AppIcon.icns from it)
import AppKit

let size = 1024
let out = CommandLine.arguments.dropFirst().first ?? "AppIcon.png"
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
// Work in top-left coordinates, like a design tool
ctx.translateBy(x: 0, y: CGFloat(size))
ctx.scaleBy(x: 1, y: -1)

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
func linear(_ colors: [CGColor], in path: CGPath, from: CGPoint, to: CGPoint) {
    ctx.saveGState()
    ctx.addPath(path); ctx.clip()
    let g = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!
    ctx.drawLinearGradient(g, start: from, end: to, options: [])
    ctx.restoreGState()
}

// MARK: Calendar (blue)
// Full-bleed: macOS masks the icon to its rounded-square shape itself. Artwork that doesn't fill
// the square is shown shrunk on a grey tile on macOS 26.
let cal = CGRect(x: 0, y: 0, width: size, height: size)
let calPath = CGPath(rect: cal, transform: nil)

linear([rgb(0x4A90F5), rgb(0x1E56C8)], in: calPath, from: CGPoint(x: 0, y: cal.minY), to: CGPoint(x: 0, y: cal.maxY))

// Header band
ctx.saveGState()
ctx.addPath(calPath); ctx.clip()
ctx.setFillColor(rgb(0x123A8F)); ctx.fill(CGRect(x: cal.minX, y: cal.minY, width: cal.width, height: 290))
ctx.restoreGState()

// Day grid
ctx.setFillColor(rgb(0xFFFFFF, 0.22))
for row in 0..<4 {
    for col in 0..<5 {
        let r = CGRect(x: 172 + CGFloat(col) * 140, y: 420 + CGFloat(row) * 118, width: 100, height: 82)
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: 18, cornerHeight: 18, transform: nil))
    }
}
ctx.fillPath()

// Binder rings
for x in [318.0, 650.0] {
    let ring = CGRect(x: x, y: 110, width: 56, height: 150)
    let p = CGPath(roundedRect: ring, cornerWidth: 28, cornerHeight: 28, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 6), blur: 10, color: rgb(0x000000, 0.4))
    ctx.addPath(p); ctx.setFillColor(rgb(0xE8EEF7)); ctx.fillPath()
    ctx.restoreGState()
    linear([rgb(0xFFFFFF), rgb(0xB9C6DA)], in: p, from: CGPoint(x: x, y: 0), to: CGPoint(x: x + 56, y: 0))
}

// MARK: Bell (yellow)
let cx: CGFloat = 512
let bell = CGMutablePath()
bell.move(to: CGPoint(x: cx, y: 360))
bell.addCurve(to: CGPoint(x: cx + 175, y: 530), control1: CGPoint(x: cx + 105, y: 360), control2: CGPoint(x: cx + 175, y: 425))
bell.addLine(to: CGPoint(x: cx + 190, y: 690))
bell.addCurve(to: CGPoint(x: cx + 265, y: 775), control1: CGPoint(x: cx + 195, y: 740), control2: CGPoint(x: cx + 230, y: 762))
bell.addLine(to: CGPoint(x: cx - 265, y: 775))
bell.addCurve(to: CGPoint(x: cx - 190, y: 690), control1: CGPoint(x: cx - 230, y: 762), control2: CGPoint(x: cx - 195, y: 740))
bell.addLine(to: CGPoint(x: cx - 175, y: 530))
bell.addCurve(to: CGPoint(x: cx, y: 360), control1: CGPoint(x: cx - 175, y: 425), control2: CGPoint(x: cx - 105, y: 360))
bell.closeSubpath()
bell.addPath(CGPath(roundedRect: CGRect(x: cx - 285, y: 760, width: 570, height: 62), cornerWidth: 31, cornerHeight: 31, transform: nil))
let knob = CGPath(ellipseIn: CGRect(x: cx - 42, y: 296, width: 84, height: 84), transform: nil)
let clapper = CGPath(ellipseIn: CGRect(x: cx - 58, y: 800, width: 116, height: 116), transform: nil)

// One outline around the whole bell, so the stroke doesn't cross where the parts overlap
let bellAll = bell.union(knob).union(clapper)

// Shadow under the whole bell, then fills and outline
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 22), blur: 36, color: rgb(0x0A1E55, 0.55))
ctx.addPath(bellAll); ctx.setFillColor(rgb(0xF5B400)); ctx.fillPath()
ctx.restoreGState()
for p in [clapper, knob] as [CGPath] {
    linear([rgb(0xF2A900), rgb(0xC77F00)], in: p, from: CGPoint(x: 0, y: p.boundingBox.minY), to: CGPoint(x: 0, y: p.boundingBox.maxY))
}
linear([rgb(0xFFE36E), rgb(0xFFC81E), rgb(0xF3A600)], in: bell, from: CGPoint(x: cx - 220, y: 360), to: CGPoint(x: cx + 260, y: 820))

// Highlight on the left of the dome
let shine = CGMutablePath()
shine.move(to: CGPoint(x: cx - 60, y: 410))
shine.addCurve(to: CGPoint(x: cx - 125, y: 650), control1: CGPoint(x: cx - 130, y: 430), control2: CGPoint(x: cx - 135, y: 520))
shine.addCurve(to: CGPoint(x: cx - 95, y: 650), control1: CGPoint(x: cx - 120, y: 660), control2: CGPoint(x: cx - 100, y: 660))
shine.addCurve(to: CGPoint(x: cx - 60, y: 410), control1: CGPoint(x: cx - 95, y: 520), control2: CGPoint(x: cx - 85, y: 440))
ctx.addPath(shine); ctx.setFillColor(rgb(0xFFFFFF, 0.45)); ctx.fillPath()

// Subtle line where the dome meets the rim
ctx.move(to: CGPoint(x: cx - 250, y: 762)); ctx.addLine(to: CGPoint(x: cx + 250, y: 762))
ctx.setStrokeColor(rgb(0xA96A00, 0.55)); ctx.setLineWidth(6); ctx.setLineCap(.round)
ctx.strokePath()

ctx.addPath(bellAll)
ctx.setStrokeColor(rgb(0xA96A00)); ctx.setLineWidth(10); ctx.setLineJoin(.round)
ctx.strokePath()

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
