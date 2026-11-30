// Draws the app icon (a white asterisk on a dark rounded square) and writes
// Resources/AppIcon.icns. Run: ./scripts/make-icon.sh
import AppKit

let out = CommandLine.arguments[1]  // the .iconset folder

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let s = CGFloat(px) / 1024  // everything below is in 1024-point units

    // macOS icon grid: 824×824 body, centered, with a soft drop shadow.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.scaleBy(x: s, y: s)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 28,
                  color: NSColor.black.withAlphaComponent(0.35).cgColor)
    ctx.addPath(shape)
    ctx.setFillColor(NSColor.black.cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()
    let gradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [NSColor(red: 0.20, green: 0.21, blue: 0.24, alpha: 1).cgColor,
                 NSColor(red: 0.07, green: 0.07, blue: 0.09, alpha: 1).cgColor] as CFArray,
        locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    ctx.restoreGState()

    // Asterisk: three rounded bars through the center, 60° apart, one vertical.
    ctx.setStrokeColor(NSColor.white.cgColor)
    ctx.setLineWidth(96)
    ctx.setLineCap(.round)
    let arm: CGFloat = 250
    for i in 0..<3 {
        let a = CGFloat.pi / 2 + CGFloat(i) * .pi / 3
        ctx.move(to: CGPoint(x: 512 + cos(a) * arm, y: 512 + sin(a) * arm))
        ctx.addLine(to: CGPoint(x: 512 - cos(a) * arm, y: 512 - sin(a) * arm))
    }
    ctx.strokePath()

    NSGraphicsContext.current = nil
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try! render(base * scale).write(to: URL(fileURLWithPath: "\(out)/\(name)"))
    }
}
