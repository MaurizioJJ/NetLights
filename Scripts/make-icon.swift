// Usage: swift <this file> out.png [A|B]   -> 1024x1024 PNG, variant B by default (the chosen one).
// Core Graphics / NSBezierPath only: no SF Symbols, no outside artwork.
import AppKit

let args = CommandLine.arguments
guard args.count >= 2 else { fputs("usage: swift \(args[0]) out.png [A|B]\n", stderr); exit(2) }
let variant = args.count > 2 ? args[2].uppercased() : "B"

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024,
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
let gc = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = gc

/// Apple icon grid: an 824 px body centred on the 1024 px canvas; the margin holds the shadow.
let body = NSRect(x: 100, y: 100, width: 824, height: 824)

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}
func white(_ alpha: CGFloat) -> NSColor { NSColor(white: 1, alpha: alpha) }
func pt(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: y) }
/// A point at `angle` degrees (0 = right, 90 = up) and `distance` from `centre`.
func polar(_ centre: NSPoint, _ distance: CGFloat, _ angle: CGFloat) -> NSPoint {
    pt(centre.x + distance * cos(angle * .pi / 180), centre.y + distance * sin(angle * .pi / 180))
}

/// Continuous-corner "squircle" (superellipse, exponent 5 ~ Apple's 185 px corner on 824 px).
func squircle(_ r: NSRect) -> NSBezierPath {
    let path = NSBezierPath()
    for step in 0..<720 {
        let t = CGFloat(step) / 720 * 2 * .pi
        let c = cos(t), s = sin(t)
        let point = pt(r.midX + r.width / 2 * (c < 0 ? -1 : 1) * pow(abs(c), 0.4),
                       r.midY + r.height / 2 * (s < 0 ? -1 : 1) * pow(abs(s), 0.4))
        if step == 0 { path.move(to: point) } else { path.line(to: point) }
    }
    path.close()
    return path
}
func circle(_ centre: NSPoint, _ radius: CGFloat) -> NSBezierPath {
    NSBezierPath(ovalIn: NSRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2))
}
func arc(_ centre: NSPoint, _ radius: CGFloat, from: CGFloat, to: CGFloat, width: CGFloat) -> NSBezierPath {
    let path = NSBezierPath()
    path.appendArc(withCenter: centre, radius: radius, startAngle: from, endAngle: to, clockwise: from > to)
    path.lineWidth = width
    path.lineCapStyle = .round
    return path
}
func line(_ a: NSPoint, _ b: NSPoint, width: CGFloat) -> NSBezierPath {
    let path = NSBezierPath()
    path.move(to: a); path.line(to: b)
    path.lineWidth = width
    path.lineCapStyle = .round
    return path
}
func shadowed(blur: CGFloat, dy: CGFloat, color: NSColor, _ draw: () -> Void) {
    gc.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowBlurRadius = blur
    shadow.shadowOffset = NSSize(width: 0, height: dy)
    shadow.shadowColor = color
    shadow.set()
    draw()
    gc.restoreGraphicsState()
}
func clipped(_ path: NSBezierPath, _ draw: () -> Void) {
    gc.saveGraphicsState()
    path.addClip()
    draw()
    gc.restoreGraphicsState()
}
func glow(_ centre: NSPoint, _ radius: CGFloat, _ color: NSColor) {
    NSGradient(colors: [color, color.withAlphaComponent(0)])!
        .draw(fromCenter: centre, radius: 0, toCenter: centre, radius: radius, options: [])
}

/// The tile: drop shadow, top-to-bottom gradient, a soft light from above, a darker foot, a glass rim.
func tile(_ colors: [NSColor]) {
    let shape = squircle(body)
    shadowed(blur: 26, dy: -12, color: NSColor(white: 0, alpha: 0.32)) { colors.last!.setFill(); shape.fill() }
    NSGradient(colors: colors)!.draw(in: shape, angle: -90)
    clipped(shape) {
        glow(pt(512, 1010), 640, white(0.20))
        NSGradient(colors: [NSColor(white: 0, alpha: 0.16), NSColor(white: 0, alpha: 0)])!
            .draw(in: NSRect(x: 100, y: 100, width: 824, height: 280), angle: 90)
        white(0.14).setStroke()
        shape.lineWidth = 10   // half is clipped away: a 5 px inner rim
        shape.stroke()
    }
}

func finish() {
    gc.flushGraphics()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[1]))
}

// Net Lights: the owner's concept, refined: blue tile, three white arcs, an orange lamp.
// A: closest to the original. B: deeper night tile, wider arcs, the lamp's light warms the first arc.
let warm = variant == "B"
tile(warm ? [rgb(0x1D4BA8), rgb(0x050C2C)] : [rgb(0x2A6FD0), rgb(0x0A1E55)])
let lamp = pt(512, 336)
let orange = rgb(0xFF941A), amber = rgb(0xFFD05A)
clipped(squircle(body)) { glow(lamp, warm ? 420 : 320, orange.withAlphaComponent(warm ? 0.50 : 0.42)) }
let tints: [NSColor] = warm ? [rgb(0xFFD9A0), rgb(0xFFF3E0, 0.88), white(0.62)] : [white(1), white(0.90), white(0.76)]
for (index, radius) in [150.0, 270.0, 390.0].enumerated() {
    shadowed(blur: 16, dy: -8, color: rgb(0x020818, 0.35)) {
        arc(lamp, CGFloat(radius), from: 45, to: 135, width: warm ? 70 : 62).strokeWith(tints[index])
    }
}
glow(lamp, 200, orange.withAlphaComponent(0.45))
let globe = circle(lamp, 76)
shadowed(blur: 50, dy: 0, color: orange.withAlphaComponent(0.95)) { orange.setFill(); globe.fill() }
clipped(globe) {
    NSGradient(colors: [rgb(0xFFE9A8), amber, orange])!
        .draw(fromCenter: pt(lamp.x - 22, lamp.y + 26), radius: 0, toCenter: lamp, radius: 84, options: [.drawsAfterEndingLocation])
}
finish()

extension NSBezierPath {
    func strokeWith(_ color: NSColor) { color.setStroke(); stroke() }
}
