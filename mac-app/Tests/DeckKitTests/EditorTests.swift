import XCTest
@testable import DeckKit

/// The settings window's pad without the window: geometry, the editor and the on-screen pad.
final class EditorTests: XCTestCase {
    var dir: URL!
    var store: ConfigStore!
    var editor: PadEditor!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("editor-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let config = dir.appendingPathComponent("config.json")
        try! Data(ConfigTests.liveConfig.utf8).write(to: config)
        store = ConfigStore(url: dir.appendingPathComponent("deck.json"), layoutURL: dir.appendingPathComponent("layout.json"), configURL: config)
        editor = PadEditor(store: store)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func center(_ c: Control, _ o: Orientation) -> CGPoint {
        let g = PadGeometry.n1
        let r = g.seen(g.rect(c)!, o)
        return CGPoint(x: r.midX, y: r.midY)
    }

    // MARK: geometry

    func testEveryControlIsFoundWhereItIsDrawnInEveryOrientation() {
        let g = PadGeometry.n1
        for o in Orientation.allCases {
            for c in g.controls {
                XCTAssertEqual(g.control(at: center(c, o), o), c, "\(c) \(o)")
            }
            // A point off every control finds nothing: the body's corner.
            XCTAssertNil(g.control(at: CGPoint(x: 1, y: g.seenSize(o).height - 1), o))
            // Turning there and back is the identity.
            let p = CGPoint(x: 12.3, y: 45.6)
            XCTAssertEqual(g.upright(g.seen(p, o), o).x, p.x, accuracy: 1e-9)
            XCTAssertEqual(g.upright(g.seen(p, o), o).y, p.y, accuracy: 1e-9)
        }
    }

    func testTurnedPadPutsTheKnobWhereItSits() {
        let g = PadGeometry.n1
        // Knob on the right: the knob is right of every key as you see the pad.
        let knob = center(.knob, .knobRight)
        XCTAssertGreaterThan(knob.x, center(.key(0), .knobRight).x)
        XCTAssertEqual(g.seenSize(.knobRight).width, g.height)
        // Knob at the bottom: below every key.
        XCTAssertGreaterThan(center(.knob, .knobBottom).y, center(.key(14), .knobBottom).y)
        // Knob on the left: left of every key.
        XCTAssertLessThan(center(.knob, .knobLeft).x, center(.key(14), .knobLeft).x)
    }

    // MARK: editing

    func testSelectionAndTheActionsOffered() {
        editor.select(at: center(.round(1), .knobRight))
        XCTAssertEqual(editor.selection, .round(1))
        XCTAssertEqual(editor.actions(for: .round(1)), [.voice, .stop, .reject, .effort, .custom, .blank])
        XCTAssertEqual(editor.actions(for: .knob), [.effort, .volume, .brightness, .nextPage, .profile])
        XCTAssertEqual(editor.actions(for: .key(3)), Action.allCases.filter { ![.volume, .brightness, .knob, .board].contains($0) })
        editor.select(at: CGPoint(x: -5, y: -5))
        XCTAssertNil(editor.selection)
    }

    func testSettingAnActionReachesThePadAndCanBeUndone() throws {
        editor.selection = .key(6) // model, upright row 3
        try editor.setAction(.stop)
        XCTAssertEqual(store.keyMap.keys[6].action, .stop)
        XCTAssertTrue(String(decoding: try Data(contentsOf: store.url), as: UTF8.self).contains(#""stop", "compact", "page""#))
        store.undo()
        XCTAssertEqual(store.keyMap.keys[6].action, .model)
        store.redo()
        XCTAssertEqual(store.keyMap.keys[6].action, .stop)
    }

    func testSwapExchangesExactlyTwoBindings() throws {
        let before = store.page
        try editor.drag(from: center(.key(13), .knobRight), to: center(.key(0), .knobRight))
        var expected = before
        expected.keys[0] = before.keys[13]
        expected.keys[13] = before.keys[0]
        XCTAssertEqual(store.page, expected)
        XCTAssertEqual(editor.selection, .key(0))
        // Dropping on something that is not a key does nothing.
        try editor.drag(from: center(.key(1), .knobRight), to: center(.knob, .knobRight))
        XCTAssertEqual(store.page, expected)
    }

    func testShortcutsRecordAndClear() throws {
        editor.selection = .key(13) // approve
        XCTAssertTrue(editor.takesShortcut(.key(13)))
        XCTAssertFalse(editor.takesShortcut(.key(0))) // slot
        try editor.setShortcut("#{ENTER}")
        XCTAssertEqual(store.keyMap.keys[13].keys, "#{ENTER}")
        try editor.setShortcut(nil)
        XCTAssertNil(store.keyMap.keys[13].keys)
        // A new action drops the old action's shortcut.
        try editor.setShortcut("#{ENTER}")
        try editor.setAction(.reject)
        XCTAssertNil(store.keyMap.keys[13].keys)
    }

    func testARefusedEditLeavesTheDocumentAlone() {
        let before = store.document
        editor.selection = .key(13)
        XCTAssertThrowsError(try editor.setShortcut("{NOPE}"))
        editor.selection = .knob
        XCTAssertThrowsError(try editor.setAction(.page))
        XCTAssertEqual(store.document, before)
        XCTAssertFalse(store.canUndo)
    }

    func testMoreSlotsKeepPagingAndNumbering() throws {
        editor.selection = .key(6)
        try editor.setAction(.slot)
        let map = store.keyMap
        XCTAssertEqual(map.slotsPerPage, 7)
        XCTAssertEqual(Set(map.keys.compactMap(\.slot)), Set(0..<7))
    }

    func testRecordedKeysUseSendKeysForm() {
        XCTAssertEqual(SendKeys.record(keyCode: 36, chars: "\r", flags: .maskCommand), "#{ENTER}")
        XCTAssertEqual(SendKeys.record(keyCode: 0, chars: "a", flags: [.maskCommand, .maskAlternate]), "%#a")
        XCTAssertEqual(SendKeys.record(keyCode: 53, chars: "\u{1b}", flags: []), "{ESC}")
        XCTAssertEqual(SendKeys.record(keyCode: 47, chars: ".", flags: .maskCommand), "#.")
        XCTAssertNil(SendKeys.record(keyCode: 122, chars: "\u{F704}", flags: [])) // F1 cannot be sent
        for keys in ["#{ENTER}", "%#a", "{ESC}", "#."] { XCTAssertNoThrow(try SendKeys.parse(keys)) }
        XCTAssertEqual(SendKeys.display("#{ENTER}{WAIT 450}#{ENTER}"), "⌘↩, 450 ms, ⌘↩")
        XCTAssertEqual(SendKeys.display("#%a"), "⌥⌘A")
        XCTAssertEqual(SendKeys.display("#a{BACKSPACE}"), "⌘A, ⌫")
    }

    // MARK: the on-screen pad

    func testAPressFromTheWindowActsLikeThePad() throws {
        let deck = DeckController(keyMap: store.keyMap, config: store.config, store: SessionStore(cfg: SessionConfig(), file: nil))
        let time = Clock()
        let input = PadInput(deck: deck, now: { time.now })
        func press(_ events: [PadProtocol.Event], holdMs: Double) -> [DeckAction] {
            let down = events
            var up = events
            for (i, e) in events.enumerated() {
                switch e {
                case .key(let k, _): up[i] = .key(index: k, down: false)
                case .round(let r, _): up[i] = .round(index: r, down: false)
                default: break
                }
            }
            _ = input.handle(down)
            time.now = time.now.addingTimeInterval(holdMs / 1000)
            return input.handle(up)
        }
        // Approve: the window's click and the pad's report become the same events and actions.
        let fromWindow = editor.events(.key(13), down: true)
        XCTAssertEqual(fromWindow, [.key(index: 13, down: true)])
        XCTAssertEqual(press(fromWindow, holdMs: 100), [.keys(deck.shortcut("approve"))])
        // Holding Reject past the hold time clears the message box.
        XCTAssertEqual(press(editor.events(.key(14), down: true), holdMs: 900), [.keys(deck.shortcut("clear"))])
        // Round button 1 is Voice: starts dictation.
        XCTAssertEqual(press(editor.events(.round(0), down: true), holdMs: 50), [.keys(deck.shortcut("dictate"))])
        // The knob: a turn picks a level, a press sends it.
        _ = input.handle([.knob(delta: -1)])
        XCTAssertEqual(input.handle(editor.events(.knob, down: true)), [.type("/effort medium", enter: true)])
        XCTAssertEqual(editor.events(.strip(0), down: true), [])
    }
}
