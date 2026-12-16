import XCTest
@testable import DeckKit

/// deck.json: the import from v0.1's two files, orientation, the file itself and the store.
final class ConfigTests: XCTestCase {
    /// The owner's own v0.1 files: the pad on its side, dark keys, a long session window.
    static let liveConfig = """
    {"voiceTapSends": false, "keyTheme": "dark", "windowHours": 48, "rotate": 270, "slotOrder": [4, 1, 5, 2, 6, 3]}
    """
    static let liveLayout = """
    {
      "orientation": "knob-right",
      "grid": [
        ["new", "archive", "model", "slot", "slot"],
        ["approve", "next", "compact", "slot", "slot"],
        ["reject", "project", "page", "slot", "slot"]
      ],
      "round": ["voice","stop"],
      "strip": ["voice","stop","effort"]
    }
    """

    var dir: URL!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("deck-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func write(_ name: String, _ text: String) -> URL {
        let url = dir.appendingPathComponent(name)
        try! Data(text.utf8).write(to: url)
        return url
    }

    func store(layout: String? = liveLayout, config: String = liveConfig) -> ConfigStore {
        let l = dir.appendingPathComponent("layout.json")
        if let layout { _ = write("layout.json", layout) } else { try? FileManager.default.removeItem(at: l) }
        let c = write("config.json", config)
        return ConfigStore(url: dir.appendingPathComponent("deck.json"), layoutURL: l, configURL: c)
    }

    /// What v0.1 ran: LayoutStore's key map and the config.json it read.
    func v01(layout: String?, config: String) throws -> (KeyMap, DeckConfig) {
        let cfg = try DeckConfig(raw: JSONSerialization.jsonObject(with: Data(config.utf8)) as! [String: Any])
        let l = try layout.map { try Layout.parse(Data($0.utf8)) } ?? Layout.default(config: cfg)
        return (try l.keyMap(), cfg)
    }

    // MARK: import

    func testImportRunsTheDeckExactlyAsV01() throws {
        let cases: [(String?, String)] = [
            (Self.liveLayout, Self.liveConfig),
            (nil, Self.liveConfig),                       // no layout.json: the v0.1 default
            (nil, "{}"),                                  // nothing at all
            (##"{"orientation":"knob-left","grid":[["approve",{"action":"reject","keys":"#."},"slot","slot","slot"],["new","next","slot","slot","slot"],["stop","page","slot","model","voice"]]}"##,
             ##"{"shortcuts":{"approve":"#{ENTER}","dictate":"^d"},"voiceSendMs":800,"effortApplyMs":0,"brightness":30,"blockedState":"error"}"##),
        ]
        for (layout, config) in cases {
            let s = store(layout: layout, config: config)
            XCTAssertNil(s.problem, "\(layout ?? "default") \(config)")
            let (map, cfg) = try v01(layout: layout, config: config)
            XCTAssertEqual(s.keyMap, map, "\(config)")
            // The deck controller and session store read the same values v0.1 read.
            XCTAssertEqual(SessionConfig(s.config).v01, SessionConfig(cfg).v01)
            XCTAssertEqual(s.config.string("keyTheme") == "dark", cfg.string("keyTheme") == "dark")
            for k in ["voiceTapSends", "voiceSendMs", "voiceHoldSendMs", "effortApplyMs"] {
                XCTAssertEqual(s.config.raw[k] as? NSObject, cfg.raw[k] as? NSObject, k)
            }
            XCTAssertEqual(s.config.raw["shortcuts"] as? [String: String], cfg.raw["shortcuts"] as? [String: String])
            XCTAssertEqual(s.config.brightness, cfg.brightness)
            XCTAssertEqual(s.config.modeByte, cfg.modeByte)
            try FileManager.default.removeItem(at: dir.appendingPathComponent("deck.json"))
        }
    }

    func testImportLeavesTheV01FilesAlone() throws {
        let s = store()
        XCTAssertTrue(FileManager.default.fileExists(atPath: s.url.path))
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("layout.json")), Self.liveLayout)
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("config.json")), Self.liveConfig)
        // The next run reads deck.json, not the old files.
        try Data(#"{"orientation":"knob-top","grid":[]}"#.utf8).write(to: dir.appendingPathComponent("layout.json"))
        let again = store(layout: nil)
        XCTAssertEqual(again.device.orientation, .knobRight)
    }

    func testImportedBindingsAreStoredUpright() {
        let s = store()
        XCTAssertEqual(s.device.orientation, .knobRight)
        XCTAssertEqual(s.device.id, DeckDocument.unknownSerial)
        XCTAssertEqual(s.page.keys.map(\.action), Layout.nodeGrid.flatMap { $0 })
        XCTAssertEqual(s.page.round.map(\.action), [.voice, .stop])
        XCTAssertEqual(s.page.strip, [.voice, .stop, .effort])
        XCTAssertEqual(s.page.knob, .effort)
        XCTAssertEqual(s.profile.keyTheme, "dark")
        XCTAssertEqual(s.document.settings, ["windowHours": .number(48), "voiceTapSends": .bool(false)])
    }

    // MARK: orientation

    func testTurningThePadLeavesTheBindingsAlone() throws {
        let s = store()
        let bindings = s.page
        let upright = Layout.default(config: DeckConfig())
        for o in Orientation.allCases {
            try s.updateDevice { $0.orientation = o }
            XCTAssertEqual(s.page, bindings, "\(o)")
            // The same key map v0.1's turn gave, slots in reading order as seen.
            XCTAssertEqual(s.keyMap, try upright.turned(to: o).keyMap(), "\(o)")
        }
    }

    // MARK: the file

    func testFileRoundTrips() throws {
        let s = store(layout: nil, config: ##"{"shortcuts":{"archive":"#%a"},"keyPx":90,"modeByte":17,"windowHours":2.5}"##)
        var doc = s.document
        doc.profiles[0].pages[0].keys[13] = KeySpec(.approve, keys: "#{ENTER}")
        XCTAssertEqual(try DeckDocument.parse(doc.json()), doc)
        let text = String(decoding: doc.json(), as: UTF8.self)
        // One row of keys per line, as the upright pad.
        XCTAssertTrue(text.contains(#""slot", "slot", "slot""#), text)
        XCTAssertTrue(text.contains(#""version": 2"#))
        XCTAssertTrue(text.contains(#""windowHours": 2.5"#))
        XCTAssertTrue(text.contains(##"{"action":"approve","keys":"#{ENTER}"}"##))
    }

    func testBrokenFilesNameWhatIsWrong() {
        let s = store()
        func problem(_ edit: (inout String) -> Void) -> String {
            var text = String(decoding: s.document.json(), as: UTF8.self)
            edit(&text)
            do {
                let doc = try DeckDocument.parse(Data(text.utf8))
                try doc.validate()
                return "no problem"
            } catch { return "\(error)" }
        }
        XCTAssertTrue(problem { $0 = "{" }.contains("not valid JSON"))
        XCTAssertTrue(problem { $0 = $0.replacingOccurrences(of: #""knob": "effort""#, with: #""knob": "page""#) }.contains("knob: page does nothing there"))
        XCTAssertTrue(problem { $0 = $0.replacingOccurrences(of: #""round": ["voice", "stop"]"#, with: #""round": ["voice", "ship"]"#) }.contains("button 2: unknown action ship"))
        XCTAssertTrue(problem { $0 = $0.replacingOccurrences(of: #""windowHours": 48"#, with: #""windowHour": 48"#) }.contains("unknown key windowHour"))
        XCTAssertTrue(problem { $0 = $0.replacingOccurrences(of: #""windowHours": 48"#, with: #""windowHours": 0"#) }.contains("windowHours must be from 1 to 720"))
        XCTAssertTrue(problem { $0 = $0.replacingOccurrences(of: #""brightness": 60"#, with: #""brightness": 160"#) }.contains("brightness must be from 0 to 100"))
        XCTAssertTrue(problem { $0 = $0.replacingOccurrences(of: #""profile": "Claude Code""#, with: #""profile": "Other""#) }.contains("no profile named Other"))
        XCTAssertTrue(problem { $0 = $0.replacingOccurrences(of: #""new", "approve", "reject""#, with: #""new", "approve""#) }.contains("keys must list 15 keys"))
        XCTAssertTrue(problem { $0 = $0.replacingOccurrences(of: ##""new", "approve", "reject""##, with: ##""new", {"action": "page", "keys": "#a"}, "reject""##) }.contains("key 14: page sends no shortcut"))
        XCTAssertTrue(problem { $0 = $0.replacingOccurrences(of: #""shortcuts": {}"#, with: #""shortcuts": {"stop": "{NOPE}"}"#) }.contains("unknown key {NOPE}"))
    }

    func testStoreKeepsTheLastGoodConfigAndPicksUpHandEdits() throws {
        let s = store()
        var changes = 0
        s.onChange = { changes += 1 }
        let good = s.document
        // A broken hand edit: the last good config stays and the problem is shown.
        try Data("{ not json".utf8).write(to: s.url)
        bumpModified(s.url)
        XCTAssertFalse(s.checkForEdits())
        XCTAssertEqual(s.document, good)
        XCTAssertNotNil(s.problem)
        // A good hand edit applies without a restart.
        let edited = String(decoding: good.json(), as: UTF8.self).replacingOccurrences(of: #""brightness": 60"#, with: #""brightness": 25"#)
        try Data(edited.utf8).write(to: s.url)
        bumpModified(s.url)
        XCTAssertTrue(s.checkForEdits())
        XCTAssertNil(s.problem)
        XCTAssertEqual(s.config.brightness, 25)
        XCTAssertEqual(changes, 1)
        // The app's own save is not mistaken for a hand edit.
        try s.updateDevice { $0.brightness = 40 }
        XCTAssertFalse(s.checkForEdits())
        XCTAssertEqual(changes, 2)
    }

    func testReopeningStartsWithNoUndoAndNeverReadsTheOldFilesAgain() throws {
        let s = store()
        try s.updateDevice { $0.brightness = 20 }
        let again = store()
        XCTAssertFalse(again.canUndo)
        XCTAssertEqual(again.device.brightness, 20)
    }

    func testABrokenFileAtLaunchIsKeptBeforeTheNextSave() throws {
        let s = store()
        try Data("{ broken".utf8).write(to: s.url)
        let again = store()
        XCTAssertNotNil(again.problem)
        XCTAssertEqual(again.device.orientation, .knobRight) // runs from the v0.1 files meanwhile
        try again.updateDevice { $0.brightness = 30 }
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("deck.broken.json")), "{ broken")
        XCTAssertNil(again.problem)
    }

    func testImportLeavesOutWhatV01AcceptedButCannotWork() {
        let s = store(layout: ##"{"orientation":"knob-top","grid":[["slot",{"action":"page","keys":"#a"},"slot"],["slot","slot","slot"],["model","compact","page"],["archive","next","project"],["new","approve","reject"]],"round":["voice","model"],"strip":["page"]}"##,
                      config: ##"{"windowHours":0,"brightness":300,"shortcuts":{"stop":"{NOPE}","approve":"#{ENTER}"}}"##)
        XCTAssertNil(s.problem)
        XCTAssertNil(s.page.keys[1].keys)
        XCTAssertEqual(s.page.round.map(\.action), [.voice, .blank])
        XCTAssertEqual(s.page.strip, [.blank, .blank, .blank])
        XCTAssertNil(s.document.settings["windowHours"])
        XCTAssertEqual(s.device.brightness, 100)
        XCTAssertEqual(s.document.shortcuts, ["approve": "#{ENTER}"])
    }

    func testRefusedChangeSavesNothingAndUndoWalksBack() throws {
        let s = store()
        let before = try Data(contentsOf: s.url)
        XCTAssertThrowsError(try s.updatePage { $0.knob = .page })
        XCTAssertEqual(try Data(contentsOf: s.url), before)
        XCTAssertFalse(s.canUndo)
        try s.updateDevice { $0.orientation = .knobTop }
        try s.updateDevice { $0.brightness = 10 }
        s.undo()
        XCTAssertEqual(s.device.brightness, 60)
        s.undo()
        XCTAssertEqual(s.device.orientation, .knobRight)
        XCTAssertEqual(try Data(contentsOf: s.url), before)
        s.redo()
        XCTAssertEqual(s.device.orientation, .knobTop)
    }

    func bumpModified(_ url: URL) {
        try? FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(Double.random(in: 1...1000))], ofItemAtPath: url.path)
    }
}

extension SessionConfig {
    /// v0.1's view of the settings: v0.4 holds 10 projects by default and lists them as the
    /// Claude app does, on purpose.
    var v01: SessionConfig {
        var c = self
        c.desktopProjects = false
        if c.projectCount == 10 { c.projectCount = 5 }
        return c
    }
}
