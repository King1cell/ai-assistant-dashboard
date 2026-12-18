import AppKit

let directory = URL(fileURLWithPath: CommandLine.arguments[1])

// The two open sweeps stop inside the main loop, leaving the center clear.
let orbit = NSBezierPath()
orbit.lineCapStyle = .round
orbit.lineJoinStyle = .round

func curve(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ x: CGFloat, _ y: CGFloat) {
    orbit.curve(to: NSPoint(x: x, y: y),
                controlPoint1: NSPoint(x: x1, y: y1), controlPoint2: NSPoint(x: x2, y: y2))
}

orbit.move(to: NSPoint(x: 802, y: 241))
curve(558, 241, 318, 423, 288, 704)
curve(270, 873, 397, 953, 579, 953)
curve(792, 953, 994, 813, 994, 610)
curve(994, 518, 979, 400, 951, 335)
curve(923, 270, 878, 241, 802, 241)
orbit.close()

orbit.move(to: NSPoint(x: 333, y: 665))
curve(238, 707, 144, 811, 144, 895)
curve(144, 937, 200, 957, 275, 954)
curve(392, 950, 534, 906, 635, 850)

orbit.move(to: NSPoint(x: 926, y: 292))
curve(1034, 255, 1112, 251, 1112, 311)
curve(1112, 419, 895, 568, 730, 636)

let tile = NSBezierPath(roundedRect: NSRect(x: 96, y: 96, width: 832, height: 832), xRadius: 194, yRadius: 194)
let burgundy = NSColor(srgbRed: 0.70, green: 0.13, blue: 0.27, alpha: 1)
let markScale: CGFloat = 0.70

for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.current = context
        let unit = CGFloat(pixels) / 1024
        context.cgContext.scaleBy(x: unit, y: unit)
        NSColor.black.setFill()
        tile.fill()

        // Center the top-down drawing on the macOS icon grid.
        context.cgContext.translateBy(x: 512, y: 512)
        context.cgContext.scaleBy(x: markScale, y: -markScale)
        context.cgContext.translateBy(x: -orbit.bounds.midX, y: -orbit.bounds.midY)
        orbit.lineWidth = max(30, 1 / (unit * markScale))
        burgundy.setStroke()
        orbit.stroke()
        context.flushGraphics()
        NSGraphicsContext.current = nil
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name))
    }
}
