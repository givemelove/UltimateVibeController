import XCTest
@testable import DeckKit

/// v0.4: pins, the menu bar list, notifications, sleep, brightness through the day, colours, board.
final class ContextTests: XCTestCase {
    func fixture() -> DeckFixture { DeckFixture() }

    func testPinnedSessionsKeepTheirSlot() {
        let f = fixture()
        f.sessions([("local_a", "working"), ("local_b", "stopped"), ("local_c", "stopped")])
        let pinnedSlot = f.store.slots.firstIndex(of: "local_c")!
        f.store.setPinned("local_c", true)
        // Another session leaves: the others shift up, the pinned one stays.
        f.sessions([("local_a", "working"), ("local_c", "stopped")])
        XCTAssertEqual(f.store.slots.firstIndex(of: "local_c"), pinnedSlot)
        XCTAssertEqual(f.store.slots[0], "local_a")
        // A pinned slot shows its mark; unpinning lets it move again.
        let key = f.map.keys.first { $0.slot == pinnedSlot }!.index
        XCTAssertTrue(f.deck.face(forKey: key).contains("rotate(35)"))
        f.store.setPinned("local_c", false)
        f.sessions([("local_a", "working"), ("local_c", "stopped")])
        XCTAssertEqual(f.store.slots.firstIndex(of: "local_c"), 1)
    }

    func testPinsAreSaved() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("slots-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let a = SessionStore(cfg: SessionConfig(), file: file)
        var h = HookState(); h.key = "local_x"; h.hostSessionId = "local_x"; h.state = "working"; h.at = Date().millis; h.cwd = "/x/p"
        a.apply(Snapshot(now: Date().millis, records: [], hooks: [h]))
        a.setPinned("local_x", true)
        let b = SessionStore(cfg: SessionConfig(), file: file)
        XCTAssertEqual(b.pinned["local_x"], 0)
        // The Node deck's keys are still there.
        let saved = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
        XCTAssertNotNil(saved["slots"]); XCTAssertNotNil(saved["hidden"])
    }

    func testMenuListAndCount() {
        let f = fixture()
        f.sessions([("local_a", "working"), ("local_b", "input"), ("local_c", "stopped"), ("local_d", "error")])
        XCTAssertEqual(f.store.needsYouCount, 2)
        XCTAssertEqual(Array(f.store.recent(limit: 10).prefix(2)).map(\.key).sorted(), ["local_b", "local_d"])
        XCTAssertEqual(f.store.recent(limit: 3).count, 3)
        XCTAssertEqual(f.deck.open(f.store.all["local_a"]!), [.open("claude://code/continue?session=local_a")])
    }

    func testEachWaitNotifiesOnce() {
        let f = fixture()
        let w = NeedsYouWatcher()
        f.sessions([("local_a", "input")])
        XCTAssertEqual(w.newWaits(f.store.needsMe()), [], "waits already there at launch are not news")
        f.sessions([("local_a", "input"), ("local_b", "input")])
        XCTAssertEqual(w.newWaits(f.store.needsMe()).map(\.key), ["local_b"])
        XCTAssertEqual(w.newWaits(f.store.needsMe()), [], "still waiting: no repeat")
        f.sessions([("local_a", "working"), ("local_b", "input")])
        _ = w.newWaits(f.store.needsMe())
        f.sessions([("local_a", "input"), ("local_b", "input")])
        XCTAssertEqual(w.newWaits(f.store.needsMe()).map(\.key), ["local_a"], "a new wait notifies again")
    }

    func testSleepAndWakeUseOnlyKnownCommands() {
        let sleep = PadProtocol.sleepSteps(), wake = PadProtocol.wakeSteps(brightness: 40)
        XCTAssertEqual(sleep, [.send(PadProtocol.brightness(0)), .send(PadProtocol.sleep())])
        XCTAssertEqual(wake, [.send(PadProtocol.wake()), .send(PadProtocol.brightness(40))])
        for case .send(let d) in sleep + wake { XCTAssertFalse(String(decoding: d, as: UTF8.self).contains("LOG")) }
    }

    func testBrightnessThroughTheDay() {
        func b(_ hour: Double, start: Int = 21, end: Int = 7) -> Int { Daylight.brightness(day: 80, night: 20, start: start, end: end, hour: hour) }
        XCTAssertEqual(b(12), 80)
        XCTAssertEqual(b(21), 80)
        XCTAssertEqual(b(21.5), 50)
        XCTAssertEqual(b(22), 20)
        XCTAssertEqual(b(3), 20)
        XCTAssertEqual(b(7), 20)
        XCTAssertEqual(b(7.5), 50)
        XCTAssertEqual(b(8), 80)
        // A night that does not cross midnight.
        XCTAssertEqual(b(1.5, start: 1, end: 5), 50)
        XCTAssertEqual(b(23, start: 1, end: 5), 80)
        // Off: the device's own level.
        var doc = DeckDocument.imported(layout: nil, config: DeckConfig())
        doc.devices[0].brightness = 70
        XCTAssertEqual(Daylight.brightness(doc, device: doc.devices[0]), 70)
        doc.settings["dimAtNight"] = .bool(true)
        let midnight = Calendar.current.date(bySettingHour: 0, minute: 0, second: 0, of: Date())!
        XCTAssertEqual(Daylight.brightness(doc, device: doc.devices[0], at: midnight), 15)
    }

    func testProjectColours() throws {
        var doc = DeckDocument.imported(layout: nil, config: DeckConfig())
        XCTAssertEqual(doc.projectColor("n1_controller"), doc.projectColor("N1_Controller"))
        XCTAssertTrue(DeckDocument.bandColors.contains(doc.projectColor("anything")))
        doc.projectColors["n1_controller"] = "#123456"
        XCTAssertEqual(doc.projectColor("n1_controller"), "#123456")
        XCTAssertEqual(try DeckDocument.parse(doc.json()), doc)
        doc.projectColors["x"] = "red"
        XCTAssertThrowsError(try doc.validate())
        // On a slot face as a band; none when bands are off.
        let f = fixture()
        f.sessions([("local_a", "working")])
        let key = f.map.keys.first { $0.slot == 0 }!.index
        XCTAssertFalse(f.deck.face(forKey: key).contains("#123456"))
        f.deck.projectBand = { _ in "#123456" }
        XCTAssertTrue(f.deck.face(forKey: key).contains("#123456"))
    }

    func testBoardCounts() {
        let f = fixture()
        f.sessions([("local_a", "working"), ("local_b", "input"), ("local_c", "stopped"), ("local_d", "working")])
        let svg = f.deck.faces.board(working: 2, waiting: 1, done: 1, size: 80)
        XCTAssertTrue(svg.contains("BOARD"))
        var map = f.map
        map.strip[2] = .board
        f.deck.setKeyMap(map)
        XCTAssertEqual(f.deck.face(forStrip: 2), svg)
    }
}

/// Profiles that follow the app in front.
final class AppRuleTests: XCTestCase {
    func testRulesPickProfilesAndFollowRenamesAndDeletes() throws {
        var doc = DeckDocument.imported(layout: nil, config: DeckConfig())
        doc.newProfile(device: 0)
        doc.devices[0].profile = "Claude Code"
        doc.appRules = [.init(app: "com.apple.Safari", name: "Safari", profile: "Profile"),
                        .init(app: "com.apple.Safari", name: "Safari", profile: "Claude Code"),
                        .init(app: "com.apple.mail", name: "Mail", profile: "Claude Code")]
        try doc.validate()
        XCTAssertEqual(doc.profile(forApp: "com.apple.Safari"), "Profile", "first rule wins")
        XCTAssertEqual(doc.profile(forApp: "com.apple.mail"), "Claude Code")
        XCTAssertNil(doc.profile(forApp: "com.apple.Notes"), "no rule: stay put")
        XCTAssertEqual(try DeckDocument.parse(doc.json()), doc)

        try doc.renameProfile("Profile", to: "Web")
        XCTAssertEqual(doc.appRules[0].profile, "Web")
        try doc.deleteProfile("Web")
        XCTAssertEqual(doc.appRules.map(\.app), ["com.apple.Safari", "com.apple.mail"])
        XCTAssertEqual(doc.profile(forApp: "com.apple.Safari"), "Claude Code")

        doc.appRules.append(.init(app: "x", name: "X", profile: "Gone"))
        XCTAssertThrowsError(try doc.validate()) { XCTAssertTrue("\($0)".contains("does not exist")) }
    }
}

final class StatusColourTests: XCTestCase {
    override func tearDown() { Faces.setStatusColors([:]) }

    func testChosenStatusColoursReachTheFacesAndTheFile() throws {
        var doc = DeckDocument.imported(layout: nil, config: DeckConfig())
        doc.statusColors = ["working": "#ff00aa"]
        try doc.validate()
        XCTAssertEqual(try DeckDocument.parse(doc.json()), doc)
        let f = DeckFixture()
        f.sessions([("local_a", "working")])
        let key = f.map.keys.first { $0.slot == 0 }!.index
        XCTAssertFalse(f.deck.face(forKey: key).contains("#ff00aa"))
        Faces.setStatusColors(doc.statusColors)
        XCTAssertTrue(f.deck.face(forKey: key).contains("#ff00aa"))
        doc.statusColors = ["busy": "#ff00aa"]
        XCTAssertThrowsError(try doc.validate())
    }
}

final class ProjectKeyTintTests: XCTestCase {
    func testTheProjectKeyTakesTheProjectsColour() {
        let f = DeckFixture()
        f.sessions([("local_a", "working"), ("local_b", "working")])
        let key = f.map.keys.first { $0.action == .project }!.index
        _ = f.deck.press(key: key, heldMs: 100) // choose the first project
        XCTAssertTrue(f.deck.face(forKey: key).contains("#c9b8ff"), "no colours: the usual lilac")
        f.deck.projectBand = { _ in "#4ade80" }
        XCTAssertTrue(f.deck.face(forKey: key).contains("#4ade80"))
        _ = f.deck.press(key: key, heldMs: 900) // back to all projects
        XCTAssertFalse(f.deck.face(forKey: key).contains("#4ade80"))
    }
}
