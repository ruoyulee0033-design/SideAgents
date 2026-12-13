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

    // Two rounded strokes form the A. The lower diamond replaces its crossbar.
    func stroke(_ x: CGFloat, _ y: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ width: CGFloat) -> NSBezierPath {
        let length = hypot(x2 - x, y2 - y)
        let path = roundBox(-width / 2, -width / 2, width, length + width, width / 2)
        var t = AffineTransform()
        t.translate(x: x, y: y)
        t.rotate(byRadians: atan2(y2 - y, x2 - x) - .pi / 2)
        path.transform(using: t)
        return path
    }
    let w: CGFloat = pixels <= 32 ? 159 : 148
    let right = stroke(512, 727, 736, 309, w)
    let left = stroke(288, 309, 512, 727, w)
    shadow(right, 26 * scale, -14 * scale, color(0x010D31, 0.68))
    shade(right, [0x1945BF, 0x238CEF, 0x56E4FD], -59)
    border(right, color(0xB7F9FF, 0.38), 4)
    shadow(left, 26 * scale, -12 * scale, color(0x012A50, 0.58))
    shade(left, [0xE7FFF8, 0x65FFDF, 0x0BD2C6], -110)
    border(left, color(0xE4FFFC, 0.67), 4)
    let star = NSBezierPath()
    star.move(to: NSPoint(x: 512, y: 470))
    for _ in 0..<4 {
        star.curve(
            to: NSPoint(x: 527, y: 456), controlPoint1: NSPoint(x: 520, y: 470),
            controlPoint2: NSPoint(x: 524, y: 465))
        star.curve(
            to: NSPoint(x: 608, y: 375), controlPoint1: NSPoint(x: 540, y: 404),
            controlPoint2: NSPoint(x: 556, y: 388))
        star.curve(
            to: NSPoint(x: 622, y: 360), controlPoint1: NSPoint(x: 617, y: 372),
            controlPoint2: NSPoint(x: 622, y: 368))
        var t = AffineTransform()
        t.translate(x: 512, y: 360)
        t.rotate(byDegrees: 90)
        t.translate(x: -512, y: -360)
        star.transform(using: t)
    }
    star.close()
    var inset = AffineTransform()
    inset.translate(x: 512, y: 350)
    inset.scale(0.84)
    inset.translate(x: -512, y: -360)
    star.transform(using: inset)
    shadow(star, 24 * scale, 0, color(0x63FEF3, 0.46))
    shade(star, [0xFFFFFF, 0xBCFFF6], -60)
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
