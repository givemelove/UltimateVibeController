// Draws a face's SVG at the pad's pixel size with macOS's own SVG support, turns it for the
// pad's orientation, and encodes it for the pad.
import AppKit

public enum FaceRasterizer {
    public static func image(_ svg: String, px: Int) -> CGImage? {
        guard let svgImage = NSImage(data: Data(svg.utf8)),
              let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let gc = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = gc
        NSColor.black.setFill()
        NSRect(x: 0, y: 0, width: px, height: px).fill()
        svgImage.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    /// The image turned clockwise by quarter turns.
    public static func rotated(_ image: CGImage, quarterTurns: Int) -> CGImage {
        let turns = ((quarterTurns % 4) + 4) % 4
        guard turns != 0 else { return image }
        let w = image.width, h = image.height
        let (ow, oh) = turns % 2 == 1 ? (h, w) : (w, h)
        guard let ctx = CGContext(data: nil, width: ow, height: oh, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return image }
        // Core Graphics has y up, so a clockwise turn on screen is a negative angle here.
        ctx.translateBy(x: CGFloat(ow) / 2, y: CGFloat(oh) / 2)
        ctx.rotate(by: -CGFloat(turns) * .pi / 2)
        ctx.draw(image, in: CGRect(x: -CGFloat(w) / 2, y: -CGFloat(h) / 2, width: CGFloat(w), height: CGFloat(h)))
        return ctx.makeImage() ?? image
    }

    /// The JPEG to send: drawn, turned clockwise by quarterTurns, and squeezed under the limit.
    public static func jpeg(_ svg: String, px: Int, quarterTurns: Int) -> Data? {
        guard let img = image(svg, px: px) else { return nil }
        return FaceEncoder.padJPEG(rotated(img, quarterTurns: quarterTurns))
    }
}
