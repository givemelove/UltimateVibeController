// The session list, ported from src/store.js. Two sources:
// 1. The Claude app's own session records (title, archived, effort, model, post-turn status).
// 2. The state files the Claude Code hook writes (live working / needs you / error).
// Times are JavaScript-style milliseconds, so the rules read the same as the Node deck's.
import Foundation

public typealias Millis = Double

public extension Date {
    var millis: Millis { timeIntervalSince1970 * 1000 }
    init(millis: Millis) { self.init(timeIntervalSince1970: millis / 1000) }
}

public struct SessionConfig: Equatable {
    public var windowHours: Double = 12       // show sessions active in the last N hours
    public var projectDays: Double = 7        // the Project key cycles projects active in the last N days
    public var projectCount: Int = 5          // ... at most this many, most recent first
    public var slotCount: Int = 48            // most sessions on the board
    public var blockedState: String = "input" // desktop "blocked" -> input (yellow) or error (red)
    public var workingFallbackSec: Double = 20
    /// Projects as the Claude app shows them: archived sessions' folders count, and saved
    /// places name them. Off reproduces the Node deck.
    public var desktopProjects = false

    public init() {}
    public init(_ c: DeckConfig) {
        func num(_ k: String) -> Double? { (c.raw[k] as? NSNumber).map(\.doubleValue) }
        if let v = num("windowHours") { windowHours = v }
        if let v = num("projectDays") { projectDays = v }
        if let v = num("projectCount") { projectCount = Int(v) }
        if let v = num("slotCount") { slotCount = Int(v) }
        if let v = c.string("blockedState") { blockedState = v }
        if let v = num("workingFallbackSec") { workingFallbackSec = v }
        if let v = c.raw["desktopProjects"] as? Bool { desktopProjects = v }
    }
}

public struct SessionRecord: Equatable {
    public struct Summary: Equatable { public var category: String; public var detail: String; public var needsAction: String }
    public var id = "", cliSessionId = "", title = "", cwd = "", root = ""
    public var archived = false
    public var effort = "", model = ""
    public var createdAt: Millis = 0, lastActivityAt: Millis = 0, lastFocusedAt: Millis = 0, latestUserFrameAt: Millis = 0
    public var completedTurns = 0
    public var summary: Summary?
    public var summaryFresh = false
    /// The transcript's last write, when it was looked up.
    public var tm: Millis = 0
}

public struct HookState: Equatable {
    public var key = "", hostSessionId = "", cliSessionId = "", cwd = "", state = "", detail = "", firstPrompt = ""
    public var at: Millis = 0
}

public struct Snapshot {
    public var now: Millis
    public var records: [SessionRecord]
    public var hooks: [HookState]
    /// The Claude app's saved places (named folders), which name projects as the app does.
    public var places: [Place] = []
    /// When the saved places file last changed.
    public var placesStamp: Millis = 0
    public init(now: Millis, records: [SessionRecord], hooks: [HookState], places: [Place] = [], placesStamp: Millis = 0) {
        self.now = now; self.records = records; self.hooks = hooks; self.places = places; self.placesStamp = placesStamp
    }
}

/// A folder the Claude app has saved under a name.
public struct Place: Equatable {
    public var name: String
    public var cwd: String
    public var lastUsed: Millis
    public init(name: String, cwd: String, lastUsed: Millis) { self.name = name; self.cwd = cwd; self.lastUsed = lastUsed }
}

public struct Session: Equatable {
    public var key: String
    public var hostId: String
    public var cliSessionId: String
    public var title: String
    public var project: String
    public var root: String
    public var effort: String
    public var model: String
    public var lastActivity: Millis
    public var lastFocusedAt: Millis
    public var state: SessionState
    public var since: Millis
    public var detail: String
}

public struct Project: Equatable {
    public var root: String
    /// The folder's name: what the board filters by and colours are kept under.
    public var name: String
    public var lastActivity: Millis
    /// The name to show: the Claude app's own name for the folder when it has one.
    public var title: String = ""
}

// MARK: - helpers shared with the Node deck

/// The last path component, ignoring empty ones.
func base(_ p: String) -> String {
    p.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? ""
}

/// Claude's own scratch folders for sessions started without a folder: not projects.
func isScratch(_ path: String) -> Bool { path.contains("/Application Support/Claude/scratch-workspaces/") }

/// Projects are grouped by folder name.
func sameProject(_ root: String, _ name: String) -> Bool { base(root).lowercased() == name.lowercased() }

/// The repo a session belongs to. Worktrees count as their main repo.
func projectRoot(_ cwd: String, commonDir: String? = nil, gitRoot: String? = nil) -> String {
    var p: String
    if let cd = commonDir, cd.range(of: #"[\\/]\.git$"#, options: [.regularExpression, .caseInsensitive]) != nil {
        p = cd.replacingOccurrences(of: #"[\\/]\.git$"#, with: "", options: [.regularExpression, .caseInsensitive])
    } else if let gr = gitRoot, !gr.isEmpty {
        p = gr
    } else {
        p = cwd
    }
    p = p.replacingOccurrences(of: #"[\\/]\.(claude[\\/])?worktrees[\\/].*$"#, with: "", options: [.regularExpression, .caseInsensitive])
    return p.replacingOccurrences(of: #"[\\/]+$"#, with: "", options: .regularExpression)
}

func summaryState(_ category: String, _ cfg: SessionConfig) -> SessionState? {
    switch category {
    case "completed", "review_ready": return .done
    case "needs_input": return .input
    case "blocked": return cfg.blockedState == "error" ? .error : .input
    case "failed": return .error
    default: return nil
    }
}

/// Decide the shown state of one session.
func resolve(_ rec: SessionRecord?, _ hook: HookState?, _ cfg: SessionConfig, now: Millis) -> (state: SessionState, since: Millis, detail: String) {
    var state: SessionState?
    var since: Millis = 0
    var detail = ""
    let tm = rec?.tm ?? 0
    if let hook, ["working", "input", "error"].contains(hook.state) {
        state = SessionState(rawValue: hook.state); since = hook.at; detail = hook.detail
        // Working with no hook event and no transcript write for 10 minutes is stale.
        if state == .working && now - max(hook.at, tm) > 10 * 60 * 1000 { state = nil }
    }
    if state == nil, let rec {
        let hookAt = hook?.at ?? 0
        let quietHook = hook == nil || hook!.state == "idle" || (hook!.state == "stopped" && tm > hook!.at + 3000)
        if quietHook && now - tm < cfg.workingFallbackSec * 1000 && tm > rec.lastActivityAt {
            state = .working; since = rec.latestUserFrameAt != 0 ? rec.latestUserFrameAt : tm
        } else if let s = rec.summary, rec.summaryFresh || hook == nil {
            state = summaryState(s.category, cfg)
            since = max(hookAt, rec.lastActivityAt)
            detail = !s.needsAction.isEmpty ? s.needsAction : s.detail
        }
        if state == nil, let hook, hook.state == "stopped" { state = .done; since = hook.at }
        if state == nil { state = rec.completedTurns > 0 ? .done : .idle; since = rec.lastActivityAt != 0 ? rec.lastActivityAt : rec.createdAt }
    }
    if state == nil, let hook { state = hook.state == "stopped" ? .done : .idle; since = hook.at }
    // Done and you have looked at it since: dim it.
    if state == .done, let rec, rec.lastFocusedAt > since + 1000 { state = .seen }
    return (state ?? .idle, since != 0 ? since : now, detail)
}

// MARK: - reading the files

/// Reads the Claude app's records, the hook's state files and transcript times from disk.
public final class SessionSource {
    let home: URL
    private var cache: [String: (mtime: Millis, rec: SessionRecord)] = [:]

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) { self.home = home }

    var desktopRoot: URL { home.appendingPathComponent("Library/Application Support/Claude/claude-code-sessions") }
    var stateDir: URL { home.appendingPathComponent("Library/Application Support/ClaudeDeck/state") }
    var projectsDir: URL { home.appendingPathComponent(".claude/projects") }

    /// A file's modification time in milliseconds, the way Node's mtimeMs reports it.
    static func mtime(_ path: String) -> Millis? {
        var st = stat()
        guard stat(path, &st) == 0 else { return nil }
        return Double(st.st_mtimespec.tv_sec) * 1000 + Double(st.st_mtimespec.tv_nsec) / 1e6
    }

    static func readJSON(_ path: String) -> [String: Any]? {
        guard let d = FileManager.default.contents(atPath: path) else { return nil }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }

    func list(_ url: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []).sorted()
    }

    /// The Claude app's saved places, from every account signed in on this Mac.
    func places() -> [Place] {
        let file = home.appendingPathComponent("Library/Application Support/Claude/ccd-session-presets.json")
        guard let j = Self.readJSON(file.path), let accounts = j["byAccount"] as? [String: Any] else { return [] }
        var out: [Place] = []
        for (_, v) in accounts {
            for p in (v as? [String: Any])?["presets"] as? [[String: Any]] ?? [] {
                guard let name = p["name"] as? String, let target = p["target"] as? [String: Any],
                      target["kind"] as? String == "local", let cwd = target["cwd"] as? String else { continue }
                out.append(Place(name: name, cwd: cwd, lastUsed: (p["lastUsedAt"] as? NSNumber)?.doubleValue ?? 0))
            }
        }
        return out
    }

    func records(since: Millis) -> [SessionRecord] {
        var out: [SessionRecord] = []
        for account in list(desktopRoot) {
            for org in list(desktopRoot.appendingPathComponent(account)) {
                let dir = desktopRoot.appendingPathComponent(account).appendingPathComponent(org)
                for f in list(dir) where f.hasPrefix("local_") && f.hasSuffix(".json") {
                    let path = dir.appendingPathComponent(f).path
                    guard let mt = Self.mtime(path), mt >= since else { continue }
                    if let hit = cache[path], hit.mtime == mt { out.append(hit.rec); continue }
                    guard let j = Self.readJSON(path), let id = j["sessionId"] as? String, !id.isEmpty else { continue }
                    out.append(Self.record(j, id: id))
                    cache[path] = (mt, out.last!)
                }
            }
        }
        return out
    }

    static func record(_ j: [String: Any], id: String) -> SessionRecord {
        func s(_ k: String) -> String { j[k] as? String ?? "" }
        func n(_ k: String) -> Double { (j[k] as? NSNumber)?.doubleValue ?? 0 }
        var r = SessionRecord()
        r.id = id
        r.cliSessionId = s("cliSessionId"); r.title = s("title"); r.cwd = s("cwd")
        let anchors = j["gitAnchors"] as? [String: Any]
        let origin = s("originCwd").isEmpty ? r.cwd : s("originCwd")
        r.root = projectRoot(origin, commonDir: anchors?["commonDir"] as? String, gitRoot: anchors?["gitRoot"] as? String)
        r.archived = (j["isArchived"] as? Bool) ?? ((j["isArchived"] as? NSNumber)?.boolValue ?? false)
        r.effort = s("effort"); r.model = s("model")
        r.createdAt = n("createdAt"); r.lastActivityAt = n("lastActivityAt"); r.lastFocusedAt = n("lastFocusedAt")
        r.latestUserFrameAt = n("latestUserFrameAt"); r.completedTurns = Int(n("completedTurns"))
        if let pts = j["postTurnSummary"] as? [String: Any] {
            r.summary = .init(category: pts["status_category"] as? String ?? "", detail: pts["status_detail"] as? String ?? "",
                              needsAction: pts["needs_action"] as? String ?? "")
            let forId = s("postTurnSummaryFor")
            r.summaryFresh = !forId.isEmpty && forId == s("lastAssistantUuid")
        }
        return r
    }

    func hooks() -> [HookState] {
        var byKey: [String: HookState] = [:]
        for f in list(stateDir) where f.hasSuffix(".json") {
            guard let j = Self.readJSON(stateDir.appendingPathComponent(f).path),
                  let key = j["key"] as? String, !key.isEmpty else { continue }
            var h = HookState()
            h.key = key
            h.hostSessionId = j["hostSessionId"] as? String ?? ""
            h.cliSessionId = j["cliSessionId"] as? String ?? ""
            h.cwd = j["cwd"] as? String ?? ""
            h.state = j["state"] as? String ?? ""
            h.detail = j["detail"] as? String ?? ""
            h.firstPrompt = j["firstPrompt"] as? String ?? ""
            h.at = (j["at"] as? NSNumber)?.doubleValue ?? 0
            if let prev = byKey[key], prev.at >= h.at { continue }
            byKey[key] = h
        }
        return byKey.values.sorted { $0.key < $1.key }
    }

    /// Claude Code appends to the transcript all through a turn, so a fresh time means working.
    func transcriptMtime(cwd: String, cliSessionId: String) -> Millis {
        guard !cwd.isEmpty, !cliSessionId.isEmpty else { return 0 }
        let dir = String(cwd.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" })
        return Self.mtime(projectsDir.appendingPathComponent(dir).appendingPathComponent("\(cliSessionId).jsonl").path) ?? 0
    }

    public func snapshot(_ cfg: SessionConfig, now: Millis = Date().millis) -> Snapshot {
        let window = cfg.windowHours * 3600 * 1000
        let since = now - max(window, cfg.projectDays * 86_400_000)
        let recs = records(since: since).map { r -> SessionRecord in
            guard now - r.lastActivityAt < window + 86_400_000 else { return r }
            var r = r
            r.tm = transcriptMtime(cwd: r.cwd, cliSessionId: r.cliSessionId)
            return r
        }
        let presets = home.appendingPathComponent("Library/Application Support/Claude/ccd-session-presets.json").path
        return Snapshot(now: now, records: recs, hooks: hooks(), places: places(), placesStamp: Self.mtime(presets) ?? 0)
    }
}

// MARK: - the board

/// The sessions on the board: sticky slots, hidden sessions and the chosen project,
/// kept in ClaudeDeck/slots.json (the same file the Node deck uses).
public final class SessionStore {
    public private(set) var cfg: SessionConfig
    let file: URL?
    let log: (String) -> Void

    public private(set) var slots: [String?]
    public private(set) var hidden: [String: Millis] = [:]
    /// Sessions pinned to a slot, by slot index. They keep that slot while others come and go.
    public private(set) var pinned: [String: Int] = [:]
    public private(set) var project: String?

    public private(set) var all: [String: Session] = [:]
    public private(set) var sessions: [String: Session] = [:]
    /// The order sessions were found in, which breaks ties like the Node deck's Maps do.
    private var allKeys: [String] = []
    private var sessionKeys: [String] = []
    public private(set) var projects: [Project] = []
    public private(set) var overflow = 0
    public private(set) var focused: SessionRecord?

    let persist: Bool

    /// persist false reads slots.json but never writes it (for previews while another deck runs).
    public init(cfg: SessionConfig, file: URL? = DeckPaths.deckDir.appendingPathComponent("slots.json"), persist: Bool = true,
                log: @escaping (String) -> Void = { _ in }) {
        self.cfg = cfg
        self.file = file
        self.persist = persist
        self.log = log
        slots = Array(repeating: nil, count: cfg.slotCount)
        if let file, let saved = SessionSource.readJSON(file.path), let s = saved["slots"] as? [Any] {
            for (i, k) in s.prefix(cfg.slotCount).enumerated() { slots[i] = (k as? String).flatMap { $0.isEmpty ? nil : $0 } }
            for (k, v) in saved["hidden"] as? [String: Any] ?? [:] { if let n = v as? NSNumber { hidden[k] = n.doubleValue } }
            project = (saved["project"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            for (k, v) in saved["pinned"] as? [String: Any] ?? [:] { if let n = v as? NSNumber { pinned[k] = n.intValue } }
        }
    }

    public func setConfig(_ c: SessionConfig) {
        cfg = c
        if slots.count != c.slotCount {
            slots = Array((slots + Array(repeating: nil, count: max(0, c.slotCount - slots.count))).prefix(c.slotCount))
        }
    }

    func save() {
        guard persist, let file else { return }
        let obj: [String: Any] = ["slots": slots.map { $0 as Any? ?? NSNull() }, "hidden": hidden, "project": project as Any? ?? NSNull(),
                                  "pinned": pinned]
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONSerialization.data(withJSONObject: obj).write(to: file, options: .atomic)
        } catch { log("save slots failed: \(error)") }
    }

    public func apply(_ snap: Snapshot) {
        let now = snap.now
        let since = now - cfg.windowHours * 3600 * 1000
        let recs = snap.records
        var hooks: [String: HookState] = [:]
        for h in snap.hooks { hooks[h.key] = h }
        var byId: [String: SessionRecord] = [:]
        for r in recs { byId[r.id] = r }
        var byCli: [String: SessionRecord] = [:]
        for r in recs { byCli[r.cliSessionId] = r }

        // The project list changes rarely: rebuild it when the Claude app's saved places or the
        // set of sessions change, every five minutes, or when asked (the Node deck rebuilt it each time).
        if projectsDue(snap) {
        // Projects for the Project key: most recently active first.
        var proj: [String: Project] = [:]
        var projOrder: [String] = []
        func note(_ k: String, _ p: Project) {
            if proj[k] == nil { projOrder.append(k) }
            proj[k] = p
        }
        // Archived sessions count too: the Claude app still lists their folders.
        for r in recs where (!r.archived || cfg.desktopProjects) && !r.root.isEmpty && !isScratch(r.root) {
            let k = base(r.root).lowercased()
            if let p = proj[k], r.lastActivityAt <= p.lastActivity { continue }
            note(k, Project(root: r.root, name: base(r.root), lastActivity: r.lastActivityAt))
        }
        for h in snap.hooks where h.state != "ended" {
            let root = projectRoot(h.cwd)
            if root.isEmpty || byId[h.key] != nil || isScratch(root) { continue }
            let k = base(root).lowercased()
            if let p = proj[k], h.at <= p.lastActivity { continue }
            note(k, Project(root: root, name: base(root), lastActivity: h.at))
        }
        // Saved places count when used lately, and give projects the app's own names.
        let recent = now - cfg.projectDays * 86_400_000
        for p in snap.places where cfg.desktopProjects && p.lastUsed >= recent && !isScratch(p.cwd) {
            let root = projectRoot(p.cwd)
            let k = base(root).lowercased()
            if k.isEmpty { continue }
            if let have = proj[k], p.lastUsed <= have.lastActivity { continue }
            note(k, Project(root: root, name: base(root), lastActivity: p.lastUsed))
        }
        for k in projOrder {
            let root = proj[k]!.root.lowercased()
            let place = snap.places.filter { projectRoot($0.cwd).lowercased() == root }.max { $0.lastUsed < $1.lastUsed }
            proj[k]!.title = place?.name ?? proj[k]!.name
        }
        projects = Array(projOrder.map { proj[$0]! }.filter { !cfg.desktopProjects || $0.lastActivity >= recent }.enumerated()
            .sorted { $0.element.lastActivity != $1.element.lastActivity ? $0.element.lastActivity > $1.element.lastActivity : $0.offset < $1.offset }
            .map(\.element).prefix(cfg.projectCount))
        }

        var all: [String: Session] = [:]
        var allOrder: [String] = []
        func put(_ s: Session) { if all[s.key] == nil { allOrder.append(s.key) }; all[s.key] = s }
        for r in recs {
            let hook = hooks[r.id]
            if r.archived || (r.lastActivityAt < since && !((hook?.at ?? -.infinity) >= since)) { continue }
            if hook?.state == "ended" { continue }
            let res = resolve(r, hook, cfg, now: now)
            let title = !r.title.isEmpty ? r.title : (!(hook?.firstPrompt ?? "").isEmpty ? hook!.firstPrompt : (!base(r.cwd).isEmpty ? base(r.cwd) : "Session"))
            put(Session(key: r.id, hostId: r.id, cliSessionId: "", title: title, project: base(r.root.isEmpty ? r.cwd : r.root),
                        root: r.root, effort: r.effort, model: r.model, lastActivity: max(r.lastActivityAt, hook?.at ?? 0),
                        lastFocusedAt: r.lastFocusedAt, state: res.state, since: res.since, detail: res.detail))
        }
        // CLI sessions and desktop sessions whose record we have not seen yet.
        for h in snap.hooks {
            if all[h.key] != nil || byId[h.key] != nil || h.state == "ended" || h.at < since { continue }
            if !h.cliSessionId.isEmpty && byCli[h.cliSessionId] != nil { continue }
            let res = resolve(nil, h, cfg, now: now)
            let root = projectRoot(h.cwd)
            let title = !h.firstPrompt.isEmpty ? h.firstPrompt : (!base(h.cwd).isEmpty ? base(h.cwd) : "CLI session")
            put(Session(key: h.key, hostId: h.hostSessionId, cliSessionId: h.cliSessionId, title: title, project: base(root),
                        root: root, effort: "", model: "", lastActivity: h.at, lastFocusedAt: 0,
                        state: res.state, since: res.since, detail: res.detail))
        }
        // Hidden sessions come back when they do something new.
        for (key, at) in hidden {
            guard let s = all[key] else {
                if now - at > 7 * 86_400_000 { hidden[key] = nil }
                continue
            }
            if s.lastActivity > at + 2000 { hidden[key] = nil } else { all[key] = nil; allOrder.removeAll { $0 == key } }
        }
        self.all = all
        allKeys = allOrder
        let visible = allOrder.filter { k in project == nil || sameProject(all[k]!.root, project!) }
        sessions = Dictionary(uniqueKeysWithValues: visible.map { ($0, all[$0]!) })
        sessionKeys = visible

        // Sticky slots: a session keeps its place until it leaves, then later ones shift up.
        // Pinned sessions stay in their own slot.
        let kept = slots.compactMap { $0 }.filter { sessions[$0] != nil }
        let packed = pack(kept)
        var changed = packed != slots
        slots = packed
        var placed = Set(slots.compactMap { $0 })
        // New sessions take the first free slot, most recent first.
        let waiting = visible.enumerated().filter { !placed.contains($0.element) }
            .sorted { sessions[$0.element]!.lastActivity != sessions[$1.element]!.lastActivity
                ? sessions[$0.element]!.lastActivity > sessions[$1.element]!.lastActivity : $0.offset < $1.offset }
            .map(\.element)
        for k in waiting {
            guard let free = slots.firstIndex(where: { $0 == nil }) else { break }
            slots[free] = k; placed.insert(k); changed = true
        }
        // Full: a session that needs you replaces the oldest quiet one.
        for k in waiting {
            let s = sessions[k]!
            if placed.contains(k) || !(s.state == .input || s.state == .error || s.state == .working) { continue }
            var victim = -1
            var oldest = Double.infinity
            for (i, sk) in slots.enumerated() {
                if let sk, pinned[sk] == nil, let o = sessions[sk], [.seen, .idle, .done].contains(o.state), o.lastActivity < oldest {
                    oldest = o.lastActivity; victim = i
                }
            }
            if victim == -1 { break }
            placed.remove(slots[victim]!)
            slots[victim] = k; placed.insert(k); changed = true
        }
        overflow = visible.filter { !placed.contains($0) }.count
        if changed { save() }

        // The session open in the app is the one focused most recently.
        var best: SessionRecord?
        for r in recs where !r.archived { if best == nil || r.lastFocusedAt > best!.lastFocusedAt { best = r } }
        focused = best
    }

    public func slot(_ i: Int) -> Session? {
        guard i >= 0, i < slots.count, let k = slots[i] else { return nil }
        return sessions[k]
    }

    public func hide(_ key: String) {
        guard let s = all[key] else { return }
        hidden[key] = s.lastActivity
        // Close the gap: later sessions shift up one slot. Hiding a pinned session unpins it.
        pinned[key] = nil
        slots = pack(slots.compactMap { $0 }.filter { $0 != key })
        save()
    }

    /// Lay keys out in order, with pinned ones (that are on the board) in their own slot.
    func pack(_ keys: [String]) -> [String?] {
        var out = [String?](repeating: nil, count: slots.count)
        var free = keys
        for k in keys {
            guard let i = pinned[k], i >= 0, i < out.count, out[i] == nil, sessions[k] != nil else { continue }
            out[i] = k
            free.removeAll { $0 == k }
        }
        var next = 0
        for k in free {
            while next < out.count, out[next] != nil { next += 1 }
            guard next < out.count else { break }
            out[next] = k
        }
        return out
    }

    private var projectsSignature = ""
    private var projectsAt: Millis = 0
    /// When the project list was last rebuilt.
    public private(set) var projectsRefreshedAt: Millis = 0

    /// Rebuild the project list on the next refresh.
    public func refreshProjects() { projectsSignature = "" }

    func projectsDue(_ snap: Snapshot) -> Bool {
        guard cfg.desktopProjects else { return true }
        let ids = snap.records.map { "\($0.id)\($0.archived ? "a" : "")\($0.root)" }.sorted().joined(separator: ",")
        let hookIds = snap.hooks.filter { $0.state != "ended" }.map(\.key).sorted().joined(separator: ",")
        let sig = "\(snap.placesStamp)|\(cfg.projectCount)|\(cfg.projectDays)|\(ids)|\(hookIds)"
        guard sig != projectsSignature || snap.now - projectsAt > 5 * 60_000 else { return false }
        projectsSignature = sig
        projectsAt = snap.now
        projectsRefreshedAt = snap.now
        return true
    }

    /// Pin a session to the slot it is in now, or unpin it.
    public func setPinned(_ key: String, _ on: Bool) {
        if on {
            guard let i = slots.firstIndex(of: key) else { return }
            pinned[key] = i
        } else {
            pinned[key] = nil
        }
        save()
    }

    /// The most recent sessions on the board or not, those that need you first.
    public func recent(limit: Int = 10) -> [Session] {
        let list = allKeys.compactMap { all[$0] }
        let needs = Set(needsMe(inProject: true).map(\.key) + needsMe(inProject: false).map(\.key))
        return Array(list.enumerated().sorted { a, b in
            let na = needs.contains(a.element.key), nb = needs.contains(b.element.key)
            if na != nb { return na }
            return a.element.lastActivity != b.element.lastActivity ? a.element.lastActivity > b.element.lastActivity : a.offset < b.offset
        }.map(\.element).prefix(limit))
    }

    /// How many sessions need you, in every project.
    public var needsYouCount: Int { needsMe(inProject: true).count + needsMe(inProject: false).count }

    /// Project key: all -> most recent project -> ... -> all.
    public func cycleProject() {
        let list = projects.map(\.name)
        let i = project.flatMap { p in list.firstIndex { $0.lowercased() == p.lowercased() } } ?? -1
        project = i + 1 < list.count ? list[i + 1] : nil
        slots = Array(repeating: nil, count: slots.count)
        save()
    }

    public func clearProject() {
        project = nil
        slots = Array(repeating: nil, count: slots.count)
        save()
    }

    public var projectName: String { project ?? "" }

    /// Folder for a new session in the chosen project (its most recently used location).
    public var projectFolder: String {
        guard let project else { return "" }
        return projects.first { $0.name.lowercased() == project.lowercased() }?.root ?? ""
    }

    /// Sessions waiting on you, longest wait first. inProject false: everywhere else.
    public func needsMe(inProject: Bool = true) -> [Session] {
        let src = inProject ? sessionKeys.map { sessions[$0]! } : allKeys.filter { sessions[$0] == nil }.map { all[$0]! }
        return src.enumerated().filter { $0.element.state == .input || $0.element.state == .error }
            .sorted { $0.element.since != $1.element.since ? $0.element.since < $1.element.since : $0.offset < $1.offset }
            .map(\.element)
    }
}
