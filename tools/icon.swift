import AppKit
let out = CommandLine.arguments[1]
func draw(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let inset = s * 0.1
    let rect = NSRect(x: inset, y: inset, width: s - inset*2, height: s - inset*2)
    let sq = NSBezierPath(roundedRect: rect, xRadius: s*0.2, yRadius: s*0.2)
    NSGradient(colors: [NSColor(red: 0.62, green: 0.86, blue: 1, alpha: 1), NSColor(red: 0.78, green: 0.66, blue: 1, alpha: 1), NSColor(red: 1, green: 0.72, blue: 0.84, alpha: 1)])!.draw(in: sq, angle: -55)
    let c = NSPoint(x: s/2, y: s/2)
    let r = s * 0.24
    let ring = NSBezierPath(); ring.appendArc(withCenter: c, radius: r, startAngle: 0, endAngle: 360)
    ring.lineWidth = s * 0.075; NSColor.white.withAlphaComponent(0.45).setStroke(); ring.stroke()
    let arc = NSBezierPath(); arc.appendArc(withCenter: c, radius: r, startAngle: 90, endAngle: -160, clockwise: true)
    arc.lineWidth = s * 0.075; arc.lineCapStyle = .round; NSColor.white.setStroke(); arc.stroke()
    let d = s * 0.11
    NSColor.white.setFill(); NSBezierPath(ovalIn: NSRect(x: c.x-d, y: c.y-d, width: d*2, height: d*2)).fill()
    // bochechinhas
    NSColor(red: 1, green: 0.55, blue: 0.7, alpha: 0.55).setFill()
    let ch = s*0.035
    NSBezierPath(ovalIn: NSRect(x: c.x - s*0.36 - ch, y: c.y - s*0.2, width: ch*2.2, height: ch*1.4)).fill()
    NSBezierPath(ovalIn: NSRect(x: c.x + s*0.36 - ch*1.2, y: c.y - s*0.2, width: ch*2.2, height: ch*1.4)).fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
for (name, px) in [("16x16",16),("16x16@2x",32),("32x32",32),("32x32@2x",64),("128x128",128),("128x128@2x",256),("256x256",256),("256x256@2x",512),("512x512",512),("512x512@2x",1024)] {
    try! draw(px).write(to: URL(fileURLWithPath: "\(out)/icon_\(name).png"))
}
