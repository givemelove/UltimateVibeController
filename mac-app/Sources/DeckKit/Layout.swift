// Which key does what, written as you see the pad, and which way up the pad is.
// Lives in ClaudeDeck/layout.json. The device profile says where the keys physically are;
// the orientation maps between the two.
import Foundation

/// How far the pad is turned clockwise from upright (knob and round buttons at the top).
public enum Orientation: String, CaseIterable, Codable {
    case knobTop = "knob-top"
    case knobRight = "knob-right"
    case knobBottom = "knob-bottom"
    case knobLeft = "knob-left"

    /// Quarter turns the pad is turned clockwise.
    public var turns: Int { Orientation.allCases.firstIndex(of: self)! }
    public init(turns: Int) { self = Orientation.allCases[((turns % 4) + 4) % 4] }
    /// Quarter turns each image must turn clockwise to read upright on the turned pad.
    public var imageTurns: Int { (4 - turns) % 4 }

    public var title: String {
        switch self {
        case .knobTop: return "Knob at the top"
        case .knobRight: return "Knob on the right"
        case .knobBottom: return "Knob at the bottom"
        case .knobLeft: return "Knob on the left"
        }
    }

    /// Where a physical key (row, col on a rows x cols pad) appears as you look at the pad.
    func seen(row r: Int, col c: Int, rows R: Int, cols C: Int) -> (row: Int, col: Int) {
        switch self {
        case .knobTop: return (r, c)
        case .knobRight: return (c, R - 1 - r)
        case .knobBottom: return (R - 1 - r, C - 1 - c)
        case .knobLeft: return (C - 1 - c, r)
        }
    }

    /// The grid size as you look at the pad.
    func seenSize(rows: Int, cols: Int) -> (rows: Int, cols: Int) {
        turns % 2 == 0 ? (rows, cols) : (cols, rows)
    }
}

public enum Action: String, CaseIterable {
    case slot, new, approve, reject, stop, archive, compact, model, next, project, page, effort, voice, blank
    /// A general action: the binding's command says what it does.
    case custom
    /// Switch profiles: tap for the next, hold for Claude Code.
    case profile
    /// Next page of the profile (not of sessions): tap for the next, hold for the first.
    case nextPage
    /// Knob modes: the Mac's output volume, the pad's brightness.
    case volume, brightness
    /// A bar region that shows the knob's mode and value.
    case knob
    /// A bar region that counts sessions working, waiting on you and done.
    case board
}

/// One key in the layout file: an action name, or an object with an action and a shortcut.
public struct KeySpec: Equatable {
    public var action: Action
    /// Keys to send instead of the action's usual shortcut, in SendKeys form (# Cmd, ^ Ctrl, % Option, + Shift).
    public var keys: String?
    /// What a custom key does.
    public var command: Command?
    /// What a hold does instead of the action's own hold.
    public var hold: Command?
    /// The key's own face instead of the action's.
    public var face: KeyFace?
    public init(_ action: Action, keys: String? = nil, hold: Command? = nil) { self.action = action; self.keys = keys; self.hold = hold }
    public init(_ command: Command, hold: Command? = nil) { action = .custom; self.command = command; self.hold = hold }
}

public struct Layout: Equatable {
    public var orientation: Orientation
    /// Rows as you see the pad.
    public var grid: [[KeySpec]]
    /// The round buttons, in the order the pad reports them.
    public var round: [KeySpec]
    /// The small screens on the top strip, left to right on the pad.
    public var strip: [Action]
    /// What the knob does.
    public var knob: Action

    public init(orientation: Orientation, grid: [[KeySpec]], round: [KeySpec], strip: [Action], knob: Action = .effort) {
        self.orientation = orientation; self.grid = grid; self.round = round; self.strip = strip; self.knob = knob
    }

    public struct Problem: Error, CustomStringConvertible, Equatable {
        public let description: String
    }

    // MARK: the default: the Node deck's grid

    /// src/keymap.js GRID, as the pad sits upright.
    static let nodeGrid: [[Action]] = [
        [.slot, .slot, .slot],
        [.slot, .slot, .slot],
        [.model, .compact, .page],
        [.archive, .next, .project],
        [.new, .approve, .reject],
    ]

    /// Today's Node deck layout, turned the way config.json "rotate" says the pad sits.
    /// rotate turns the images clockwise, so the pad itself is turned the other way.
    public static func `default`(config: DeckConfig, profile: DeviceProfile = .n1) -> Layout {
        let rotate = config.int("rotate") ?? 0
        let orientation = Orientation(turns: 4 - (rotate / 90) % 4)
        let upright = Layout(orientation: .knobTop, grid: nodeGrid.map { $0.map { KeySpec($0) } },
                             round: [KeySpec(.voice), KeySpec(.stop)], strip: [.voice, .stop, .effort])
        return upright.turned(to: orientation, profile: profile)
    }

    /// The same keys on the same physical buttons, written out for another orientation.
    public func turned(to target: Orientation, profile: DeviceProfile = .n1) -> Layout {
        guard target != orientation else { return self }
        let size = target.seenSize(rows: profile.rows, cols: profile.cols)
        var out = Array(repeating: Array(repeating: KeySpec(.blank), count: size.cols), count: size.rows)
        for r in 0..<profile.rows {
            for c in 0..<profile.cols {
                let from = orientation.seen(row: r, col: c, rows: profile.rows, cols: profile.cols)
                let to = target.seen(row: r, col: c, rows: profile.rows, cols: profile.cols)
                if from.row < grid.count, from.col < grid[from.row].count { out[to.row][to.col] = grid[from.row][from.col] }
            }
        }
        return Layout(orientation: target, grid: out, round: round, strip: strip, knob: knob)
    }

    // MARK: resolving onto the pad

    /// The layout mapped onto the physical keys. Throws if the grid does not fit the pad.
    public func keyMap(profile: DeviceProfile = .n1) throws -> KeyMap {
        let size = orientation.seenSize(rows: profile.rows, cols: profile.cols)
        guard grid.count == size.rows, grid.allSatisfy({ $0.count == size.cols }) else {
            throw Problem(description: "the grid must be \(size.rows) rows of \(size.cols) keys for \(orientation.title.lowercased())")
        }
        // Slots are numbered in reading order as you see the pad.
        var slotNumber: [String: Int] = [:]
        var n = 0
        for (r, row) in grid.enumerated() {
            for (c, spec) in row.enumerated() where spec.action == .slot {
                slotNumber["\(r),\(c)"] = n
                n += 1
            }
        }
        var keys: [KeyMap.Key] = []
        for r in 0..<profile.rows {
            for c in 0..<profile.cols {
                let s = orientation.seen(row: r, col: c, rows: profile.rows, cols: profile.cols)
                let spec = grid[s.row][s.col]
                keys.append(KeyMap.Key(index: keys.count, action: spec.action, keys: spec.keys,
                                       slot: slotNumber["\(s.row),\(s.col)"], command: spec.command, hold: spec.hold, face: spec.face))
            }
        }
        guard round.count <= profile.roundIds.count else {
            throw Problem(description: "the pad has \(profile.roundIds.count) round buttons, not \(round.count)")
        }
        guard strip.count <= profile.stripCount else {
            throw Problem(description: "the pad has \(profile.stripCount) strip screens, not \(strip.count)")
        }
        return KeyMap(keys: keys, slotsPerPage: n, round: round, strip: strip, imageTurns: orientation.imageTurns, knob: knob)
    }

    // MARK: the file

    /// The file, with one grid row per line so it reads like the pad.
    public func json() -> Data {
        func str(_ v: Any) -> String {
            String(data: try! JSONSerialization.data(withJSONObject: v, options: [.sortedKeys, .fragmentsAllowed]), encoding: .utf8)!
        }
        func spec(_ k: KeySpec) -> String {
            k.keys == nil ? str(k.action.rawValue) : str(["action": k.action.rawValue, "keys": k.keys!])
        }
        let rows = grid.map { "    [" + $0.map(spec).joined(separator: ", ") + "]" }.joined(separator: ",\n")
        let text = """
        {
          "orientation": \(str(orientation.rawValue)),
          "grid": [
        \(rows)
          ],
          "round": \(str(round.map(\.action.rawValue))),
          "strip": \(str(strip.map(\.rawValue)))
        }

        """
        return Data(text.utf8)
    }

    public static func parse(_ data: Data) throws -> Layout {
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw Problem(description: "layout.json is not valid JSON")
        }
        func action(_ v: Any, _ where_: String) throws -> Action {
            if v is NSNull { return .blank }
            guard let s = v as? String, let a = Action(rawValue: s) else {
                throw Problem(description: "unknown action \(v) in \(where_); use one of \(Action.allCases.map(\.rawValue).joined(separator: ", "))")
            }
            return a
        }
        let oName = obj["orientation"] as? String ?? Orientation.knobTop.rawValue
        guard let orientation = Orientation(rawValue: oName) else {
            throw Problem(description: "unknown orientation \(oName); use one of \(Orientation.allCases.map(\.rawValue).joined(separator: ", "))")
        }
        guard let rows = obj["grid"] as? [[Any]] else { throw Problem(description: "layout.json needs a grid: a list of rows") }
        let grid: [[KeySpec]] = try rows.enumerated().map { r, row in
            try row.enumerated().map { c, v in
                let at = "grid row \(r + 1), key \(c + 1)"
                if let o = v as? [String: Any] {
                    return KeySpec(try action(o["action"] ?? NSNull(), at), keys: o["keys"] as? String)
                }
                return KeySpec(try action(v, at))
            }
        }
        let round = try (obj["round"] as? [Any] ?? ["voice", "stop"]).map { KeySpec(try action($0, "round")) }
        let strip = try (obj["strip"] as? [Any] ?? ["voice", "stop", "effort"]).map { try action($0, "strip") }
        return Layout(orientation: orientation, grid: grid, round: round, strip: strip)
    }
}

/// The layout resolved onto the pad's physical keys.
public struct KeyMap: Equatable {
    public struct Key: Equatable {
        /// Physical key, 0 = top-left of the upright pad.
        public var index: Int
        public var action: Action
        public var keys: String?
        /// The slot number on a page (0-based), for slot keys.
        public var slot: Int?
        public var command: Command? = nil
        public var hold: Command? = nil
        public var face: KeyFace? = nil
    }
    public var keys: [Key]
    public var slotsPerPage: Int
    public var round: [KeySpec]
    public var strip: [Action]
    /// Quarter turns clockwise to apply to every image.
    public var imageTurns: Int
    public var knob: Action = .effort
}

/// Loads and saves layout.json, keeping the last good layout when the file breaks.
public final class LayoutStore {
    public let url: URL
    public private(set) var layout: Layout
    public private(set) var keyMap: KeyMap
    /// Why the file could not be used, shown in the menu. nil when it loaded.
    public private(set) var problem: String?
    let profile: DeviceProfile

    public init(url: URL = DeckPaths.layoutFile, config: DeckConfig, profile: DeviceProfile = .n1) {
        self.url = url
        self.profile = profile
        let fallback = Layout.default(config: config, profile: profile)
        layout = fallback
        keyMap = try! fallback.keyMap(profile: profile)
        if !FileManager.default.fileExists(atPath: url.path) { save() } else { reload() }
    }

    /// Read the file again. On a problem, keep the current layout and report it.
    @discardableResult
    public func reload() -> Bool {
        do {
            let l = try Layout.parse(Data(contentsOf: url))
            let map = try l.keyMap(profile: profile)
            layout = l
            keyMap = map
            problem = nil
            return true
        } catch {
            problem = "layout.json: \((error as? Layout.Problem)?.description ?? error.localizedDescription)"
            return false
        }
    }

    public func setOrientation(_ o: Orientation) {
        layout = layout.turned(to: o, profile: profile)
        keyMap = try! layout.keyMap(profile: profile)
        problem = nil
        save()
    }

    func save() {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? layout.json().write(to: url, options: .atomic)
    }
}
