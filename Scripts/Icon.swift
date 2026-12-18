import AppKit

let directory = URL(fileURLWithPath: CommandLine.arguments[1])

let source = URL(fileURLWithPath: "Assets/AppIcon.png")
guard let artwork = NSImage(contentsOf: source) else {
    throw CocoaError(.fileReadCorruptFile, userInfo: [NSURLErrorKey: source])
}

let tile = NSBezierPath(roundedRect: NSRect(x: 96, y: 96, width: 832, height: 832), xRadius: 194, yRadius: 194)
// Keep the outer shards inside the macOS grid and balance the artwork's uneven margins.
let placement = tile.bounds.insetBy(dx: 32, dy: 32).offsetBy(dx: 0, dy: -18)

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

        tile.addClip()
        context.imageInterpolation = .high
        artwork.draw(in: placement)
        context.flushGraphics()
        NSGraphicsContext.current = nil
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name))
    }
}
