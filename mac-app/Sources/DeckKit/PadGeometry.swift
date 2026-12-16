// Where each control physically sits on the pad, in millimetres from the top left of the
// upright pad (knob at the top right). The settings window draws the pad from this and maps
// clicks back to controls. The N1's numbers come from one retail listing and one top-down
// photo (about ±0.5 mm) until the pad is measured.
import CoreGraphics

public struct PadGeometry: Equatable {
    public struct Circle: Equatable {
        public var cx: Double, cy: Double, diameter: Double
        public var rect: CGRect { CGRect(x: cx - diameter / 2, y: cy - diameter / 2, width: diameter, height: diameter) }
    }

    public var width: Double
    public var height: Double
    public var cornerRadius: Double
    public var knob: Circle
    public var round: [Circle]
    /// The window over the bar's screens.
    public var strip: CGRect
    /// Centre of each bar region, left to right.
    public var stripCenters: [Double]
    /// The side of each bar region's square screen.
    public var stripRegion: Double
    public var colCenters: [Double]
    public var rowCenters: [Double]
    /// The side of a key cap and of the screen under it.
    public var capSize: Double
    public var screenSize: Double
    public var capRadius: Double

    public static let n1 = PadGeometry(
        width: 75.7, height: 149.6, cornerRadius: 7.0,
        knob: Circle(cx: 66.1, cy: 10.5, diameter: 21.8),
        round: [Circle(cx: 18.8, cy: 14.8, diameter: 10.4), Circle(cx: 38.1, cy: 14.8, diameter: 10.4)],
        strip: CGRect(x: 11.3, y: 26.9, width: 53.6, height: 11.5),
        stripCenters: [18.5, 37.4, 56.3], stripRegion: 9.9,
        colCenters: [18.5, 37.4, 56.3], rowCenters: [49.9, 68.9, 87.9, 106.8, 125.8],
        capSize: 15.7, screenSize: 11.9, capRadius: 1.6
    )

    // MARK: upright rects

    /// A control's area on the upright pad: the cap of a key, the screen of a bar region.
    public func rect(_ c: Control) -> CGRect? {
        switch c {
        case .key(let i):
            let cols = colCenters.count
            guard i >= 0, i < cols * rowCenters.count else { return nil }
            return square(colCenters[i % cols], rowCenters[i / cols], capSize)
        case .round(let i): return i >= 0 && i < round.count ? round[i].rect : nil
        case .strip(let i): return i >= 0 && i < stripCenters.count ? square(stripCenters[i], strip.midY, stripRegion) : nil
        case .knob: return knob.rect
        }
    }

    /// Where a control's face is drawn: the screen under a key cap, a bar region's screen.
    public func screen(_ c: Control) -> CGRect? {
        guard case .key(let i) = c else { return rect(c) }
        let cols = colCenters.count
        return square(colCenters[i % cols], rowCenters[i / cols], screenSize)
    }

    func square(_ cx: Double, _ cy: Double, _ side: Double) -> CGRect {
        CGRect(x: cx - side / 2, y: cy - side / 2, width: side, height: side)
    }

    public var controls: [Control] {
        (0..<colCenters.count * rowCenters.count).map(Control.key) + round.indices.map(Control.round)
            + stripCenters.indices.map(Control.strip) + [.knob]
    }

    // MARK: turning

    /// The pad's size as you see it.
    public func seenSize(_ o: Orientation) -> CGSize {
        o.turns % 2 == 0 ? CGSize(width: width, height: height) : CGSize(width: height, height: width)
    }

    /// An upright point as you see it on the turned pad (y down, turned clockwise).
    public func seen(_ p: CGPoint, _ o: Orientation) -> CGPoint {
        var q = p
        var size = CGSize(width: width, height: height)
        for _ in 0..<o.turns {
            q = CGPoint(x: size.height - q.y, y: q.x)
            size = CGSize(width: size.height, height: size.width)
        }
        return q
    }

    /// A point you see on the turned pad, as a point on the upright pad.
    public func upright(_ p: CGPoint, _ o: Orientation) -> CGPoint {
        var q = p
        var size = seenSize(o)
        for _ in 0..<o.turns {
            q = CGPoint(x: q.y, y: size.width - q.x)
            size = CGSize(width: size.height, height: size.width)
        }
        return q
    }

    /// An upright rect as you see it.
    public func seen(_ r: CGRect, _ o: Orientation) -> CGRect {
        let a = seen(CGPoint(x: r.minX, y: r.minY), o), b = seen(CGPoint(x: r.maxX, y: r.maxY), o)
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    /// The control under a point you see on the turned pad, in millimetres.
    public func control(at p: CGPoint, _ o: Orientation) -> Control? {
        let u = upright(p, o)
        func inCircle(_ c: Circle) -> Bool { (u.x - c.cx) * (u.x - c.cx) + (u.y - c.cy) * (u.y - c.cy) <= c.diameter * c.diameter / 4 }
        if inCircle(knob) { return .knob }
        if let i = round.firstIndex(where: inCircle) { return .round(i) }
        return controls.first { c in
            guard c.kind == .key || c.kind == .strip, let r = rect(c) else { return false }
            return r.contains(u)
        }
    }
}

public extension DeviceProfile {
    /// The physical layout of a model the app can draw.
    var geometry: PadGeometry { .n1 }
}
