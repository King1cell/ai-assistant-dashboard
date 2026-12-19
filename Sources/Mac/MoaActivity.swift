import SwiftUI

@MainActor @Observable final class MoaActivity {
    private(set) var frame: NSImage?
    private var restingView: NSView?

    private static let cycle = 2.4

    // Each loop peaks as the next starts rising. Keep the bases and widths fixed.
    static func image(phase: Double) -> NSImage {
        func top(after delay: Double) -> CGFloat {
            let progress = min(1, max(0, (phase - delay) * 2))
            return 209 + 10 * cos(progress * 2 * .pi)
        }
        let left = top(after: 0)
        let middle = top(after: 0.25)
        let right = top(after: 0.5)
        return NSImage(size: NSSize(width: 512, height: 512), flipped: true) { _ in
            let tile = NSBezierPath(roundedRect: NSRect(x: 48, y: 48, width: 416, height: 416),
                                    xRadius: 97, yRadius: 97)
            let face = NSColor(srgbRed: 0.959, green: 0.964, blue: 0.982, alpha: 1)
            let shade = NSColor(srgbRed: 0.916, green: 0.927, blue: 0.958, alpha: 1)
            NSGradient(colors: [face, face, shade])?.draw(in: tile, angle: 83)
            NSColor.white.withAlphaComponent(0.85).setStroke()
            tile.lineWidth = 2
            tile.stroke()

            let ink = NSColor(srgbRed: 0.094, green: 0.098, blue: 0.112, alpha: 1)
            let leftTop = CGPoint(x: 172, y: left), leftBase = CGPoint(x: 132, y: 318)
            let midTop = CGPoint(x: 280, y: middle), midBase = CGPoint(x: 247, y: 318)
            let rightTop = CGPoint(x: 384, y: right), rightBase = CGPoint(x: 355, y: 318)

            func strand(_ start: CGPoint, _ end: CGPoint, _ first: CGFloat, _ last: CGFloat, front: Bool = false) {
                let path = NSBezierPath()
                path.move(to: start)
                path.curve(to: end, controlPoint1: CGPoint(x: start.x + first, y: start.y),
                           controlPoint2: CGPoint(x: end.x + last, y: end.y))
                if front {
                    // Keep a narrow gap where the strands cross, even at Dock size.
                    face.setStroke()
                    path.lineWidth = 33
                    path.stroke()
                }
                ink.setStroke()
                path.lineWidth = 26
                path.lineCapStyle = .round
                path.stroke()
            }

            strand(leftTop, leftBase, -63, -63)
            strand(leftTop, midBase, 53, -53)
            strand(midTop, rightBase, 57, -57)
            strand(rightTop, rightBase, 59, 59)
            strand(leftBase, midTop, 58, -58, front: true)
            strand(midBase, rightTop, 56, -56, front: true)
            return true
        }
    }

    // A single, cancellable clock drives both surfaces, even with the inspector hidden.
    func animate() async {
        guard !Task.isCancelled else { return }
        let tile = NSApp.dockTile
        if frame == nil { restingView = tile.contentView }
        let view = NSImageView(frame: NSRect(origin: .zero, size: tile.size))
        view.imageScaling = .scaleProportionallyUpOrDown
        tile.contentView = view
        defer {
            if tile.contentView === view {
                frame = nil
                tile.contentView = restingView
                restingView = nil
                tile.display()
            }
        }
        let start = ProcessInfo.processInfo.systemUptime
        while !Task.isCancelled {
            let elapsed = ProcessInfo.processInfo.systemUptime - start
            let image = Self.image(phase: (elapsed / Self.cycle).truncatingRemainder(dividingBy: 1))
            frame = image
            view.image = image
            tile.display()
            do { try await Task.sleep(for: .milliseconds(50)) } catch { break }
        }
    }
}

struct MoaProgressIcon: View {
    let activity: MoaActivity

    var body: some View {
        Image(nsImage: activity.frame ?? NSApp.applicationIconImage)
            .resizable().scaledToFit().frame(width: 30, height: 30)
            .accessibilityLabel(tr("Moa 작업 중", "Moa is working"))
    }
}
