import AppKit
import ImageIO

extension Identity {
    static func thumbnail(_ data: Data) throws -> Data {
        guard data.count <= 8_388_608, let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { throw DashboardError.attachment }
        let image: CGImage?
        if properties[kCGImagePropertyPixelWidth] as? Int == 1536,
           properties[kCGImagePropertyPixelHeight] as? Int == 2288 {
            // A Dots character sheet has eight columns and eleven rows. Keep the resting pose.
            image = CGImageSourceCreateImageAtIndex(source, 0, nil)?.cropping(to: CGRect(x: 0, y: 0, width: 192, height: 208))
        } else {
            image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 256,
                kCGImageSourceCreateThumbnailWithTransform: true
            ] as CFDictionary)
        }
        guard let image, let bytes = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { throw DashboardError.attachment }
        return bytes
    }
}
