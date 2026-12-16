// A key's own face: a system symbol or an image, a label and a colour. It is drawn through the
// same SVG path as the built-in faces, with the picture embedded as a PNG.
import AppKit

public struct KeyFace: Equatable {
    /// An SF Symbol name, such as "star.fill".
    public var symbol: String?
    /// An image file name in the deck folder's images folder.
    public var image: String?
    public var label: String
    /// The symbol's colour, "#rrggbb".
    public var color: String

    public init(symbol: String? = nil, image: String? = nil, label: String = "", color: String = "#e6e7eb") {
        self.symbol = symbol; self.image = image; self.label = label; self.color = color
    }

    public var json: [String: Any] {
        var o: [String: Any] = ["label": label, "color": color]
        if let symbol { o["symbol"] = symbol }
        if let image { o["image"] = image }
        return o
    }

    public static func parse(_ v: Any, at: String) throws -> KeyFace {
        guard let o = v as? [String: Any] else { throw DeckDocument.Problem("\(at): face must be an object") }
        if let extra = o.keys.sorted().first(where: { !["symbol", "image", "label", "color"].contains($0) }) {
            throw DeckDocument.Problem("\(at): face has an unknown key \(extra)")
        }
        return KeyFace(symbol: o["symbol"] as? String, image: o["image"] as? String,
                       label: o["label"] as? String ?? "", color: o["color"] as? String ?? "#e6e7eb")
    }

    public var problem: String? {
        if symbol != nil && image != nil { return "a face has a symbol or an image, not both" }
        if let symbol, NSImage(systemSymbolName: symbol, accessibilityDescription: nil) == nil { return "there is no system symbol named \(symbol)" }
        if let image, image.contains("/") { return "the face image must be a file in the images folder" }
        if color.range(of: "^#[0-9a-fA-F]{6}$", options: .regularExpression) == nil { return "the face colour must be #rrggbb" }
        if label.count > 24 { return "the face label is longer than 24 characters" }
        return nil
    }
}

extension Faces {
    /// A key's own face, framed like the command keys.
    public func custom(_ face: KeyFace, images: URL, size: Int) -> String {
        let U = Self.U
        let bg = dark ? "#0d0e10" : "#e9eaee"
        var inner = "<rect width=\"\(U)\" height=\"\(U)\" fill=\"\(bg)\"/>"
        let hasLabel = !face.label.isEmpty
        let art = face.symbol.flatMap { FaceArt.symbol($0, color: face.color) }
            ?? face.image.flatMap { FaceArt.image(images.appendingPathComponent($0)) }
        if let art {
            let side = hasLabel ? 76 : 112
            let x = (U - side) / 2, y = hasLabel ? 18 : (U - side) / 2
            inner += "<image x=\"\(x)\" y=\"\(y)\" width=\"\(side)\" height=\"\(side)\" href=\"data:image/png;base64,\(art)\"/>"
        }
        if hasLabel {
            // With no picture (or a missing image file) the label fills the key.
            let big = art == nil
            inner += "<text x=\"72\" y=\"\(big ? 82 : 124)\" text-anchor=\"middle\" font-size=\"\(big ? 24 : 17)\" font-weight=\"600\" fill=\"\(dark ? "#d4d6db" : "#3d4048")\" letter-spacing=\"1.2\">\(Self.esc(face.label.uppercased()))</text>"
        }
        return Self.frame(inner, bg: bg, size: size)
    }
}

/// The pictures on custom faces as base64 PNG, drawn once and kept.
enum FaceArt {
    nonisolated(unsafe) static var cache: [String: String] = [:]
    static let lock = NSLock()

    static func cached(_ key: String, _ make: () -> String?) -> String? {
        lock.lock(); defer { lock.unlock() }
        if let v = cache[key] { return v }
        let v = make()
        if let v { cache[key] = v }
        return v
    }

    static func symbol(_ name: String, color: String) -> String? {
        cached("s:\(name):\(color)") {
            guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil) else { return nil }
            let config = NSImage.SymbolConfiguration(pointSize: 96, weight: .regular).applying(.init(paletteColors: [nsColor(color)]))
            guard let img = base.withSymbolConfiguration(config) else { return nil }
            return png(img, px: 128)
        }
    }

    static func image(_ url: URL) -> String? {
        let stamp = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        guard let stamp else { return nil }
        return cached("i:\(url.path):\(stamp.timeIntervalSince1970)") {
            guard let img = NSImage(contentsOf: url) else { return nil }
            return png(img, px: 128)
        }
    }

    /// The picture fitted into a square, as base64 PNG.
    static func png(_ img: NSImage, px: Int) -> String? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        let s = img.size
        guard s.width > 0, s.height > 0 else { return nil }
        let k = CGFloat(px) / max(s.width, s.height)
        let w = s.width * k, h = s.height * k
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        img.draw(in: NSRect(x: (CGFloat(px) - w) / 2, y: (CGFloat(px) - h) / 2, width: w, height: h))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])?.base64EncodedString()
    }

    static func nsColor(_ hex: String) -> NSColor {
        let v = Int(hex.dropFirst(), radix: 16) ?? 0xe6e7eb
        return NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
}
