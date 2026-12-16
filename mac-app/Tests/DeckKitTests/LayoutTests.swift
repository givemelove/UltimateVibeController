import XCTest
@testable import DeckKit

final class LayoutTests: XCTestCase {
    /// The Node deck with rotate 270 and slotOrder [4,1,5,2,6,3]: each physical key's action
    /// and slot number, from src/keymap.js.
    func testDefaultReproducesTheNodeDeckOnItsSide() throws {
        let layout = Layout.default(config: DeckConfig(raw: ["rotate": 270, "slotOrder": [4, 1, 5, 2, 6, 3]]))
        XCTAssertEqual(layout.orientation, .knobRight)
        let map = try layout.keyMap()
        let node: [Action] = [.slot, .slot, .slot, .slot, .slot, .slot, .model, .compact, .page,
                              .archive, .next, .project, .new, .approve, .reject]
        XCTAssertEqual(map.keys.map(\.action), node)
        // keymap.js: k.slot = slotOrder.indexOf(gridSlot + 1)
        let order = [4, 1, 5, 2, 6, 3]
        XCTAssertEqual(map.keys.prefix(6).map(\.slot), (0..<6).map { order.firstIndex(of: $0 + 1) })
        XCTAssertEqual(map.slotsPerPage, 6)
        XCTAssertEqual(map.imageTurns, 3) // rotate 270
        // As seen: three rows of five, slots on the right.
        XCTAssertEqual(layout.grid.map { $0.map(\.action.rawValue) }, [
            ["new", "archive", "model", "slot", "slot"],
            ["approve", "next", "compact", "slot", "slot"],
            ["reject", "project", "page", "slot", "slot"],
        ])
    }

    func testDefaultUprightIsTheNodeGrid() throws {
        let map = try Layout.default(config: DeckConfig()).keyMap()
        XCTAssertEqual(map.keys.map(\.action), Layout.nodeGrid.flatMap { $0 })
        XCTAssertEqual(map.keys.prefix(6).map(\.slot), [0, 1, 2, 3, 4, 5])
        XCTAssertEqual(map.imageTurns, 0)
    }

    func testEveryOrientationKeepsKeysOnTheirButtons() throws {
        let upright = Layout.default(config: DeckConfig())
        let base = try upright.keyMap()
        for o in Orientation.allCases {
            let turned = upright.turned(to: o)
            let map = try turned.keyMap()
            XCTAssertEqual(map.keys.map(\.action), base.keys.map(\.action), "\(o)")
            XCTAssertEqual(map.imageTurns, (4 - o.turns) % 4)
            XCTAssertEqual(turned.turned(to: .knobTop), upright, "\(o) round trip")
            XCTAssertEqual(Set(map.keys.compactMap(\.slot)), Set(0..<6))
        }
    }

    func testSlotsAreNumberedInReadingOrderAsSeen() throws {
        // Upside down: the slot rows are at the bottom, read left to right as seen.
        let map = try Layout.default(config: DeckConfig()).turned(to: .knobBottom).keyMap()
        // Physical key 14 (bottom-right upright) is top-left as seen; slots are physical 0..5.
        XCTAssertEqual(map.keys[5].slot, 0) // physical r1c2 is seen at r3c0, the first slot
        XCTAssertEqual(map.keys[0].slot, 5) // physical r0c0 is seen last
    }

    func testFileRoundTripsWithShortcutOverrides() throws {
        var layout = Layout.default(config: DeckConfig(raw: ["rotate": 270]))
        layout.grid[1][0] = KeySpec(.approve, keys: "#{ENTER}")
        let back = try Layout.parse(layout.json())
        XCTAssertEqual(back, layout)
        XCTAssertEqual(try back.keyMap().keys.first { $0.action == .approve }?.keys, "#{ENTER}")
    }

    func testBadFilesExplainThemselves() {
        XCTAssertThrowsError(try Layout.parse(Data("{".utf8)))
        XCTAssertThrowsError(try Layout.parse(Data(#"{"grid":[["ship"]]}"#.utf8))) { e in
            XCTAssertTrue("\(e)".contains("unknown action ship"))
        }
        let wrong = try! Layout.parse(Data(#"{"orientation":"knob-top","grid":[["slot","slot"]]}"#.utf8))
        XCTAssertThrowsError(try wrong.keyMap()) { e in XCTAssertTrue("\(e)".contains("5 rows of 3")) }
    }

    func testStoreKeepsTheLastGoodLayoutAndRemembersOrientation() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("layout-\(UUID().uuidString)/layout.json")
        let store = LayoutStore(url: url, config: DeckConfig(raw: ["rotate": 270]))
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path)) // written on first run
        XCTAssertNil(store.problem)
        try Data("not json".utf8).write(to: url)
        XCTAssertFalse(store.reload())
        XCTAssertNotNil(store.problem)
        XCTAssertEqual(store.layout.orientation, .knobRight)
        store.setOrientation(.knobTop)
        XCTAssertNil(store.problem)
        let again = LayoutStore(url: url, config: DeckConfig(raw: ["rotate": 270]))
        XCTAssertEqual(again.layout.orientation, .knobTop)
        XCTAssertEqual(again.keyMap.keys.map(\.action), store.keyMap.keys.map(\.action))
    }

    func testImagesTurnClockwise() throws {
        // A 2x1 image, red on the left: a quarter turn clockwise puts red on top.
        let ctx = CGContext(data: nil, width: 2, height: 1, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 1, y: 0, width: 1, height: 1))
        let out = FaceRasterizer.rotated(ctx.makeImage()!, quarterTurns: 1)
        XCTAssertEqual(out.width, 1); XCTAssertEqual(out.height, 2)
        let px = pixels(out)
        XCTAssertEqual(px[0].r, 255, "top pixel should be red") // row 0 is the top in memory
        XCTAssertEqual(px[1].b, 255, "bottom pixel should be blue")
    }

    func pixels(_ img: CGImage) -> [(r: UInt8, g: UInt8, b: UInt8)] {
        var data = [UInt8](repeating: 0, count: img.width * img.height * 4)
        let ctx = CGContext(data: &data, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: img.width * 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
        return stride(from: 0, to: data.count, by: 4).map { (data[$0], data[$0 + 1], data[$0 + 2]) }
    }
}

final class PadPainterTests: XCTestCase {
    func testSendsOnlyChangedFacesAndEverythingAfterReset() throws {
        let rec = Recorder()
        let conn = PadConnection(profile: .n1, writer: rec)
        let map = try Layout.default(config: DeckConfig(raw: ["rotate": 270])).keyMap()
        let deck = DeckController(keyMap: map, config: DeckConfig(raw: ["keyTheme": "dark"]), store: SessionStore(cfg: SessionConfig(), file: nil))
        let painter = PadPainter()
        XCTAssertEqual(painter.paint(deck, on: conn), 15 + 3)
        XCTAssertEqual(painter.paint(deck, on: conn), 0)
        painter.reset()
        XCTAssertEqual(painter.paint(deck, on: conn), 18)
        conn.flush()
        XCTAssertGreaterThan(rec.reports.count, 18 * 3)
    }

    func testKeysShowTheirActions() throws {
        let map = try Layout.default(config: DeckConfig(raw: ["rotate": 270])).keyMap()
        let deck = DeckController(keyMap: map, config: DeckConfig(raw: ["keyTheme": "dark"]), store: SessionStore(cfg: SessionConfig(), file: nil))
        let approve = map.keys.first { $0.action == .approve }!.index
        XCTAssertEqual(deck.face(forKey: approve), Faces(dark: true).command("approve", label: "Approve", size: 96))
        XCTAssertTrue(deck.face(forStrip: 2).contains("EFFORT"))
    }
}
