import AppKit
// Rendert das App-Icon (1024px) als PNG: schwarze Kachel mit leuchtendem Zauberstab.
let size: CGFloat = 1024
let img = NSImage(size: NSSize(width: size, height: size), flipped: true) { _ in
    let inset: CGFloat = 100, w = size - 2 * inset
    let rect = NSRect(x: inset, y: inset, width: w, height: w)
    let tile = NSBezierPath(roundedRect: rect, xRadius: 185, yRadius: 185)
    NSGraphicsContext.saveGraphicsState()
    let sh = NSShadow(); sh.shadowBlurRadius = 30; sh.shadowOffset = NSSize(width: 0, height: 12)
    sh.shadowColor = NSColor.black.withAlphaComponent(0.35); sh.set()
    NSColor(red: 0.02, green: 0.02, blue: 0.03, alpha: 1).setFill(); tile.fill()
    NSGraphicsContext.restoreGraphicsState()
    // Punkt im Kachel-Raster (0…100) → Pixel
    func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: inset + x / 100 * w, y: inset + y / 100 * w) }
    NSGraphicsContext.saveGraphicsState(); tile.addClip()
    // Leuchten hinter dem Stern
    NSGradient(colors: [NSColor(red: 0.54, green: 0.49, blue: 1, alpha: 0.55), NSColor(red: 0.54, green: 0.49, blue: 1, alpha: 0)])!
        .draw(fromCenter: p(38, 38), radius: 0, toCenter: p(38, 38), radius: w * 0.42, options: [])
    // Stiel
    let stick = NSBezierPath(); stick.move(to: p(47, 47)); stick.line(to: p(76, 76))
    stick.lineWidth = w * 0.06; stick.lineCapStyle = .round
    NSColor(red: 0.66, green: 0.62, blue: 1, alpha: 1).setStroke(); stick.stroke()
    let ring = NSBezierPath(); ring.move(to: p(48, 54)); ring.line(to: p(54, 48))
    ring.lineWidth = w * 0.04; ring.lineCapStyle = .round
    NSColor(red: 0.66, green: 0.72, blue: 1, alpha: 1).setStroke(); ring.stroke()
    // Stern
    let star = NSBezierPath()
    let rot = -CGFloat.pi / 2 - 0.26
    for i in 0..<10 {
        let r: CGFloat = i % 2 == 0 ? 20 : 9.5, a = rot + CGFloat(i) * .pi / 5
        let pt = p(38 + r * cos(a), 38 + r * sin(a))
        i == 0 ? star.move(to: pt) : star.line(to: pt)
    }
    star.close(); star.lineJoinStyle = .round; star.lineWidth = w * 0.05
    NSGraphicsContext.saveGraphicsState()
    let glow = NSShadow(); glow.shadowBlurRadius = 60; glow.shadowOffset = .zero
    glow.shadowColor = NSColor(red: 0.62, green: 0.94, blue: 1, alpha: 0.7); glow.set()
    NSColor(red: 0.93, green: 0.92, blue: 1, alpha: 1).setFill(); star.fill()
    NSGraphicsContext.restoreGraphicsState()
    let grad = NSGradient(colors: [NSColor(red: 0.62, green: 0.94, blue: 1, alpha: 1),
                                   NSColor(red: 0.95, green: 0.93, blue: 1, alpha: 1),
                                   NSColor(red: 0.90, green: 0.61, blue: 1, alpha: 1)])!
    let cg = NSGraphicsContext.current!.cgContext
    let box = star.bounds.insetBy(dx: -w * 0.04, dy: -w * 0.04)
    // Füllung und runde Kontur mit demselben Verlauf → keine Naht
    NSGraphicsContext.saveGraphicsState(); star.addClip(); grad.draw(in: box, angle: -45); NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.saveGraphicsState()
    cg.addPath(star.cgPath); cg.setLineWidth(w * 0.05); cg.setLineJoin(.round); cg.replacePathWithStrokedPath(); cg.clip()
    grad.draw(in: box, angle: -45)
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.restoreGraphicsState()
    return true
}
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
img.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
