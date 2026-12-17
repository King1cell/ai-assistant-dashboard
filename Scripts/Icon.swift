import AppKit

// The original three-sheet mark is drawn at each destination resolution.
let directory = URL(fileURLWithPath: CommandLine.arguments[1])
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
        let ground = NSBezierPath(roundedRect: NSRect(x: 96, y: 96, width: 832, height: 832), xRadius: 194, yRadius: 194)
        let green = NSColor(srgbRed: 0.04, green: 0.62, blue: 0.53, alpha: 1)
        let teal = NSColor(srgbRed: 0, green: 0.28, blue: 0.29, alpha: 1)
        NSGradient(starting: teal, ending: green)!.draw(in: ground, angle: 60)
        for layer in 0...2 {
            let y = CGFloat(359 + 145 * layer)
            let path = NSBezierPath()
            path.move(to: NSPoint(x: 267, y: y))
            path.line(to: NSPoint(x: 512, y: y - 121))
            path.line(to: NSPoint(x: 757, y: y))
            if layer == 2 {
                path.line(to: NSPoint(x: 512, y: y + 121))
                path.close()
            }
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.lineWidth = 63
            NSColor.white.withAlphaComponent(0.60 + 0.20 * CGFloat(layer)).setStroke()
            path.stroke()
        }
        context.flushGraphics()
        NSGraphicsContext.current = nil
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name))
    }
}
