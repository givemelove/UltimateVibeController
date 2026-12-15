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
