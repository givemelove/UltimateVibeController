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

final class VoiceAndKnobTests: XCTestCase {
    // The default layout: round 0 is Voice, round 1 is Stop; strip 0 voice, 1 stop, 2 effort.
    func testVoiceTapStartsThenSends() {
        let f = DeckFixture()
        XCTAssertEqual(f.deck.press(round: 0, heldMs: 100), [.keys("#d")])
        XCTAssertTrue(f.deck.listening)
        XCTAssertTrue(f.deck.face(forStrip: 0).contains("LISTENING"))
        XCTAssertEqual(f.deck.press(round: 0, heldMs: 100), [.keys("#d"), .pause(1.0), .keys("{ENTER}")])
        XCTAssertFalse(f.deck.listening)
        XCTAssertTrue(f.deck.face(forStrip: 0).contains(">VOICE<"))
    }

    func testVoiceTapSendsFalseLeavesTheTextAndHoldSends() {
        let f = DeckFixture(config: ["voiceTapSends": false, "voiceSendMs": 800])
        _ = f.deck.press(round: 0, heldMs: 100)
        XCTAssertEqual(f.deck.press(round: 0, heldMs: 100), [.keys("#d")])
        _ = f.deck.press(round: 0, heldMs: 100)
        XCTAssertEqual(f.deck.press(round: 0, heldMs: 900), [.keys("#d"), .pause(2.3), .keys("{ENTER}")])
    }

    func testStopOrRejectCancelsDictation() {
        let f = DeckFixture()
        _ = f.deck.press(round: 0, heldMs: 100)
        XCTAssertEqual(f.deck.press(round: 1, heldMs: 100), [.keys("{ESC}")])
        XCTAssertFalse(f.deck.listening)
        XCTAssertEqual(f.deck.press(round: 1, heldMs: 100), [.keys("{ESC}")], "Stop when not dictating")
        _ = f.deck.press(round: 0, heldMs: 100)
        XCTAssertEqual(f.tap(f.key(.reject)), [.keys("{ESC}")])
        XCTAssertEqual(f.tap(f.key(.reject)), [.keys("#.")], "Reject again denies")
    }

    func testKnobPicksEffortAndSendsAfterAPause() {
        let f = DeckFixture()
        f.deck.turn(1)
        XCTAssertEqual(f.deck.effortPick, "xhigh")
        XCTAssertTrue(f.deck.face(forStrip: 2).contains(">xhigh<"))
        XCTAssertTrue(f.deck.face(forStrip: 2).contains(Faces.colors["input"]!), "pending colour")
        f.clock += 1.5
        f.deck.turn(1)
        f.clock += 1.5
        XCTAssertEqual(f.deck.due(), [], "each turn restarts the pause")
        f.clock += 0.6
        XCTAssertEqual(f.deck.due(), [.type("/effort max", enter: true)])
        XCTAssertNil(f.deck.effortPick)
        f.deck.turn(5)
        XCTAssertEqual(f.deck.effortPick, "xhigh", "one detent per report, whatever the delta")
        f.deck.turn(-1)
        XCTAssertNil(f.deck.effortPick, "turning back to the current level is no pick")
    }

    func testKnobPressSendsNowAndPicksLapse() {
        let f = DeckFixture(config: ["effortApplyMs": 0])
        f.deck.turn(-1)
        XCTAssertEqual(f.deck.pressKnob(), [.type("/effort medium", enter: true)])
        XCTAssertEqual(f.deck.pressKnob(), [])
        f.deck.turn(-1)
        f.clock += 10
        XCTAssertEqual(f.deck.due(), [], "0 disables sending after a pause")
        f.clock += 6
        _ = f.deck.due()
        XCTAssertNil(f.deck.effortPick, "dropped after 15 s")
    }

    /// The app's record keeps the starting effort, so the deck must remember what it sent.
    func testSentEffortStaysOnTheStripUntilTheRecordChanges() {
        let f = DeckFixture()
        var r = SessionRecord()
        r.id = "local_r"; r.effort = "high"; r.lastActivityAt = f.nowMs; r.lastFocusedAt = f.nowMs
        f.store.apply(Snapshot(now: f.nowMs, records: [r], hooks: []))
        f.deck.turn(-1)
        XCTAssertEqual(f.deck.pressKnob(), [.type("/effort medium", enter: true)])
        f.store.apply(Snapshot(now: f.nowMs, records: [r], hooks: []))
        XCTAssertTrue(f.deck.face(forStrip: 2).contains(">medium<"), "stays on what was sent")
        f.deck.turn(-1)
        XCTAssertEqual(f.deck.effortPick, "low", "the next turn starts from the sent level")
        _ = f.deck.pressKnob()
        // Another session: its own level.
        var other = r; other.id = "local_o"; other.lastFocusedAt = f.nowMs + 1
        f.store.apply(Snapshot(now: f.nowMs, records: [r, other], hooks: []))
        XCTAssertTrue(f.deck.face(forStrip: 2).contains(">high<"))
        // Back to the first, whose record now says max: the record wins.
        r.effort = "max"; r.lastFocusedAt = f.nowMs + 2
        f.store.apply(Snapshot(now: f.nowMs, records: [r, other], hooks: []))
        XCTAssertTrue(f.deck.face(forStrip: 2).contains(">max<"))
    }

    func testEffortStartsFromTheOpenSession() {
        let f = DeckFixture()
        var r = SessionRecord()
        r.id = "local_r"; r.effort = "low"; r.lastActivityAt = f.nowMs; r.lastFocusedAt = f.nowMs
        f.store.apply(Snapshot(now: f.nowMs, records: [r], hooks: []))
        XCTAssertTrue(f.deck.face(forStrip: 2).contains(">low<"))
        f.deck.turn(1)
        XCTAssertEqual(f.deck.effortPick, "medium")
    }
}
