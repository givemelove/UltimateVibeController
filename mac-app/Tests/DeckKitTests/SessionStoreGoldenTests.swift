// The Swift session store must make the same board as the Node deck from the same files.
// Fixtures come from tools/make-store-fixtures.js.
import XCTest
@testable import DeckKit

final class SessionStoreGoldenTests: XCTestCase {
    func testStoreMatchesNodeStepByStep() throws {
        let url = Bundle.module.url(forResource: "store", withExtension: "json", subdirectory: "Fixtures")!
        let fx = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        let now = fx["now"] as! Double

        let home = FileManager.default.temporaryDirectory.appendingPathComponent("store-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        for f in fx["files"] as! [[String: Any]] {
            let file = home.appendingPathComponent(f["path"] as! String)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try (f["text"] as! String).write(to: file, atomically: false, encoding: .utf8)
            let mt = (f["mtimeMs"] as! Double) / 1000
            var times = [timespec(tv_sec: Int(mt), tv_nsec: 0), timespec(tv_sec: Int(mt), tv_nsec: 0)]
            XCTAssertEqual(utimensat(AT_FDCWD, file.path, &times, 0), 0)
        }
        let deckDir = home.appendingPathComponent("Library/Application Support/ClaudeDeck")
        let cfg = SessionConfig(DeckConfig.load(from: deckDir.appendingPathComponent("config.json")))
        XCTAssertEqual(cfg.slotCount, 6)
        let source = SessionSource(home: home)
        let store = SessionStore(cfg: cfg, file: deckDir.appendingPathComponent("slots.json"))

        for step in fx["steps"] as! [[String: Any]] {
            let action = step["action"] as! String
            switch action {
            case "apply": break
            case "hide first slot": store.hide(store.slots[0]!)
            case "cycle project": store.cycleProject()
            case "clear project": store.clearProject()
            default: XCTFail(action)
            }
            store.apply(source.snapshot(cfg, now: now))
            let want = step["state"] as! [String: Any]
            let label = "after \(action)"

            XCTAssertEqual(store.slots, (want["slots"] as! [Any]).map { $0 as? String }, label)
            XCTAssertEqual(store.hidden, (want["hidden"] as! [String: Any]).mapValues { ($0 as! NSNumber).doubleValue }, label)
            XCTAssertEqual(store.project, want["project"] as? String, label)
            XCTAssertEqual(store.overflow, want["overflow"] as! Int, label)
            XCTAssertEqual(store.projects.map(\.name), (want["projects"] as! [[String: Any]]).map { $0["name"] as! String }, label)
            XCTAssertEqual(store.projects.map(\.root), (want["projects"] as! [[String: Any]]).map { $0["root"] as! String }, label)
            XCTAssertEqual(store.focused?.id, want["focused"] as? String, label)
            XCTAssertEqual(store.needsMe().map(\.key), want["needsMe"] as! [String], label)
            XCTAssertEqual(store.needsMe(inProject: false).map(\.key), want["needsElsewhere"] as! [String], label)
            XCTAssertEqual(store.projectFolder, want["projectFolder"] as! String, label)
            XCTAssertEqual(Set(store.all.keys), Set(want["all"] as! [String]), label)

            let sessions = want["sessions"] as! [[String: Any]]
            XCTAssertEqual(Set(store.sessions.keys), Set(sessions.map { $0["key"] as! String }), label)
            for w in sessions {
                let key = w["key"] as! String
                guard let s = store.sessions[key] else { XCTFail("\(label): missing \(key)"); continue }
                let got: [String: String] = [
                    "hostId": s.hostId, "cliSessionId": s.cliSessionId, "title": s.title, "project": s.project, "root": s.root,
                    "effort": s.effort, "model": s.model, "state": s.state.rawValue, "detail": s.detail,
                    "since": String(Int(s.since)), "lastActivity": String(Int(s.lastActivity)),
                ]
                let exp: [String: String] = got.keys.reduce(into: [:]) { out, k in
                    if let n = w[k] as? NSNumber, !(w[k] is String) { out[k] = String(n.int64Value) } else { out[k] = w[k] as? String ?? "" }
                }
                XCTAssertEqual(got, exp, "\(label): \(key)")
            }
        }

        // The board survives a restart through slots.json.
        let again = SessionStore(cfg: cfg, file: deckDir.appendingPathComponent("slots.json"))
        XCTAssertEqual(again.slots, store.slots)
        XCTAssertEqual(again.hidden, store.hidden)
    }

    func testProjectRootAndBase() {
        XCTAssertEqual(projectRoot("/a/b/repo/.claude/worktrees/x"), "/a/b/repo")
        XCTAssertEqual(projectRoot("/a/b/repo/.worktrees/x/y"), "/a/b/repo")
        XCTAssertEqual(projectRoot("/w/x", commonDir: "/a/repo/.git"), "/a/repo")
        XCTAssertEqual(projectRoot("/w/x", gitRoot: "/a/repo2/"), "/a/repo2")
        XCTAssertEqual(base("/a/b/c/"), "c")
        XCTAssertEqual(base(""), "")
    }
}
