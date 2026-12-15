import XCTest
@testable import DeckKit

final class Recorder: ReportWriter {
    private let lock = NSLock()
    private var _reports: [Data] = []
    var reports: [Data] { lock.withLock { _reports } }
    func write(_ report: Data) throws { lock.withLock { _reports.append(report) } }
}

final class PadConnectionTests: XCTestCase {
    func testReportsArePaddedToFullSize() {
        let rec = Recorder()
        let pad = PadConnection(profile: .n1, writer: rec)
        pad.setBrightness(40)
        pad.flush()
        XCTAssertEqual(rec.reports.count, 1)
        XCTAssertEqual(rec.reports[0].count, 1024)
        XCTAssertEqual(rec.reports[0].prefix(11), PadProtocol.brightness(40))
        XCTAssertTrue(rec.reports[0].dropFirst(11).allSatisfy { $0 == 0 })
    }

    func testImageIsNeverSplitByOtherWrites() {
        let rec = Recorder()
        let pad = PadConnection(profile: .n1, writer: rec)
        let jpeg = Data(repeating: 0xAB, count: 3000)
        DispatchQueue.concurrentPerform(iterations: 8) { i in
            if i % 2 == 0 { pad.setKeyImage(i, jpeg: jpeg) } else { pad.setBrightness(i) }
        }
        pad.flush()
        let reports = rec.reports
        for (n, r) in reports.enumerated() where r.prefix(8) == PadProtocol.beginImage(length: 3000, slot: 0).prefix(8) {
            // BAT, three data chunks, then STP: nothing in between.
            XCTAssertEqual(reports[n + 1].prefix(4), Data([0xAB, 0xAB, 0xAB, 0xAB]))
            XCTAssertEqual(reports[n + 2].prefix(4), Data([0xAB, 0xAB, 0xAB, 0xAB]))
            XCTAssertEqual(reports[n + 3].prefix(4), Data([0xAB, 0xAB, 0xAB, 0xAB]))
            XCTAssertEqual(reports[n + 4].prefix(8), PadProtocol.commit())
        }
        XCTAssertEqual(reports.count, 4 * 5 + 4)
    }

    func testShutdownSaysGoodbyeThenStopsWriting() {
        let rec = Recorder()
        let pad = PadConnection(profile: .n1, writer: rec)
        pad.shutdown()
        pad.setBrightness(10)
        pad.flush()
        let want = [PadProtocol.goodbye(), PadProtocol.sleep()]
        XCTAssertEqual(rec.reports.count, want.count)
        for (got, w) in zip(rec.reports, want) { XCTAssertEqual(got.prefix(w.count), w) }
    }

    func testHeldKeysCollapseToOneDownAndOneUp() {
        let pad = PadConnection(profile: .n1, writer: Recorder())
        let down: [UInt8] = [0x41, 0x43, 0x4b, 0, 0, 0x4f, 0x4b, 0, 0, 0x05, 0x01, 0]
        var up = down; up[10] = 0
        XCTAssertEqual(pad.handle(report: down), [.key(index: 4, down: true)])
        XCTAssertEqual(pad.handle(report: down), [])
        XCTAssertEqual(pad.handle(report: up), [.key(index: 4, down: false)])
        XCTAssertEqual(pad.handle(report: up), [])
    }

    func testSlotSchemes() {
        var p = DeviceProfile.n1
        XCTAssertEqual((0..<15).map { p.slot(forKey: $0) }, (1...15).map { UInt8($0) })
        p.slotScheme = "flip-rows"
        XCTAssertEqual(p.slot(forKey: 0), 13)
        XCTAssertEqual(p.slot(forKey: 14), 3)
        XCTAssertEqual(DeviceProfile.n1.slot(forStrip: 0), 16)
    }
}

final class DriverLockTests: XCTestCase {
    var url: URL!
    override func setUp() {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("lock-\(UUID().uuidString)/deck.pid")
    }

    func testTakesAFreeLock() {
        XCTAssertEqual(DriverLock.claim(at: url), .acquired)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), String(getpid()))
    }

    func testRefusesALiveHolder() throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "1".write(to: url, atomically: true, encoding: .utf8) // launchd: always alive
        XCTAssertEqual(DriverLock.claim(at: url), .heldBy(pid: 1))
    }

    func testTakesOverADeadHolder() throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "99999999".write(to: url, atomically: true, encoding: .utf8)
        XCTAssertEqual(DriverLock.claim(at: url), .acquired)
    }

    func testReleaseOnlyRemovesOurOwnLock() throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "1".write(to: url, atomically: true, encoding: .utf8)
        DriverLock.release(at: url)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }
}

final class FaceEncoderTests: XCTestCase {
    func testNoisyFaceStaysUnderTheLimit() {
        let px = 96
        let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        var rng = SystemRandomNumberGenerator()
        for y in 0..<px { for x in 0..<px {
            ctx.setFillColor(CGColor(red: .random(in: 0...1, using: &rng), green: .random(in: 0...1, using: &rng),
                                     blue: .random(in: 0...1, using: &rng), alpha: 1))
            ctx.fill(CGRect(x: x, y: y, width: 1, height: 1))
        } }
        let jpeg = FaceEncoder.padJPEG(ctx.makeImage()!)!
        XCTAssertLessThanOrEqual(jpeg.count, PadProtocol.maxJPEG)
        XCTAssertEqual(Array(jpeg.prefix(2)), [0xFF, 0xD8])
    }
}

final class DeckConfigTests: XCTestCase {
    func testReadsOverridesAndDefaults() {
        let c = DeckConfig(raw: ["keyPx": 100, "brightness": 80, "modeByte": 0x34, "voiceTapSends": false])
        XCTAssertEqual(c.keyPx, 100)
        XCTAssertEqual(c.brightness, 80)
        XCTAssertEqual(c.modeByte, 0x34)
        XCTAssertEqual(DeviceProfile.n1(config: c).keyPx, 100)
        let d = DeckConfig()
        XCTAssertEqual(d.brightness, 60)
        XCTAssertEqual(d.modeByte, 0x33)
        XCTAssertNil(d.keyPx)
    }
}
