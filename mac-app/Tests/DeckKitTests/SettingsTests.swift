import XCTest
@testable import DeckKit

/// The panes' settings reach the deck as the config.json keys did, and the health checks.
final class SettingsTests: XCTestCase {
    /// A value inside the range that is not the default, for each setting.
    func sample(_ spec: SettingSpec) -> SettingValue {
        switch spec.kind {
        case .bool: return .bool(false)
        case .choice(let options): return .text(options.last!)
        case .number(let range, _, _): return .number((range.lowerBound + 3).rounded())
        }
    }

    func testEverySettingReachesTheSamePlaceAsItsConfigKey() throws {
        let base = DeckDocument.imported(layout: nil, config: DeckConfig())
        for spec in SettingSpec.all {
            var doc = base
            doc.settings[spec.configKey] = sample(spec)
            try doc.validate()
            let fromDeck = doc.config(device: doc.devices[0])
            let fromV01 = DeckConfig(raw: [spec.configKey: sample(spec).any])
            XCTAssertEqual(SessionConfig(fromDeck), SessionConfig(fromV01), spec.configKey)
            // The controller reads the same raw keys: compare what it does with each.
            let store = SessionStore(cfg: SessionConfig(), file: nil)
            let map = try Layout.default(config: DeckConfig()).keyMap()
            let a = DeckController(keyMap: map, config: fromDeck, store: store)
            let b = DeckController(keyMap: map, config: fromV01, store: store)
            // Round button 1 is Voice: the first press starts dictation, the second sends with the voice timings.
            XCTAssertEqual(a.press(round: 0, heldMs: 0), b.press(round: 0, heldMs: 0), spec.configKey)
            XCTAssertEqual(a.press(round: 0, heldMs: 900), b.press(round: 0, heldMs: 900), spec.configKey)
            // And a tap to send, which voiceTapSends and voiceSendMs decide.
            _ = a.press(round: 0, heldMs: 0); _ = b.press(round: 0, heldMs: 0)
            XCTAssertEqual(a.press(round: 0, heldMs: 0), b.press(round: 0, heldMs: 0), spec.configKey)
        }
    }

    func testEffortWaitReachesTheKnob() throws {
        for wait in [0.0, 500, 3000] {
            var doc = DeckDocument.imported(layout: nil, config: DeckConfig())
            doc.settings["effortApplyMs"] = .number(wait)
            let time = Clock()
            let map = try Layout.default(config: DeckConfig()).keyMap()
            let a = DeckController(keyMap: map, config: doc.config(device: doc.devices[0]), store: SessionStore(cfg: SessionConfig(), file: nil), now: { time.now })
            let b = DeckController(keyMap: map, config: DeckConfig(raw: ["effortApplyMs": wait]), store: SessionStore(cfg: SessionConfig(), file: nil), now: { time.now })
            a.turn(1); b.turn(1)
            for _ in 0..<8 {
                time.now = time.now.addingTimeInterval(0.6)
                XCTAssertEqual(a.due(), b.due(), "\(wait)")
            }
        }
    }

    func testShortcutsKeyThemeAndBrightnessReachTheDeck() throws {
        var doc = DeckDocument.imported(layout: nil, config: DeckConfig())
        doc.shortcuts["stop"] = "^c"
        doc.profiles[0].keyTheme = "dark"
        doc.devices[0].brightness = 35
        try doc.validate()
        let c = doc.config(device: doc.devices[0])
        let deck = DeckController(keyMap: try Layout.default(config: DeckConfig()).keyMap(), config: c,
                                  store: SessionStore(cfg: SessionConfig(), file: nil))
        XCTAssertEqual(deck.shortcut("stop"), "^c")
        XCTAssertEqual(deck.shortcut("approve"), DeckController.macShortcuts["approve"])
        XCTAssertTrue(deck.faces.dark)
        XCTAssertEqual(c.brightness, 35)
    }

    func testOutOfRangeValuesAreRefused() {
        var doc = DeckDocument.imported(layout: nil, config: DeckConfig())
        doc.settings["projectCount"] = .number(2.5)
        XCTAssertThrowsError(try doc.validate()) { XCTAssertTrue("\($0)".contains("whole number")) }
        doc.settings["projectCount"] = .number(0)
        XCTAssertThrowsError(try doc.validate()) { XCTAssertTrue("\($0)".contains("from 1 to 20")) }
        doc.settings["projectCount"] = nil
        doc.shortcuts["nope"] = "#a"
        XCTAssertThrowsError(try doc.validate()) { XCTAssertTrue("\($0)".contains("unknown shortcut nope")) }
    }

    // MARK: health

    func testHookHealthFromFixtureFolders() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("home-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        XCTAssertEqual(Health.hook(home: home), Health.Hook(registered: false, stateFiles: 0, latest: nil))

        try FileManager.default.createDirectory(at: home.appendingPathComponent(".claude"), withIntermediateDirectories: true)
        try Data(#"{"hooks":{"Stop":[{"hooks":[{"command":"node \"$HOME/.claude/hooks/claude-deck-hook.mjs\""}]}]}}"#.utf8)
            .write(to: home.appendingPathComponent(".claude/settings.json"))
        XCTAssertEqual(Health.hook(home: home).registered, true)
        XCTAssertEqual(Health.hook(home: home).stateFiles, 0)

        let state = home.appendingPathComponent("Library/Application Support/ClaudeDeck/state")
        try FileManager.default.createDirectory(at: state, withIntermediateDirectories: true)
        let when = Date(timeIntervalSince1970: 1_800_000_000)
        for (i, name) in ["a.json", "b.json", "notes.txt"].enumerated() {
            let f = state.appendingPathComponent(name)
            try Data("{}".utf8).write(to: f)
            try FileManager.default.setAttributes([.modificationDate: when.addingTimeInterval(Double(i) * 60)], ofItemAtPath: f.path)
        }
        let h = Health.hook(home: home)
        XCTAssertEqual(h.stateFiles, 2)
        XCTAssertEqual(h.latest!.timeIntervalSince1970, when.addingTimeInterval(60).timeIntervalSince1970, accuracy: 0.01)
    }

    func testFirmwareTextFromTheReport() {
        var report = [UInt8](repeating: 0, count: 512)
        report.replaceSubrange(1..<10, with: Array("N3.02.013".utf8))
        XCTAssertEqual(Health.firmwareText(report), "N3.02.013")
        XCTAssertEqual(Health.firmwareText([UInt8](repeating: 0, count: 512)), "")
    }
}
