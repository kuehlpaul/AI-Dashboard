// Draws the background of the DMG window: a title, an arrow from the app to the
// Applications folder, and how to get past the first-launch block.
// Usage: swift make-dmg-background.swift <out.png> <scale>
// The window is 640×420 points; make-dmg.sh places the icons to match.
import AppKit

let out = CommandLine.arguments[1]
let scale = CGFloat(Double(CommandLine.arguments[2])!)
let w: CGFloat = 640, h: CGFloat = 420

let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(w * scale), pixelsHigh: Int(h * scale),
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
let ctx = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
// y counts from the top, like Finder's icon positions.
ctx.translateBy(x: 0, y: h * scale)
ctx.scaleBy(x: scale, y: -scale)
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)

let ink = NSColor(red: 0.11, green: 0.11, blue: 0.13, alpha: 1)
let muted = NSColor(red: 0.40, green: 0.40, blue: 0.44, alpha: 1)

NSColor(red: 0.965, green: 0.965, blue: 0.972, alpha: 1).setFill()
NSRect(x: 0, y: 0, width: w, height: h).fill()

func text(_ s: String, _ rect: NSRect, size: CGFloat, weight: NSFont.Weight = .regular,
          color: NSColor = ink, align: NSTextAlignment = .center) {
    let p = NSMutableParagraphStyle()
    p.alignment = align
    p.lineSpacing = 3
    NSAttributedString(string: s, attributes: [
        .font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: color, .paragraphStyle: p,
    ]).draw(in: rect)
}

text("Drag Odo to Applications", NSRect(x: 0, y: 30, width: w, height: 30), size: 20, weight: .semibold)

// Arrow between the two icons (their centers sit at x 170 and 470, y 170).
ctx.setStrokeColor(muted.cgColor)
ctx.setFillColor(muted.cgColor)
ctx.setLineWidth(5)
ctx.setLineCap(.round)
ctx.move(to: CGPoint(x: 260, y: 170))
ctx.addLine(to: CGPoint(x: 368, y: 170))
ctx.strokePath()
ctx.move(to: CGPoint(x: 382, y: 170))
ctx.addLine(to: CGPoint(x: 362, y: 157))
ctx.addLine(to: CGPoint(x: 362, y: 183))
ctx.closePath()
ctx.fillPath()

// First launch: the app is signed ad hoc only, so Gatekeeper blocks it once.
let box = NSRect(x: 40, y: 286, width: w - 80, height: 104)
NSColor.white.setFill()
NSBezierPath(roundedRect: box, xRadius: 12, yRadius: 12).fill()
NSColor(white: 0, alpha: 0.08).setStroke()
NSBezierPath(roundedRect: box.insetBy(dx: 0.5, dy: 0.5), xRadius: 12, yRadius: 12).stroke()

text("First launch", NSRect(x: 60, y: 300, width: box.width - 40, height: 20),
     size: 13, weight: .semibold, align: .left)
text("""
    Odo is not signed with an Apple developer certificate, so macOS blocks it once.
    Click “Done”, open System Settings → Privacy & Security, scroll down
    and click “Open Anyway” next to “Odo was blocked”.
    """,
     NSRect(x: 60, y: 322, width: box.width - 40, height: 64), size: 12, color: muted, align: .left)

NSGraphicsContext.current = nil
rep.size = NSSize(width: w, height: h)  // marks the 2× file as 144 dpi
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
