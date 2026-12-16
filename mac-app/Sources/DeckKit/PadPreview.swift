// A picture of the pad as you see it: every key and strip face, turned the way the pad sits.
// For checking a layout without the pad (N1Deck --preview out.png).
import AppKit

public enum PadPreview {
    public static func image(_ deck: DeckController, orientation: Orientation) -> CGImage? {
        let p = deck.profile
        let key = p.keyPx, gap = 12, strip = p.stripPx
        let width = p.cols * key + (p.cols + 1) * gap
        let height = strip + 2 * gap + p.rows * key + (p.rows + 1) * gap
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(gray: 0.16, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let turns = deck.keyMap.imageTurns
        func place(_ svg: String, px: Int, x: Int, top: Int) {
            guard let img = FaceRasterizer.image(svg, px: px) else { return }
            // Core Graphics counts y from the bottom.
            ctx.draw(FaceRasterizer.rotated(img, quarterTurns: turns), in: CGRect(x: x, y: height - top - px, width: px, height: px))
        }
        // The pad upright: strip screens across the top, then the grid.
        let stripCount = min(p.stripCount, deck.keyMap.strip.count)
        for i in 0..<stripCount {
            let span = width / max(1, stripCount)
            place(deck.face(forStrip: i), px: strip, x: i * span + (span - strip) / 2, top: gap)
        }
        for k in deck.keyMap.keys {
            let r = k.index / p.cols, c = k.index % p.cols
            place(deck.face(forKey: k.index), px: key, x: gap + c * (key + gap), top: strip + 2 * gap + gap + r * (key + gap))
        }
        guard let upright = ctx.makeImage() else { return nil }
        // The pad is turned clockwise by the orientation, so turn the picture the same way.
        return FaceRasterizer.rotated(upright, quarterTurns: orientation.turns)
    }

    public static func writePNG(_ image: CGImage, to url: URL) throws {
        let rep = NSBitmapImageRep(cgImage: image)
        try rep.representation(using: .png, properties: [:])!.write(to: url)
    }
}
