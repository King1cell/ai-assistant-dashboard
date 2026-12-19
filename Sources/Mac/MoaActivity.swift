import SwiftUI

@MainActor @Observable final class MoaActivity {
    private(set) var frame: NSImage?
    private var restingView: NSView?

    // Centerline of the three linked loops on the 512 pt icon. The tile stays still.
    private static let loops = Path { path in
        path.move(to: CGPoint(x: 102, y: 295))
        path.addCurve(to: CGPoint(x: 208, y: 248), control1: CGPoint(x: 106, y: 333), control2: CGPoint(x: 155, y: 331))
        path.addCurve(to: CGPoint(x: 314, y: 242), control1: CGPoint(x: 266, y: 174), control2: CGPoint(x: 308, y: 193))
        path.addCurve(to: CGPoint(x: 360, y: 317), control1: CGPoint(x: 322, y: 298), control2: CGPoint(x: 337, y: 319))
        path.addCurve(to: CGPoint(x: 413, y: 246), control1: CGPoint(x: 387, y: 315), control2: CGPoint(x: 416, y: 275))
        path.addCurve(to: CGPoint(x: 306, y: 273), control1: CGPoint(x: 408, y: 202), control2: CGPoint(x: 353, y: 213))
        path.addCurve(to: CGPoint(x: 203, y: 244), control1: CGPoint(x: 250, y: 345), control2: CGPoint(x: 220, y: 324))
        path.addCurve(to: CGPoint(x: 102, y: 295), control1: CGPoint(x: 189, y: 183), control2: CGPoint(x: 97, y: 245))
    }

    static func image(_ logo: NSImage, phase: CGFloat) -> NSImage {
        let point = loops.trimmedPath(from: 0, to: phase).currentPoint ?? CGPoint(x: 102, y: 295)
        let size = NSSize(width: 512, height: 512)
        return NSImage(size: size, flipped: true) { bounds in
            logo.draw(in: bounds, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
            NSGraphicsContext.current?.cgContext.setBlendMode(.sourceAtop)
            let light = NSGradient(starting: NSColor(white: 1, alpha: 0.72), ending: .clear)
            light?.draw(fromCenter: point, radius: 4, toCenter: point, radius: 62, options: .drawsBeforeStartingLocation)
            return true
        }
    }

    // A single, cancellable clock drives both surfaces, even with the inspector hidden.
    func animate() async {
        guard !Task.isCancelled, let logo = NSApp.applicationIconImage else { return }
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
            let image = Self.image(logo, phase: (elapsed / 3.6).truncatingRemainder(dividingBy: 1))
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
