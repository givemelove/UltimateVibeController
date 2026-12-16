import XCTest
@testable import DeckKit

/// v0.3: hold actions, general actions, and the version 2 file.
final class ActionsTests: XCTestCase {
    var dir: URL!
    var store: ConfigStore!
    var editor: PadEditor!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("actions-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let config = dir.appendingPathComponent("config.json")
        try! Data(ConfigTests.liveConfig.utf8).write(to: config)
        store = ConfigStore(url: dir.appendingPathComponent("deck.json"), layoutURL: dir.appendingPathComponent("none.json"), configURL: config)
        editor = PadEditor(store: store)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func deck() -> DeckController {
        DeckController(keyMap: store.keyMap, config: store.config, store: SessionStore(cfg: SessionConfig(), file: nil))
    }

    // MARK: the file

    func testAVersion1FileUpgradesWithNothingChangingAndIsKept() throws {
        let v1 = String(decoding: store.document.json(), as: UTF8.self).replacingOccurrences(of: #""version": 2"#, with: #""version": 1"#)
        try Data(v1.utf8).write(to: store.url)
        let before = store.keyMap
        let again = ConfigStore(url: store.url, layoutURL: dir.appendingPathComponent("none.json"), configURL: dir.appendingPathComponent("config.json"))
        XCTAssertNil(again.problem)
        XCTAssertEqual(again.keyMap, before)
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("deck.v1.json")), v1)
        XCTAssertTrue(try String(contentsOf: store.url).contains(#""version": 2"#))
        // The kept copy is never written again.
        try Data("changed".utf8).write(to: store.url.deletingLastPathComponent().appendingPathComponent("deck.v1.json"))
        _ = ConfigStore(url: store.url, layoutURL: dir.appendingPathComponent("none.json"), configURL: dir.appendingPathComponent("config.json"))
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("deck.v1.json")), "changed")
    }

    func testEveryKindOfActionRoundTripsThroughTheFile() throws {
        let commands: [Command] = [
            .shortcut("#c", to: .front), .text("/review", enter: true, to: .claude), .text("hi", enter: false, to: .front),
            .open("https://claude.ai"), .shortcuts("Focus"), .script("/usr/bin/true"),
            .sequence([.text("/clear", enter: true, to: .claude), .wait(400), .shortcut("{ENTER}", to: .claude)]),
        ]
        for (i, c) in commands.enumerated() {
            editor.selection = .key(i)
            try editor.setCommand(c)
            try editor.setHold(.text("held \(i)", enter: false, to: .claude))
        }
        editor.selection = .round(1)
        try editor.setHold(.open("/Applications"))
        let doc = try DeckDocument.parse(store.document.json())
        XCTAssertEqual(doc, store.document)
        XCTAssertEqual(doc.profiles[0].pages[0].keys[6].command, commands[6])
        XCTAssertEqual(doc.profiles[0].pages[0].round[1].hold, .open("/Applications"))
    }

    func testBadActionsAreRefused() {
        editor.selection = .key(0)
        let tooLong = Command.sequence(Array(repeating: .wait(1), count: 21))
        XCTAssertThrowsError(try editor.setCommand(tooLong)) { XCTAssertTrue("\($0)".contains("at most 20 steps")) }
        XCTAssertThrowsError(try editor.setCommand(.text("", enter: true, to: .claude))) { XCTAssertTrue("\($0)".contains("text is empty")) }
        XCTAssertThrowsError(try editor.setCommand(.wait(100))) { XCTAssertTrue("\($0)".contains("only goes inside a sequence")) }
        XCTAssertThrowsError(try editor.setCommand(.sequence([.sequence([.wait(1)])])))
        XCTAssertThrowsError(try editor.setCommand(.shortcut("{NOPE}", to: .front)))
        XCTAssertThrowsError(try editor.setCommand(.script("relative.sh")))
        editor.selection = .strip(0)
        XCTAssertThrowsError(try editor.setHold(.shortcuts("x")))
        XCTAssertFalse(store.canUndo)
    }

    // MARK: presses

    func testGeneralActionsBecomeDeckActions() throws {
        editor.selection = .key(0) // a slot key
        try editor.setCommand(.sequence([.text("/clear", enter: true, to: .claude), .wait(400), .shortcut("#v", to: .front),
                                         .open("~/Downloads"), .shortcuts("Focus"), .script("/tmp/x.sh")]))
        let d = deck()
        XCTAssertEqual(d.press(key: 0, heldMs: 100), [
            .type("/clear", enter: true), .pause(0.4), .frontKeys("#v"), .openItem("~/Downloads"), .runShortcut("Focus"), .runScript("/tmp/x.sh", key: 0),
        ])
        XCTAssertTrue(d.face(forKey: 0).contains("6 STEPS"))
    }

    func testAHoldActionWinsAndBuiltInHoldsStayWithoutOne() throws {
        // Reject (key 15): with no hold action a hold clears the message box, as in v0.2.
        XCTAssertEqual(deck().press(key: 14, heldMs: 900), [.keys(DeckController.macShortcuts["clear"]!)])
        editor.selection = .key(14)
        try editor.setHold(.text("/rewind", enter: true, to: .claude))
        let d = deck()
        XCTAssertEqual(d.press(key: 14, heldMs: 900), [.type("/rewind", enter: true)])
        XCTAssertEqual(d.press(key: 14, heldMs: 100), [.keys("#.")], "the tap is unchanged")
        // A round button with a hold: Stop (round 2).
        editor.selection = .round(1)
        try editor.setHold(.shortcut("#w", to: .front))
        XCTAssertEqual(deck().press(round: 1, heldMs: 900), [.frontKeys("#w")])
        XCTAssertEqual(deck().press(round: 1, heldMs: 100), [.keys("{ESC}")])
        // Changing the tap keeps the hold.
        editor.selection = .key(14)
        try editor.setAction(.approve)
        XCTAssertEqual(store.page.keys[14].hold, .text("/rewind", enter: true, to: .claude))
    }
}
