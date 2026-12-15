// Turns a drawn key face into the baseline JPEG the pad takes: at most 9000 bytes,
// stepping quality down like the vendor's own encoder.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum FaceEncoder {
    public static func jpeg(_ image: CGImage, quality: Int) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: Double(quality) / 100.0]
        CGImageDestinationAddImage(dest, image, opts as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    /// The best quality that fits. If even the lowest is too big, the smallest one is
    /// returned anyway: a visibly poor face beats a truncated, corrupt frame.
    public static func padJPEG(_ image: CGImage) -> Data? {
        var last: Data?
        for q in PadProtocol.qualitySteps {
            guard let data = jpeg(image, quality: q) else { return nil }
            if data.count <= PadProtocol.maxJPEG { return data }
            last = data
        }
        return last
    }
}
