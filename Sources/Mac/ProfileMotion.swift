import AppKit
import AVFoundation
import ImageIO

// Decode once per change. View updates only select an existing frame.
struct ProfileMotion {
    struct Clip: Codable {
        let frames: [Data]
        let durations: [Int]
    }
    private let clips: [Int: ([NSImage], [Int])]

    init(data: Data) throws {
        let encoded = try JSONDecoder().decode([Int: Clip].self, from: data)
        guard encoded[0] != nil else { throw DashboardError.attachment }
        clips = try encoded.mapValues { clip in
            let images = clip.frames.compactMap(NSImage.init(data:))
            guard !images.isEmpty, images.count == clip.durations.count else { throw DashboardError.attachment }
            return (images, clip.durations)
        }
    }

    func image(_ pose: AvatarPose, at date: Date) -> NSImage? {
        guard let (frames, delays) = clips[pose.row] ?? clips[0] else { return nil }
        let index = AvatarPose.frame(at: Int(date.timeIntervalSince1970 * 1000), durations: delays)
        return frames[index]
    }

    static func prepare(_ bytes: Data, video: Bool, agent: Assistant, folder: URL) async throws -> (Data, Data?) {
        let clips: [Int: Clip]
        if video {
            clips = [0: try await movie(bytes, folder: folder)]
        } else {
            guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let w = properties[kCGImagePropertyPixelWidth] as? Int,
                  let h = properties[kCGImagePropertyPixelHeight] as? Int,
                  (1...4096).contains(w), (1...4096).contains(h) else { throw DashboardError.attachment }
            if agent == .dots, w == 1536, [1872, 2288].contains(h) {
                clips = try sprites(source)
            } else if CGImageSourceGetCount(source) > 1 {
                clips = [0: try animatedImage(source)]
            } else {
                return (try Identity.thumbnail(bytes), nil)
            }
        }
        guard let first = clips[0]?.frames.first else { throw DashboardError.attachment }
        return (first, try JSONEncoder().encode(clips))
    }

    private static func png(_ frame: CGImage?) throws -> Data {
        guard let frame, let data = NSBitmapImageRep(cgImage: frame).representation(using: .png, properties: [:])
        else { throw DashboardError.attachment }
        return data
    }

    private static func sprites(_ source: CGImageSource) throws -> [Int: Clip] {
        guard let atlas = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw DashboardError.attachment }
        var result = [Int: Clip]()
        for pose in [AvatarPose.idle, .working, .waiting, .waving] {
            let frames = try pose.milliseconds.indices.map { col in
                try png(atlas.cropping(to: CGRect(x: col * 192, y: pose.row * 208, width: 192, height: 208)))
            }
            result[pose.row] = Clip(frames: frames, durations: pose.milliseconds)
        }
        return result
    }

    private static func animatedImage(_ source: CGImageSource) throws -> Clip {
        let count = CGImageSourceGetCount(source)
        guard count <= 240 else { throw DashboardError.attachment }
        let step = (count + 47) / 48
        var frames = [Data](), delays = [Int]()
        for i in 0..<count {
            if i % step == 0 {
                frames.append(try png(CGImageSourceCreateThumbnailAtIndex(source, i, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: 144,
                    kCGImageSourceCreateThumbnailWithTransform: true
                ] as CFDictionary)))
                delays.append(0)
            }
            let meta = CGImageSourceCopyPropertiesAtIndex(source, i, nil) as? Object ?? [:]
            let delay = ["{WebP}", "{GIF}", "{PNG}"].compactMap { key -> Double? in
                let values = meta.object(key)
                return (values["UnclampedDelayTime"] ?? values["DelayTime"]) as? Double
            }.first ?? 0.1
            delays[delays.count - 1] += Int(min(5, max(0.02, delay)) * 1000)
        }
        return Clip(frames: frames, durations: delays)
    }

    private static func movie(_ bytes: Data, folder: URL) async throws -> Clip {
        guard bytes.dropFirst(4).prefix(4) == Data("ftyp".utf8) else { throw DashboardError.attachment }
        let file = folder.appendingPathComponent(UUID().uuidString + ".mp4")
        try bytes.write(to: file, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: file) }
        let asset = AVURLAsset(url: file)
        let seconds = try await asset.load(.duration).seconds
        guard seconds.isFinite, seconds > 0, seconds <= 30 else { throw DashboardError.attachment }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.maximumSize = CGSize(width: 144, height: 144)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let count = min(48, max(2, Int(ceil(seconds * 12))))
        let frameDuration = seconds / Double(count)
        var frames = [Data]()
        for index in 0..<count {
            let time = CMTime(seconds: Double(index) * frameDuration, preferredTimescale: 600)
            let frame = try await generator.image(at: time)
            frames.append(try png(frame.image))
        }
        return Clip(frames: frames, durations: Array(repeating: max(20, Int(frameDuration * 1000)), count: count))
    }
}
