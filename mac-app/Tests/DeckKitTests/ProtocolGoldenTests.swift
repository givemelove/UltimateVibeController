// The Swift protocol must send exactly what the Node deck sends. The fixtures were recorded
// from src/protocol.js by tools/make-fixtures.js; regenerate them if that module changes.
import XCTest
@testable import DeckKit

final class ProtocolGoldenTests: XCTestCase {
    struct Fixture: Decodable {
        struct DecodeCase: Decodable {
            struct Ev: Decodable { let type: String; let index: Int?; let down: Bool?; let delta: Int?; let id: Int? }
            let report: String
            let events: [Ev]
        }
        let `init`: [String]
        let keyImage0: [String]
        let keyImage14: [String]
        let stripImage2: [String]
        let brightness37: [String]
        let clearKey4: [String]
        let clearAll: [String]
        let keepAlive: [String]
        let shutdown: [String]
        let image: String
        let decode: [DecodeCase]
    }

    static let fixture: Fixture = {
        let url = Bundle.module.url(forResource: "protocol", withExtension: "json", subdirectory: "Fixtures")!
        return try! JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
    }()
    var f: Fixture { Self.fixture }

    /// The sends of a sequence, as hex, ignoring the pauses.
    func sends(_ steps: [PadProtocol.Step]) -> [String] {
        steps.compactMap { if case .send(let d) = $0 { return d.hex } else { return nil } }
    }

    func testInitMatchesNode() {
        XCTAssertEqual(sends(PadProtocol.initSteps()), f.`init`)
    }

    func testInitSendsConnectBeforeModeWithPauses() {
        let steps = PadProtocol.initSteps()
        let connect = steps.firstIndex(of: .send(PadProtocol.keepAlive()))!
        let mode = steps.firstIndex(of: .send(PadProtocol.mode(0x33)))!
        XCTAssertLessThan(connect, mode)
        XCTAssertTrue(steps[connect..<mode].contains { if case .pause = $0 { return true } else { return false } })
    }

    func testImagesMatchNode() {
        let image = Data(hex: f.image)
        let p = DeviceProfile.n1
        XCTAssertEqual(sends(PadProtocol.imageSteps(image, slot: p.slot(forKey: 0))), f.keyImage0)
        XCTAssertEqual(sends(PadProtocol.imageSteps(image, slot: p.slot(forKey: 14))), f.keyImage14)
        XCTAssertEqual(sends(PadProtocol.imageSteps(image, slot: p.slot(forStrip: 2))), f.stripImage2)
    }

    func testSmallCommandsMatchNode() {
        XCTAssertEqual([PadProtocol.brightness(37).hex], f.brightness37)
        XCTAssertEqual(sends(PadProtocol.clearKeySteps(slot: DeviceProfile.n1.slot(forKey: 4))), f.clearKey4)
        XCTAssertEqual(sends(PadProtocol.clearAllSteps()), f.clearAll)
        XCTAssertEqual([PadProtocol.keepAlive().hex], f.keepAlive)
        XCTAssertEqual(sends(PadProtocol.shutdownSteps()), f.shutdown)
    }

    func testDecodeMatchesNode() {
        for c in f.decode {
            let got = PadProtocol.decode([UInt8](Data(hex: c.report)))
            let want: [PadProtocol.Event] = c.events.map { e in
                switch e.type {
                case "key": return .key(index: e.index!, down: e.down!)
                case "round": return .round(index: e.index!, down: e.down!)
                case "knob" where e.delta == 0: return .knobPress(down: e.down!)
                case "knob": return .knob(delta: e.delta!)
                default: return .unknown(id: UInt8(e.id!), down: e.down!)
                }
            }
            XCTAssertEqual(got, want, "report \(c.report)")
        }
    }

    /// LOG writes the boot logo to ROM and can brick the pad. Nothing here may build it.
    func testNothingBuildsLog() {
        let log = Data([0x43, 0x52, 0x54, 0x00, 0x00] + Array("LOG".utf8))
        let image = Data(hex: f.image)
        var all = PadProtocol.initSteps() + PadProtocol.imageSteps(image, slot: 1)
            + PadProtocol.clearAllSteps() + PadProtocol.shutdownSteps() + PadProtocol.clearKeySteps(slot: 3)
        all += [.send(PadProtocol.brightness(50)), .send(PadProtocol.keepAlive()), .send(PadProtocol.wake()),
                .send(PadProtocol.sleep()), .send(PadProtocol.goodbye()), .send(PadProtocol.commit())]
        for case .send(let d) in all { XCTAssertFalse(d.starts(with: log), d.hex) }
        let source = try! String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/DeckKit/PadProtocol.swift"), encoding: .utf8)
        XCTAssertFalse(source.contains("cmd(\"LOG\""), "PadProtocol must not have a LOG builder")
    }
}

extension Data {
    var hex: String { map { String(format: "%02x", $0) }.joined() }
    init(hex: String) {
        var bytes: [UInt8] = []
        var i = hex.startIndex
        while i < hex.endIndex {
            let j = hex.index(i, offsetBy: 2)
            bytes.append(UInt8(hex[i..<j], radix: 16)!)
            i = j
        }
        self.init(bytes)
    }
}
