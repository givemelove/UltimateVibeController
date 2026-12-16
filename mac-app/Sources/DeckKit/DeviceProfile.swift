// The physical facts about one model of pad. The N1 is the only one today; another device
// would be another profile, and the layout would map onto it.
import Foundation

public struct DeviceProfile: Equatable {
    public var name: String
    public var vendorId: Int
    public var productId: Int
    /// The vendor HID collection that carries commands and key reports.
    public var usagePage: Int
    public var outputReportSize: Int
    public var inputReportSize: Int

    public var rows: Int
    public var cols: Int
    public var keyCount: Int { rows * cols }
    public var keyPx: Int
    public var stripCount: Int
    public var stripFirstSlot: UInt8
    public var stripPx: Int

    public var firstKeyId: UInt8
    public var roundIds: [UInt8]
    public var roundAltIds: [UInt8]
    public var knobLeftIds: [UInt8]
    public var knobRightIds: [UInt8]
    public var knobPressIds: [UInt8]

    /// "identity": slot = key + 1 (N1 family). "flip-rows": rows counted from the bottom.
    public var slotScheme: String

    /// The 1-based image slot for a key, counted row-major from the top-left.
    public func slot(forKey index: Int) -> UInt8 {
        if slotScheme == "flip-rows" {
            let row = index / cols, col = index % cols
            return UInt8((rows - 1 - row) * cols + col + 1)
        }
        return UInt8(index + 1)
    }

    public func slot(forStrip i: Int) -> UInt8 { stripFirstSlot + UInt8(i) }

    public static let n1 = DeviceProfile(
        name: "VSD N1",
        vendorId: 0x5548, productId: 0x1002, usagePage: 0xFFA0,
        outputReportSize: 1024, inputReportSize: 512,
        rows: 5, cols: 3, keyPx: 96,
        stripCount: 3, stripFirstSlot: 16, stripPx: 80,
        firstKeyId: 0x01,
        roundIds: [0x1e, 0x1f], roundAltIds: [0x30, 0x31],
        knobLeftIds: [0x32, 0x50], knobRightIds: [0x33, 0x51], knobPressIds: [0x23, 0x35],
        slotScheme: "identity"
    )

    /// The N1 with the overrides config.json allows (keyPx, stripPx, slotScheme).
    public static func n1(config: DeckConfig) -> DeviceProfile {
        var p = DeviceProfile.n1
        if let v = config.keyPx { p.keyPx = v }
        if let v = config.stripPx { p.stripPx = v }
        if let v = config.slotScheme { p.slotScheme = v }
        return p
    }
}
