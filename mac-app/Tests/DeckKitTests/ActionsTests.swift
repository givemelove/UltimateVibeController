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

/// Custom key faces.
final class FaceTests: XCTestCase {
    var dir: URL!
    var store: ConfigStore!
    var editor: PadEditor!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("faces-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let config = dir.appendingPathComponent("config.json")
        try! Data(ConfigTests.liveConfig.utf8).write(to: config)
        store = ConfigStore(url: dir.appendingPathComponent("deck.json"), layoutURL: dir.appendingPathComponent("none.json"), configURL: config)
        editor = PadEditor(store: store)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func deck() -> DeckController {
        let d = DeckController(keyMap: store.keyMap, config: store.config, store: SessionStore(cfg: SessionConfig(), file: nil))
        d.imagesDir = store.imagesURL
        return d
    }

    func testSymbolAndImageFacesDrawAndSurviveTheFile() throws {
        editor.selection = .key(13) // approve
        try editor.setFace(KeyFace(symbol: "star.fill", label: "Ship", color: "#f5b014"))
        let svg = deck().face(forKey: 13)
        XCTAssertTrue(svg.contains("data:image/png;base64,"))
        XCTAssertTrue(svg.contains("SHIP"))
        XCTAssertNotNil(FaceRasterizer.image(svg, px: 96))

        // An image copied into the deck folder.
        let png = dir.appendingPathComponent("pic.png")
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                   isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        try rep.representation(using: .png, properties: [:])!.write(to: png)
        editor.selection = .key(12)
        let name = try editor.importImage(png)
        try editor.setFace(KeyFace(image: name, label: "Pic"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.imagesURL.appendingPathComponent(name).path))
        XCTAssertTrue(deck().face(forKey: 12).contains("data:image/png;base64,"))
        XCTAssertEqual(try DeckDocument.parse(store.document.json()), store.document)

        // The action still runs; only the face changed.
        XCTAssertEqual(deck().press(key: 13, heldMs: 100), [.keys(DeckController.macShortcuts["approve"]!)])

        // A missing image falls back to the label.
        try FileManager.default.removeItem(at: store.imagesURL.appendingPathComponent(name))
        let fallback = deck().face(forKey: 12)
        XCTAssertFalse(fallback.contains("<image"))
        XCTAssertTrue(fallback.contains("PIC"))
    }

    func testFacesAreRefusedWhereTheyCannotWork() {
        editor.selection = .key(0)
        XCTAssertThrowsError(try editor.setFace(KeyFace(symbol: "no.such.symbol.anywhere")))
        XCTAssertThrowsError(try editor.setFace(KeyFace(symbol: "star", color: "red")))
        editor.selection = .round(0)
        XCTAssertThrowsError(try editor.setFace(KeyFace(symbol: "star")))
        XCTAssertFalse(store.canUndo)
        // Session slots keep their live face.
        editor.selection = .key(0)
        XCTAssertNoThrow(try editor.setFace(KeyFace(symbol: "star")))
        XCTAssertFalse(deck().face(forKey: 0).contains("<image"))
    }
}

/// Named profiles and the Profile key.
final class ProfileTests: XCTestCase {
    var dir: URL!
    var store: ConfigStore!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("profiles-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let config = dir.appendingPathComponent("config.json")
        try! Data(ConfigTests.liveConfig.utf8).write(to: config)
        store = ConfigStore(url: dir.appendingPathComponent("deck.json"), layoutURL: dir.appendingPathComponent("none.json"), configURL: config)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func testNewDuplicateRenameResetDelete() throws {
        let claude = store.page
        try store.update { $0.newProfile(device: 0) }
        XCTAssertEqual(store.device.profile, "Profile")
        // Blank but for a Profile key where you see the bottom-right corner (knob on the right: physical key 12).
        XCTAssertEqual(store.page.keys.filter { $0.action != .blank }.map(\.action), [.profile])
        let seen = store.layout.grid
        XCTAssertEqual(seen.last!.last!.action, .profile)

        try store.update { $0.duplicateProfile("Profile", device: 0) }
        XCTAssertEqual(store.device.profile, "Profile copy")
        var doc = store.document
        try doc.renameProfile("Profile copy", to: "Music")
        try store.update { $0 = doc }
        XCTAssertEqual(store.device.profile, "Music")
        doc = store.document
        XCTAssertThrowsError(try doc.renameProfile("Music", to: "Claude Code"))

        // Reset: Claude Code goes back to v0.1's layout.
        try store.update { $0.devices[0].profile = "Claude Code"; $0.profiles[0].pages[0].keys[0] = KeySpec(.blank) }
        try store.update { $0.resetProfile("Claude Code", orientation: .knobRight) }
        XCTAssertEqual(store.page, claude)

        // Delete: the device moves to the first profile left; the last one stays.
        try store.update { $0.devices[0].profile = "Music" }
        doc = store.document
        try doc.deleteProfile("Music")
        try store.update { $0 = doc }
        XCTAssertEqual(store.device.profile, "Claude Code")
        doc = store.document
        try doc.deleteProfile("Profile")
        XCTAssertThrowsError(try doc.deleteProfile("Claude Code"))
        // All of it can be undone.
        while store.canUndo { store.undo() }
        XCTAssertEqual(store.document.profiles.map(\.name), ["Claude Code"])
    }

    func testTheProfileKeyCyclesAndHoldsBack() throws {
        try store.update { $0.newProfile(device: 0) }
        try store.update { $0.newProfile(device: 0) }
        let deck = DeckController(keyMap: store.keyMap, config: store.config, store: SessionStore(cfg: SessionConfig(), file: nil))
        let key = store.keyMap.keys.first { $0.action == .profile }!.index
        XCTAssertEqual(deck.press(key: key, heldMs: 100), [.switchProfile(next: true)])
        XCTAssertEqual(deck.press(key: key, heldMs: 900), [.switchProfile(next: false)])
        XCTAssertEqual(store.document.nextProfile(device: 0), "Claude Code") // "Profile 2" is last, wraps round
        deck.profileName = "Profile 2"
        XCTAssertTrue(deck.face(forKey: key).contains("PROFILE 2"))
    }
}

/// Pages in a profile and the knob's modes.
final class PageAndKnobTests: XCTestCase {
    var dir: URL!
    var store: ConfigStore!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("pages-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let config = dir.appendingPathComponent("config.json")
        try! Data(ConfigTests.liveConfig.utf8).write(to: config)
        store = ConfigStore(url: dir.appendingPathComponent("deck.json"), layoutURL: dir.appendingPathComponent("none.json"), configURL: config)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func deck() -> DeckController {
        DeckController(keyMap: store.keyMap, config: store.config, store: SessionStore(cfg: SessionConfig(), file: nil))
    }

    func testPagesAddRemoveMoveAndShow() throws {
        try store.update { $0.addPage(profile: "Claude Code", orientation: .knobRight) }
        try store.update { $0.addPage(profile: "Claude Code", orientation: .knobRight) }
        XCTAssertEqual(store.profile.pages.count, 3)
        let first = store.keyMap
        store.pageIndex = 1
        XCTAssertNotEqual(store.keyMap, first)
        XCTAssertEqual(store.keyMap.keys.filter { $0.action == .nextPage }.count, 1)
        // Edits go to the page on show.
        try store.updatePage { $0.keys[0] = KeySpec(.approve) }
        XCTAssertEqual(store.document.profiles[0].pages[1].keys[0].action, .approve)
        XCTAssertEqual(store.document.profiles[0].pages[0].keys[0].action, .slot)
        try store.update { $0.movePageEarlier(profile: "Claude Code", at: 1) }
        XCTAssertEqual(store.document.profiles[0].pages[0].keys[0].action, .approve)
        var doc = store.document
        try doc.removePage(profile: "Claude Code", at: 0)
        try doc.removePage(profile: "Claude Code", at: 0)
        XCTAssertThrowsError(try doc.removePage(profile: "Claude Code", at: 0))
        // A page index past the end shows the last page.
        try store.update { $0 = doc }
        store.pageIndex = 5
        XCTAssertEqual(store.page, store.profile.pages[0])
        XCTAssertEqual(try DeckDocument.parse(store.document.json()), store.document)
    }

    func testNextPageKeyAndTheSessionPageKeyStaySeparate() throws {
        try store.update { $0.addPage(profile: "Claude Code", orientation: .knobRight) }
        let d = deck()
        let sessionPage = store.keyMap.keys.first { $0.action == .page }!.index
        XCTAssertEqual(d.press(key: sessionPage, heldMs: 100), [], "the session Page key pages sessions inside the deck")
        store.pageIndex = 1
        let d2 = deck()
        let next = store.keyMap.keys.first { $0.action == .nextPage }!.index
        XCTAssertEqual(d2.press(key: next, heldMs: 100), [.switchPage(1)])
        XCTAssertEqual(d2.press(key: next, heldMs: 900), [.switchPage(0)])
        d2.profilePage = (1, 2)
        XCTAssertTrue(d2.face(forKey: next).contains("PAGE 2/2"))
    }

    func testKnobModes() throws {
        let cases: [(Action, [DeckAction], [DeckAction], [DeckAction])] = [
            (.volume, [.volume(1)], [.volume(-1)], [.volume(0)]),
            (.brightness, [.brightness(1)], [.brightness(-1)], []),
            (.nextPage, [.switchPage(1)], [.switchPage(-1)], [.switchPage(0)]),
            (.profile, [.stepProfile(1)], [.stepProfile(-1)], [.switchProfile(next: false)]),
        ]
        for (mode, up, down, press) in cases {
            try store.updatePage { $0.knob = mode; $0.strip[2] = .knob }
            let d = deck()
            XCTAssertEqual(d.turn(3), up, "\(mode)")
            XCTAssertEqual(d.turn(-1), down, "\(mode)")
            XCTAssertEqual(d.pressKnob(), press, "\(mode)")
        }
        // The bar region shows the mode and its value.
        try store.updatePage { $0.knob = .brightness }
        XCTAssertTrue(deck().face(forStrip: 2).contains("LIGHT"))
        XCTAssertTrue(deck().face(forStrip: 2).contains("60%"))
        // Effort stays as it was, and Claude Code keeps it unless changed.
        try store.updatePage { $0.knob = .effort }
        let d = deck()
        XCTAssertEqual(d.turn(1), [])
        XCTAssertEqual(d.pressKnob(), [.type("/effort xhigh", enter: true)])
        XCTAssertThrowsError(try store.updatePage { $0.keys[0] = KeySpec(.volume) })
    }
}

/// Exporting a profile to a file and importing it, with its images.
final class ProfileFileTests: XCTestCase {
    var dir: URL!
    var store: ConfigStore!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("pfile-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let config = dir.appendingPathComponent("config.json")
        try! Data(ConfigTests.liveConfig.utf8).write(to: config)
        store = ConfigStore(url: dir.appendingPathComponent("deck.json"), layoutURL: dir.appendingPathComponent("none.json"), configURL: config)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func testExportThenImportGivesTheSameProfileAndImages() throws {
        try FileManager.default.createDirectory(at: store.imagesURL, withIntermediateDirectories: true)
        let pic = Data([1, 2, 3, 4])
        try pic.write(to: store.imagesURL.appendingPathComponent("abc-pic.png"))
        try store.update { doc in
            doc.newProfile(device: 0)
            doc.profiles[1].pages[0].keys[0] = KeySpec(.text("/review", enter: true, to: .claude))
            doc.profiles[1].pages[0].keys[0].face = KeyFace(image: "abc-pic.png", label: "Rev")
        }
        let data = try ProfileFile.export("Profile", from: store.document, images: store.imagesURL)

        // Into another Mac's deck folder.
        let other = dir.appendingPathComponent("other", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let target = DeckDocument.imported(layout: nil, config: DeckConfig())
        let (doc, name) = try ProfileFile.importing(data, into: target, images: other.appendingPathComponent("images"))
        XCTAssertEqual(name, "Profile")
        XCTAssertEqual(doc.profiles[1], store.document.profiles[1])
        XCTAssertEqual(try Data(contentsOf: other.appendingPathComponent("images/abc-pic.png")), pic)

        // A name that is taken gets a number.
        let (twice, second) = try ProfileFile.importing(data, into: doc, images: other.appendingPathComponent("images"))
        XCTAssertEqual(second, "Profile 2")
        XCTAssertEqual(twice.profiles.count, 3)
    }

    func testABrokenFileChangesNothing() {
        let images = dir.appendingPathComponent("imgs")
        for bad in ["{", #"{"n1profile":1}"#, #"{"n1profile":1,"deck":{"version":2}}"#, #"{"n1profile":1,"deck":{},"images":{"../x":"AA=="}}"#] {
            XCTAssertThrowsError(try ProfileFile.importing(Data(bad.utf8), into: store.document, images: images), bad)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: images.path))
    }
}
