// The wire format for the VSD N1 (HOTSPOTEK 0x5548:0x1002), ported from src/protocol.js.
// This is the only file that knows about command bytes. Tests compare every builder here
// with bytes recorded from the Node module (Tests/DeckKitTests/Fixtures/protocol.json).
//
// There is deliberately no builder for LOG: it writes the boot logo to ROM and can brick
// the pad. A test checks that no output of this file starts with it.
import Foundation

public enum PadProtocol {
    /// Every command is "CRT\0\0", the verb, then its arguments. The transport pads it.
    static let crt: [UInt8] = [0x43, 0x52, 0x54, 0x00, 0x00]
    public static let packet = 1024
    public static let maxJPEG = 9000
    public static let qualitySteps: [Int] = [90, 80, 70, 60, 50, 40, 30, 20]
    /// The vendor heartbeat is every 10 s; the firmware drops to its screensaver after
    /// 2 to 3 s without one on some units. 2 s satisfies both.
    public static let keepAliveInterval: TimeInterval = 2.0
    /// Dock mode: the host owns the screens and key presses arrive on the vendor channel.
    public static let modeDock: UInt8 = 0x33

    static func cmd(_ verb: String, _ args: [UInt8] = []) -> Data {
        Data(crt + Array(verb.utf8) + args)
    }

    public static func mode(_ byte: UInt8) -> Data { cmd("MOD", [0, 0, byte]) }
    public static func wake() -> Data { cmd("DIS") }
    public static func sleep() -> Data { cmd("HAN") }
    /// 0...100, not 0...255.
    public static func brightness(_ percent: Int) -> Data { cmd("LIG", [0, 0, UInt8(max(0, min(100, percent)))]) }
    /// Slot 0xFF clears every key.
    public static func clear(_ slot: UInt8) -> Data { cmd("CLE", [0, 0, 0, slot]) }
    /// Nothing appears until this.
    public static func commit() -> Data { cmd("STP") }
    public static func keepAlive() -> Data { cmd("CONNECT") }
    public static func goodbye() -> Data { cmd("CLE", [0, 0] + Array("DC".utf8)) }
    /// BAT: 4-byte big-endian payload length, then the 1-based image slot.
    public static func beginImage(length: Int, slot: UInt8) -> Data {
        let n = UInt32(length)
        return cmd("BAT", [UInt8(n >> 24 & 0xff), UInt8(n >> 16 & 0xff), UInt8(n >> 8 & 0xff), UInt8(n & 0xff), slot])
    }

    // MARK: sequences

    /// One step of a sequence the transport plays in order on its write queue.
    public enum Step: Equatable {
        case send(Data)
        case pause(TimeInterval)
    }

    /// ORDER MATTERS. The pad ignores MOD until the host has announced itself with CONNECT,
    /// and the pauses are needed for the mode switch to take. Proven on the hardware.
    public static func initSteps(modeByte: UInt8 = modeDock, brightness percent: Int = 60) -> [Step] {
        [
            .pause(0.15),
            .send(keepAlive()),
            .pause(0.3),
            .send(keepAlive()),
            .send(mode(modeByte)),
            .pause(0.3),
            .send(wake()),
            .send(brightness(percent)),
            .send(clear(0xff)),
            .pause(0.2),
            .send(commit()),
            .pause(0.3),
            .send(keepAlive()),
        ]
    }

    /// BAT, the JPEG in headerless 1024-byte chunks, then STP. Nothing may be written
    /// between these, or the frame is corrupt.
    public static func imageSteps(_ jpeg: Data, slot: UInt8) -> [Step] {
        var steps: [Step] = [.send(beginImage(length: jpeg.count, slot: slot))]
        var offset = 0
        while offset < jpeg.count {
            let end = min(offset + packet, jpeg.count)
            steps.append(.send(jpeg.subdata(in: (jpeg.startIndex + offset)..<(jpeg.startIndex + end))))
            offset = end
        }
        steps.append(.send(commit()))
        return steps
    }

    public static func clearKeySteps(slot: UInt8) -> [Step] { [.send(clear(slot)), .send(commit())] }
    public static func clearAllSteps() -> [Step] { [.send(clear(0xff)), .send(commit())] }
    /// Back to the pad's idle logo, then sleep the panel.
    public static func shutdownSteps() -> [Step] { [.send(goodbye()), .send(sleep())] }
    /// Screens dark while the Mac sleeps or is locked: brightness to 0, then the panel off.
    public static func sleepSteps() -> [Step] { [.send(brightness(0)), .send(sleep())] }
    /// Panel on and brightness back; the app redraws every face after this.
    public static func wakeSteps(brightness percent: Int) -> [Step] { [.send(wake()), .send(brightness(percent))] }

    // MARK: input

    public enum Event: Equatable {
        case key(index: Int, down: Bool)
        case round(index: Int, down: Bool)
        case knob(delta: Int)
        case knobPress(down: Bool)
        case unknown(id: UInt8, down: Bool)
    }

    /// 512-byte input report: "ACK\0\0OK\0\0", the control id at byte 9, press or release at 10.
    public static func decode(_ report: [UInt8], profile: DeviceProfile = .n1) -> [Event] {
        guard report.count >= 11, report[0] == 0x41, report[1] == 0x43, report[2] == 0x4b else { return [] }
        let id = report[9]
        let down = report[10] != 0
        if id == 0x00 || id == 0xff { return [] } // nothing pressed, or a write acknowledgement
        if id >= profile.firstKeyId, Int(id) < Int(profile.firstKeyId) + profile.keyCount {
            return [.key(index: Int(id - profile.firstKeyId), down: down)]
        }
        if let i = profile.roundIds.firstIndex(of: id) ?? profile.roundAltIds.firstIndex(of: id) {
            return [.round(index: i, down: down)]
        }
        // One report per detent, and byte 10 is always 0 for a turn: never gate turns on it.
        if profile.knobLeftIds.contains(id) { return [.knob(delta: -1)] }
        if profile.knobRightIds.contains(id) { return [.knob(delta: 1)] }
        if profile.knobPressIds.contains(id) { return [.knobPress(down: down)] }
        return [.unknown(id: id, down: down)]
    }
}
