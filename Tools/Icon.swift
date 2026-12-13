import AppKit

// All dimensions use a 1024-point artboard, origin at bottom left.
func color(_ rgb: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
        blue: CGFloat(rgb & 255) / 255, alpha: alpha)
}
func roundBox(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
}
func shade(_ path: NSBezierPath, _ colors: [Int], _ angle: CGFloat) {
    NSGradient(colors: colors.map { color($0) })!.draw(in: path, angle: angle)
}
func border(_ path: NSBezierPath, _ c: NSColor, _ w: CGFloat) {
    c.setStroke()
    path.lineWidth = w
    path.stroke()
}
func shadow(_ path: NSBezierPath, _ blur: CGFloat, _ y: CGFloat, _ c: NSColor) {
    NSGraphicsContext.saveGraphicsState()
    let s = NSShadow()
    s.shadowBlurRadius = blur
    s.shadowOffset = NSSize(width: 0, height: y)
    s.shadowColor = c
    s.set()
    c.setFill()
    path.fill()
    NSGraphicsContext.restoreGraphicsState()
}
func draw(_ pixels: Int) {
    let scale = CGFloat(pixels) / 1024
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: scale, y: scale)
    let base = NSBezierPath()
    base.move(to: NSPoint(x: 512, y: 100))
    for _ in 0..<4 {
        base.line(to: NSPoint(x: 668, y: 100))
        base.curve(
            to: NSPoint(x: 924, y: 356), controlPoint1: NSPoint(x: 860, y: 100),
            controlPoint2: NSPoint(x: 924, y: 164))
        var t = AffineTransform()
        t.translate(x: 512, y: 512)
        t.rotate(byDegrees: -90)
        t.translate(x: -512, y: -512)
        base.transform(using: t)
    }
    base.close()
    // MARK: Emblem
    shadow(base, 22 * scale, -15 * scale, color(0x000C26, 0.48))
    shade(base, [0x154563, 0x0A213F, 0x090F25], -64)
    NSGraphicsContext.saveGraphicsState()
    base.addClip()
    func glow(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ rgb: Int, _ opacity: CGFloat) {
        let center = NSPoint(x: x, y: y)
        NSGradient(colors: [color(rgb, opacity), color(rgb, 0)])!.draw(
            fromCenter: center, radius: 0, toCenter: center, radius: radius, options: [])
    }
    glow(200, 922, 630, 0x1FC6BA, 0.54)
    glow(830, 158, 580, 0x3543EF, 0.46)
    border(base, color(0xE1FFFC, 0.25), 11)
    NSGraphicsContext.restoreGraphicsState()

    // Optical sizing keeps the counters open at Finder sidebar sizes.
    let small = pixels <= 32
    let weight: CGFloat = small ? 111 : 102
    func ribbon(_ path: NSBezierPath, _ width: CGFloat) -> NSBezierPath {
        let outline = path.cgPath.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 10)
        return NSBezierPath(cgPath: outline)
    }
    let leg = NSBezierPath()
    leg.move(to: NSPoint(x: 614, y: 705))
    leg.line(to: NSPoint(x: 788, y: 318))
    let right = ribbon(leg, weight)
    shadow(right, 20 * scale, -8 * scale, color(0x081649, 0.52))
    shade(right, [0x1852B7, 0x347BFA, 0x60BCFF], -62)

    // The curved foot of the S turns upward to form the left stroke of the A.
    let sweep = NSBezierPath()
    sweep.move(to: NSPoint(x: 244, y: 318))
    sweep.line(to: NSPoint(x: 336, y: 318))
    sweep.curve(
        to: NSPoint(x: 476, y: 414), controlPoint1: NSPoint(x: 419, y: 318),
        controlPoint2: NSPoint(x: 449, y: 357))
    sweep.line(to: NSPoint(x: 614, y: 705))
    let diagonal = ribbon(sweep, weight)
    shadow(diagonal, 23 * scale, -8 * scale, color(0x020F35, 0.55))
    shade(diagonal, [0x2C8AEF, 0x42E3F8, 0xB3FFFE], 59)
    let arc = NSBezierPath()
    arc.move(to: NSPoint(x: 456, y: 705))
    arc.line(to: NSPoint(x: 359, y: 705))
    arc.curve(
        to: NSPoint(x: 341, y: 516), controlPoint1: NSPoint(x: 229, y: 705), controlPoint2: NSPoint(x: 203, y: 544)
    )
    arc.curve(
        to: NSPoint(x: 389, y: 502), controlPoint1: NSPoint(x: 358, y: 511), controlPoint2: NSPoint(x: 373, y: 507)
    )
    arc.curve(
        to: NSPoint(x: 336, y: 318), controlPoint1: NSPoint(x: 522, y: 464), controlPoint2: NSPoint(x: 460, y: 318)
    )
    arc.line(to: NSPoint(x: 244, y: 318))
    let letter = ribbon(arc, weight)
    shade(letter, [0xDBFFF8, 0x67FFE0, 0x13D6C9, 0x2A9DFF], -96)

    // The status light takes the place of the crossbar.
    let node = NSBezierPath(ovalIn: NSRect(x: 576, y: 318, width: 88, height: 88))
    shadow(node, 18 * scale, 0, color(0x5AF6E4, 0.43))
    shade(node, [0xFFFFFF, 0x9DFFF5], -72)
}
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for factor in 1...2 {
        let size = points * factor
        let image = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
        draw(size)
        NSGraphicsContext.restoreGraphicsState()
        try image.representation(using: .png, properties: [:])!.write(
            to: folder.appendingPathComponent("icon_\(points)x\(points)\(factor == 2 ? "@2x" : "").png"))
    }
}
