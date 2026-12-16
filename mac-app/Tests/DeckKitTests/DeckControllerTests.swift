import XCTest
@testable import DeckKit

/// Drives the deck core with a fake session list and clock, the way the pad would.
final class Clock { var now = Date(millis: 1_800_000_000_000) }

final class DeckFixture {
    let time = Clock()
    var clock: Date { get { time.now } set { time.now = newValue } }
    let store: SessionStore
    let deck: DeckController
    let map: KeyMap

    init(rotate: Int = 270, config: [String: Any] = ["keyTheme": "dark"], slotCount: Int = 48) {
        var cfg = SessionConfig()
        cfg.slotCount = slotCount
        store = SessionStore(cfg: cfg, file: nil)
        map = try! Layout.default(config: DeckConfig(raw: ["rotate": rotate])).keyMap()
        var c = config
        c["rotate"] = rotate
        let time = self.time
        deck = DeckController(keyMap: map, config: DeckConfig(raw: c), store: store, now: { time.now })
    }

    var nowMs: Millis { clock.millis }

    /// Sessions on the board, one hook state each, newest first.
    func sessions(_ list: [(key: String, state: String)], hostIds: Bool = true) {
        var hooks: [HookState] = []
        for (i, s) in list.enumerated() {
            var h = HookState()
            h.key = s.key
            h.hostSessionId = hostIds && s.key.hasPrefix("local_") ? s.key : ""
            h.cliSessionId = "cli-\(s.key)"
            h.cwd = "/Users/x/git/proj\(i % 2)"
            h.state = s.state
            h.firstPrompt = "Prompt \(s.key)"
            h.at = nowMs - Double(i + 1) * 1000
            hooks.append(h)
        }
        store.apply(Snapshot(now: nowMs, records: [], hooks: hooks))
    }

    func key(_ a: Action, _ nth: Int = 0) -> Int { map.keys.filter { $0.action == a }[nth].index }
    func slotKey(_ n: Int) -> Int { map.keys.first { $0.slot == n }!.index }
    func tap(_ i: Int) -> [DeckAction] { deck.press(key: i, heldMs: 100) }
    func hold(_ i: Int) -> [DeckAction] { deck.press(key: i, heldMs: 800) }
}

final class DeckControllerTests: XCTestCase {
    func testSlotsShowSessionsInSlotOrder() {
        let f = DeckFixture()
        f.sessions([("local_a", "working"), ("local_b", "input"), ("cli_c", "error")])
        XCTAssertEqual(f.store.slots.prefix(3), ["local_a", "local_b", "cli_c"])
        XCTAssertTrue(f.deck.face(forKey: f.slotKey(0)).contains(">local_a<"))
        XCTAssertTrue(f.deck.face(forKey: f.slotKey(1)).contains("needs you"))
        XCTAssertTrue(f.deck.face(forKey: f.slotKey(2)).contains("error"))
        XCTAssertTrue(f.deck.face(forKey: f.slotKey(3)).contains("stroke-dasharray"), "empty slot")
    }

    func testTapJumpsToTheSession() {
        let f = DeckFixture()
        f.sessions([("local_a", "working"), ("cli_c", "error")])
        XCTAssertEqual(f.tap(f.slotKey(0)), [.open("claude://code/continue?session=local_a")])
        XCTAssertEqual(f.tap(f.slotKey(1)), [.open("claude://resume?session=cli-cli_c")])
        XCTAssertTrue(f.deck.face(forKey: f.slotKey(0)).contains("opacity=\"0.28\""), "flashes")
        f.clock += 1
        XCTAssertFalse(f.deck.face(forKey: f.slotKey(0)).contains("opacity=\"0.28\""), "flash ends")
    }

    func testEmptySlotFlashesRed() {
        let f = DeckFixture()
        XCTAssertEqual(f.tap(f.slotKey(0)), [])
        XCTAssertTrue(f.deck.face(forKey: f.slotKey(0)).contains(Faces.colors["error"]!))
    }

    func testHoldHidesUntilNewActivity() {
        let f = DeckFixture()
        f.sessions([("local_a", "working"), ("local_b", "input")])
        XCTAssertEqual(f.hold(f.slotKey(0)), [])
        XCTAssertEqual(f.store.slots.prefix(2), ["local_b", nil])
        f.sessions([("local_a", "working"), ("local_b", "input")])
        XCTAssertEqual(f.store.slots.prefix(2), ["local_b", nil], "still hidden")
        f.clock += 10
        f.sessions([("local_a", "working"), ("local_b", "input")]) // newer hook times: new activity
        XCTAssertEqual(Set(f.store.slots.prefix(2).compactMap { $0 }), ["local_a", "local_b"])
    }

    func testPagingAndStepBack() {
        let f = DeckFixture()
        f.sessions((0..<8).map { ("local_\($0)", "working") })
        XCTAssertEqual(f.deck.pageCount, 2)
        let page = f.key(.page)
        XCTAssertTrue(f.deck.face(forKey: page).contains("PAGE 1/2"))
        _ = f.tap(page)
        XCTAssertEqual(f.deck.page, 1)
        XCTAssertTrue(f.deck.face(forKey: f.slotKey(0)).contains(">local_6<"))
        XCTAssertTrue(f.deck.face(forKey: f.slotKey(2)).contains("stroke-dasharray"))
        f.sessions((0..<5).map { ("local_\($0)", "working") }) // sessions left
        _ = f.deck.face(forKey: page)
        XCTAssertEqual(f.deck.page, 0)
        _ = f.tap(page)
        XCTAssertEqual(f.deck.page, 0, "one page wraps to itself")
    }

    func testNewOpensInTheChosenProject() {
        let f = DeckFixture()
        XCTAssertEqual(f.tap(f.key(.new)), [.open("claude://code/new")])
        f.sessions([("local_a", "working"), ("local_b", "working")])
        f.store.cycleProject()
        f.sessions([("local_a", "working"), ("local_b", "working")])
        XCTAssertEqual(f.tap(f.key(.new)), [.open("claude://code/new?folder=%2FUsers%2Fx%2Fgit%2Fproj\(f.store.projectName.last!)")])
    }
}
