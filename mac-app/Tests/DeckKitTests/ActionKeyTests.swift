import XCTest
@testable import DeckKit

final class SendKeysTests: XCTestCase {
    func testParsesTheMacShortcuts() throws {
        XCTAssertEqual(try SendKeys.parse("#{ENTER}{WAIT 450}#{ENTER}"),
                       [.key(code: 36, flags: .maskCommand), .wait(0.45), .key(code: 36, flags: .maskCommand)])
        XCTAssertEqual(try SendKeys.parse("#."), [.key(code: 47, flags: .maskCommand)])
        XCTAssertEqual(try SendKeys.parse("{ESC}"), [.key(code: 53, flags: [])])
        XCTAssertEqual(try SendKeys.parse("#a{BACKSPACE}"), [.key(code: 0, flags: .maskCommand), .key(code: 51, flags: [])])
        XCTAssertEqual(try SendKeys.parse("#%a"), [.key(code: 0, flags: [.maskCommand, .maskAlternate])])
        XCTAssertEqual(try SendKeys.parse("^+t"), [.key(code: 17, flags: [.maskControl, .maskShift])])
        XCTAssertEqual(try SendKeys.parse("A"), [.key(code: 0, flags: .maskShift)])
        XCTAssertThrowsError(try SendKeys.parse("{NOPE}"))
    }
}

final class ActionKeyTests: XCTestCase {
    func testActionKeysSendClaudesShortcuts() {
        let f = DeckFixture()
        XCTAssertEqual(f.tap(f.key(.approve)), [.keys("#{ENTER}{WAIT 450}#{ENTER}")])
        XCTAssertEqual(f.tap(f.key(.reject)), [.keys("#.")])
        XCTAssertEqual(f.hold(f.key(.reject)), [.keys("#a{BACKSPACE}")])
        XCTAssertEqual(f.tap(f.key(.archive)), [.keys("#%a")])
        XCTAssertEqual(f.tap(f.key(.compact)), [.type("/compact", enter: true)])
        XCTAssertEqual(f.hold(f.key(.compact)), [.type("/code-review", enter: true)])
        XCTAssertTrue(f.deck.face(forKey: f.key(.approve)).contains("opacity=\"0.28\""), "flashes")
    }

    func testConfigShortcutsAndLayoutKeysOverride() throws {
        let f = DeckFixture(config: ["shortcuts": ["reject": "{ESC}", "archive": "^%a"]])
        XCTAssertEqual(f.tap(f.key(.reject)), [.keys("{ESC}")])
        XCTAssertEqual(f.tap(f.key(.archive)), [.keys("^%a")])
        var layout = Layout.default(config: DeckConfig(raw: ["rotate": 270]))
        for r in layout.grid.indices { for c in layout.grid[r].indices where layout.grid[r][c].action == .approve {
            layout.grid[r][c].keys = "#{ENTER}"
        } }
        f.deck.setKeyMap(try layout.keyMap())
        XCTAssertEqual(f.tap(f.key(.approve)), [.keys("#{ENTER}")])
    }
}

final class SessionKeyTests: XCTestCase {
    func focus(_ f: DeckFixture, model: String) {
        var r = SessionRecord()
        r.id = "local_rec"; r.title = "Open one"; r.cwd = "/Users/x/git/proj0"; r.root = r.cwd; r.model = model
        r.lastActivityAt = f.nowMs - 1000; r.lastFocusedAt = f.nowMs - 500
        f.store.apply(Snapshot(now: f.nowMs, records: [r], hooks: []))
    }

    func testModelShowsTheOpenSessionAndCycles() {
        let f = DeckFixture()
        let model = f.key(.model)
        focus(f, model: "claude-sonnet-5-5")
        XCTAssertTrue(f.deck.face(forKey: model).contains(">sonnet 5.5<"))
        XCTAssertEqual(f.tap(model), [.type("/model haiku", enter: true)])
        XCTAssertTrue(f.deck.face(forKey: model).contains("SENDING"))
        focus(f, model: "claude-haiku-5-5") // the record catches up
        XCTAssertFalse(f.deck.face(forKey: model).contains("SENDING"))
        XCTAssertEqual(f.hold(model), [.type("/model opus", enter: true)])
        f.clock += 9 // never caught up: the pick lapses
        XCTAssertTrue(f.deck.face(forKey: model).contains(">haiku 5.5<"))
        focus(f, model: "claude-fable-5-2")
        XCTAssertEqual(f.tap(model), [.type("/model opus", enter: true)], "wraps round")
    }

    func testNeedsYouCountsAndWalksTheQueue() {
        let f = DeckFixture()
        let next = f.key(.next)
        XCTAssertTrue(f.deck.face(forKey: next).contains("ALL CLEAR"))
        XCTAssertEqual(f.tap(next), [])
        f.sessions([("local_a", "input"), ("local_b", "working"), ("local_c", "error")])
        let face = f.deck.face(forKey: next)
        XCTAssertTrue(face.contains("NEEDS YOU") && face.contains(">2<") && face.contains(Faces.colors["error"]!))
        // Longest wait first: local_c's hook is older.
        XCTAssertEqual(f.tap(next), [.open("claude://code/continue?session=local_c")])
        XCTAssertEqual(f.tap(next), [.open("claude://code/continue?session=local_a")])
        XCTAssertEqual(f.tap(next), [.open("claude://code/continue?session=local_c")])
    }

    func testProjectCyclesAndHoldShowsAll() {
        let f = DeckFixture()
        let project = f.key(.project)
        f.sessions([("local_a", "input"), ("local_b", "working"), ("local_c", "input")])
        XCTAssertTrue(f.deck.face(forKey: project).contains(">ALL<"))
        _ = f.tap(project)
        f.sessions([("local_a", "input"), ("local_b", "working"), ("local_c", "input")])
        XCTAssertEqual(f.store.projectName, "proj0")
        let face = f.deck.face(forKey: project)
        XCTAssertTrue(face.contains(">proj0<") && face.contains("PROJECT 1/2"))
        XCTAssertTrue(face.contains(">2<"), "two need you here")
        XCTAssertEqual(f.store.slots.prefix(3), ["local_a", "local_c", nil])
        _ = f.hold(project)
        XCTAssertEqual(f.store.projectName, "")
        XCTAssertEqual(f.deck.page, 0)
    }
}
