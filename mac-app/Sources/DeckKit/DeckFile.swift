// deck.json: the app's one config file. It holds a list of devices (the pad and how it sits),
// a list of profiles (key theme and pages of bindings) and the app's settings. Bindings are
// stored per physical control, counted from the top left of the upright pad, so turning the
// pad never rewrites them. The file is written by hand-made JSON so it stays easy to read and
// edit: one row of keys per line, the keys in a fixed order.
import Foundation

/// A physical control on the pad. Numbers are 0-based here and 1-based in messages.
public enum Control: Hashable {
    /// A grid key, counted row by row from the top left of the upright pad.
    case key(Int)
    /// A round button, in the order the pad reports them.
    case round(Int)
    /// One of the small screens on the top strip, left to right on the upright pad.
    case strip(Int)
    case knob

    public enum Kind: CaseIterable { case key, round, strip, knob }

    public var kind: Kind {
        switch self {
        case .key: return .key
        case .round: return .round
        case .strip: return .strip
        case .knob: return .knob
        }
    }

    public var title: String {
        switch self {
        case .key(let i): return "Key \(i + 1)"
        case .round(let i): return "Round button \(i + 1)"
        case .strip(let i): return "Bar region \(i + 1)"
        case .knob: return "Knob"
        }
    }
}

public extension Action {
    /// The actions the deck controller does something with on each kind of control.
    static func allowed(on kind: Control.Kind) -> [Action] {
        switch kind {
        case .key: return Action.allCases.filter { ![.volume, .brightness, .knob, .board].contains($0) }
        case .round: return [.voice, .stop, .reject, .effort, .custom, .blank]
        case .strip: return [.voice, .stop, .effort, .knob, .board, .blank]
        case .knob: return [.effort, .volume, .brightness, .nextPage, .profile]
        }
    }

    /// The shortcut a grid key with this action sends, which a binding can override.
    var shortcutName: String? {
        switch self {
        case .approve: return "approve"
        case .reject: return "reject"
        case .stop: return "stop"
        case .archive: return "archive"
        case .voice: return "dictate"
        default: return nil
        }
    }
}

/// One page of bindings: every control on the pad.
public struct DeckPage: Equatable {
    /// Grid keys, row by row from the top left of the upright pad.
    public var keys: [KeySpec]
    public var round: [KeySpec]
    public var strip: [Action]
    public var knob: Action

    public init(keys: [KeySpec], round: [KeySpec], strip: [Action], knob: Action = .effort) {
        self.keys = keys; self.round = round; self.strip = strip; self.knob = knob
    }

    public func binding(_ c: Control) -> KeySpec? {
        switch c {
        case .key(let i): return i < keys.count ? keys[i] : nil
        case .round(let i): return i < round.count ? round[i] : nil
        case .strip(let i): return i < strip.count ? KeySpec(strip[i]) : nil
        case .knob: return KeySpec(knob)
        }
    }

    /// Set a control's binding. Strip regions and the knob keep only the action.
    public mutating func set(_ c: Control, _ spec: KeySpec) {
        var spec = spec
        if c.kind != .key { spec.face = nil }
        switch c {
        case .key(let i): keys[i] = spec
        case .round(let i): round[i] = spec
        case .strip(let i): strip[i] = spec.action
        case .knob: knob = spec.action
        }
    }
}

/// A named set of pages. v0.2 has one profile with one page.
public struct DeckProfile: Equatable {
    public var name: String
    public var keyTheme: String
    public var pages: [DeckPage]
    public init(name: String, keyTheme: String, pages: [DeckPage]) { self.name = name; self.keyTheme = keyTheme; self.pages = pages }
}

/// One pad: how it sits and the hardware facts config.json could override.
public struct DeckDevice: Equatable {
    /// The pad's USB serial number, or DeckDocument.unknownSerial when it reports none.
    public var id: String
    public var name: String
    public var model: String
    public var orientation: Orientation
    public var brightness: Int
    /// The body colour, for drawing the pad: one of DeckDevice.colors.
    public var color: String
    /// The active profile's name.
    public var profile: String
    public var keyPx: Int?
    public var stripPx: Int?
    public var slotScheme: String?
    public var modeByte: Int?

    public static let colors = ["black", "white"]

    public init(id: String, name: String, model: String, orientation: Orientation, brightness: Int, color: String = "black", profile: String,
                keyPx: Int? = nil, stripPx: Int? = nil, slotScheme: String? = nil, modeByte: Int? = nil) {
        self.id = id; self.name = name; self.model = model; self.orientation = orientation; self.brightness = brightness
        self.color = color
        self.profile = profile; self.keyPx = keyPx; self.stripPx = stripPx; self.slotScheme = slotScheme; self.modeByte = modeByte
    }
}

// MARK: settings

public enum SettingValue: Equatable {
    case number(Double), bool(Bool), text(String)

    var any: Any {
        switch self {
        case .number(let n): return n
        case .bool(let b): return b
        case .text(let s): return s
        }
    }
}

/// One setting the app used to read from config.json: where it sits in deck.json, the
/// config.json key it stands for, and what values it takes.
public struct SettingSpec {
    public enum Kind: Equatable {
        case number(ClosedRange<Double>, unit: String, whole: Bool)
        case bool
        case choice([String])
    }
    public let group: String
    public let key: String
    /// The config.json key, which the deck controller and session store read.
    public let configKey: String
    public let title: String
    public let kind: Kind

    /// Every setting, in the order the file and the panes list them.
    public static let all: [SettingSpec] = [
        .init(group: "sessions", key: "windowHours", configKey: "windowHours", title: "Show sessions active in the last",
              kind: .number(1...720, unit: "hours", whole: false)),
        .init(group: "sessions", key: "projectCount", configKey: "projectCount", title: "Projects the Project key cycles",
              kind: .number(1...20, unit: "projects", whole: true)),
        .init(group: "sessions", key: "projectDays", configKey: "projectDays", title: "Projects active in the last",
              kind: .number(1...365, unit: "days", whole: false)),
        .init(group: "sessions", key: "slotCount", configKey: "slotCount", title: "Most sessions on the board",
              kind: .number(1...200, unit: "sessions", whole: true)),
        .init(group: "sessions", key: "blockedState", configKey: "blockedState", title: "A blocked session shows as",
              kind: .choice(["input", "error"])),
        .init(group: "sessions", key: "workingFallbackSec", configKey: "workingFallbackSec", title: "Count as working after a transcript write for",
              kind: .number(0...600, unit: "seconds", whole: false)),
        .init(group: "sessions", key: "projectColors", configKey: "projectColors", title: "Colour each project's slots", kind: .bool),
        .init(group: "sessions", key: "notify", configKey: "notify", title: "Notify me when a session needs me", kind: .bool),
        .init(group: "sessions", key: "jumpToClaude", configKey: "jumpToClaude", title: "Switch the pad to Claude Code when a session needs me", kind: .bool),
        .init(group: "display", key: "dimAtNight", configKey: "dimAtNight", title: "Dim the pad at night", kind: .bool),
        .init(group: "display", key: "nightBrightness", configKey: "nightBrightness", title: "Night brightness",
              kind: .number(0...100, unit: "%", whole: true)),
        .init(group: "display", key: "nightStart", configKey: "nightStart", title: "Start dimming at",
              kind: .number(0...23, unit: "o'clock", whole: true)),
        .init(group: "display", key: "nightEnd", configKey: "nightEnd", title: "Brighten again at",
              kind: .number(0...23, unit: "o'clock", whole: true)),
        .init(group: "voice", key: "tapSends", configKey: "voiceTapSends", title: "A second tap sends the prompt", kind: .bool),
        .init(group: "voice", key: "sendMs", configKey: "voiceSendMs", title: "Wait before sending after a tap",
              kind: .number(0...10_000, unit: "ms", whole: true)),
        .init(group: "voice", key: "holdSendMs", configKey: "voiceHoldSendMs", title: "Wait before sending after a hold",
              kind: .number(0...20_000, unit: "ms", whole: true)),
        .init(group: "effort", key: "applyMs", configKey: "effortApplyMs", title: "Knob waits before applying the effort",
              kind: .number(0...10_000, unit: "ms", whole: true)),
    ]

    public static let groups = ["sessions", "voice", "effort", "display"]

    public static func named(_ configKey: String) -> SettingSpec? { all.first { $0.configKey == configKey } }

    /// The value the deck uses when the file sets none (v0.1's defaults).
    public func defaultValue(given values: [String: SettingValue]) -> SettingValue {
        switch configKey {
        case "windowHours": return .number(12)
        case "projectDays": return .number(7)
        case "projectCount": return .number(10)
        case "slotCount": return .number(48)
        case "blockedState": return .text("input")
        case "workingFallbackSec": return .number(20)
        case "projectColors": return .bool(true)
        case "notify": return .bool(false)
        case "jumpToClaude": return .bool(true)
        case "dimAtNight": return .bool(false)
        case "nightBrightness": return .number(15)
        case "nightStart": return .number(21)
        case "nightEnd": return .number(7)
        case "voiceTapSends": return .bool(true)
        case "voiceSendMs": return .number(1000)
        case "voiceHoldSendMs":
            if case .number(let send)? = values["voiceSendMs"] { return .number(send + 1500) }
            return .number(2500)
        case "effortApplyMs": return .number(2000)
        default: return .number(0)
        }
    }

    /// Why a value cannot work, or nil.
    public func problem(with v: SettingValue) -> String? {
        switch (kind, v) {
        case let (.number(range, unit, whole), .number(n)):
            if !range.contains(n) { return "\(key) must be from \(Self.format(range.lowerBound)) to \(Self.format(range.upperBound)) \(unit)" }
            if whole && n != n.rounded() { return "\(key) must be a whole number" }
            return nil
        case (.bool, .bool): return nil
        case let (.choice(options), .text(s)):
            return options.contains(s) ? nil : "\(key) must be one of \(options.joined(separator: ", "))"
        default:
            return "\(key) has the wrong kind of value"
        }
    }

    static func format(_ n: Double) -> String { n == n.rounded() ? String(Int(n)) : String(n) }
}

/// The shortcuts the Shortcuts settings can change, in the order the pane lists them.
public let shortcutNames = ["approve", "reject", "stop", "clear", "dictate", "archive"]

// MARK: the document

public struct DeckDocument: Equatable {
    /// 2 added general actions and hold actions. A version 1 file reads as it always did.
    public static let currentVersion = 2
    /// The device key for a pad that reports no USB serial number (the N1 reports none).
    public static let unknownSerial = "n1"

    public var version = DeckDocument.currentVersion
    public var devices: [DeckDevice]
    public var profiles: [DeckProfile]
    /// Settings by config.json key. A setting the file leaves out takes its default.
    public var settings: [String: SettingValue]
    /// Shortcut overrides by name; the rest are Claude's Mac shortcuts.
    public var shortcuts: [String: String]
    /// Project colours you chose, by project name ("#rrggbb"); the rest are picked from the name.
    public var projectColors: [String: String] = [:]
    /// Profiles that follow the app in front, first match wins. An app with no rule leaves the
    /// pad on its current profile.
    public var appRules: [AppRule] = []
    /// Status colours you chose, by state (working, input, error, done, seen, idle).
    public var statusColors: [String: String] = [:]

    public struct AppRule: Equatable {
        /// The app's bundle id, such as com.apple.Safari.
        public var app: String
        /// The app's name, for showing.
        public var name: String
        public var profile: String
        public init(app: String, name: String, profile: String) { self.app = app; self.name = name; self.profile = profile }
    }

    /// The profile the rules pick for an app, or nil to stay put.
    public func profile(forApp bundleId: String) -> String? {
        appRules.first { $0.app == bundleId && profileIndex(named: $0.profile) != nil }?.profile
    }

    public init(devices: [DeckDevice], profiles: [DeckProfile], settings: [String: SettingValue] = [:], shortcuts: [String: String] = [:]) {
        self.devices = devices; self.profiles = profiles; self.settings = settings; self.shortcuts = shortcuts
    }

    /// Colours a project gets from its name when you have not chosen one.
    public static let bandColors = ["#38bdf8", "#a78bfa", "#f472b6", "#fb923c", "#facc15", "#4ade80", "#2dd4bf", "#f87171", "#818cf8", "#e879f9"]

    /// A project's band colour: the one you chose, else one picked from its name.
    public func projectColor(_ project: String) -> String {
        if let c = projectColors[project] { return c }
        // FNV-1a over the lowercased name, so a project keeps its colour across runs.
        var h: UInt32 = 2_166_136_261
        for b in project.lowercased().utf8 { h = (h ^ UInt32(b)) &* 16_777_619 }
        return Self.bandColors[Int(h % UInt32(Self.bandColors.count))]
    }

    public struct Problem: Error, CustomStringConvertible, Equatable {
        public let description: String
        public init(_ d: String) { description = d }
    }

    // MARK: lookups

    /// The device entry for a pad: by its serial, else the first.
    public func deviceIndex(serial: String? = nil) -> Int {
        if let serial, let i = devices.firstIndex(where: { $0.id == serial }) { return i }
        return 0
    }

    public func profileIndex(named name: String) -> Int? { profiles.firstIndex { $0.name == name } }

    /// The hardware with the device's overrides.
    public func hardware(device d: DeckDevice, base: DeviceProfile = .n1) -> DeviceProfile {
        var p = base
        if let v = d.keyPx { p.keyPx = v }
        if let v = d.stripPx { p.stripPx = v }
        if let v = d.slotScheme { p.slotScheme = v }
        return p
    }

    /// The bindings of a device's active profile, laid out as the pad is seen.
    public func layout(device d: DeckDevice, page n: Int = 0, base: DeviceProfile = .n1) -> Layout {
        let p = profiles[profileIndex(named: d.profile) ?? 0]
        let page = p.pages[min(max(0, n), p.pages.count - 1)]
        let cols = base.cols
        let grid = stride(from: 0, to: page.keys.count, by: cols).map { Array(page.keys[$0..<min($0 + cols, page.keys.count)]) }
        return Layout(orientation: .knobTop, grid: grid, round: page.round, strip: page.strip, knob: page.knob)
            .turned(to: d.orientation, profile: base)
    }

    /// The settings in the form the deck controller, session store and pad connection read.
    public func config(device d: DeckDevice) -> DeckConfig {
        var raw: [String: Any] = [:]
        for (k, v) in settings { raw[k] = v.any }
        // The Project key holds up to 10 projects unless set (v0.1 held 5).
        if settings["projectCount"] == nil { raw["projectCount"] = 10 }
        raw["desktopProjects"] = true
        if !shortcuts.isEmpty { raw["shortcuts"] = shortcuts }
        raw["keyTheme"] = profiles[profileIndex(named: d.profile) ?? 0].keyTheme
        raw["brightness"] = d.brightness
        if let v = d.keyPx { raw["keyPx"] = v }
        if let v = d.stripPx { raw["stripPx"] = v }
        if let v = d.slotScheme { raw["slotScheme"] = v }
        if let v = d.modeByte { raw["modeByte"] = v }
        return DeckConfig(raw: raw)
    }

    /// A setting's value, or its default when the file sets none.
    public func value(_ spec: SettingSpec) -> SettingValue {
        settings[spec.configKey] ?? spec.defaultValue(given: settings)
    }

    // MARK: import

    /// The first document, from v0.1's layout (nil when there is no layout.json) and config.json.
    public static func imported(layout: Layout?, config: DeckConfig, base: DeviceProfile = .n1) -> DeckDocument {
        // A layout that does not fit the pad would not have run in v0.1 either: use the default.
        let usable = layout.flatMap { (try? $0.keyMap(profile: base)) != nil ? $0 : nil }
        let seen = usable ?? Layout.default(config: config, profile: base)
        let upright = seen.turned(to: .knobTop, profile: base)
        // v0.1 let some things through that do nothing; leave them out so the document is valid.
        func fit(_ list: [Action], _ kind: Control.Kind, _ count: Int) -> [Action] {
            let kept = list.prefix(count).map { Action.allowed(on: kind).contains($0) && $0 != .custom ? $0 : .blank }
            return kept + Array(repeating: .blank, count: count - kept.count)
        }
        let keys = upright.grid.flatMap { $0 }.map { k -> KeySpec in
            guard let keys = k.keys, k.action.shortcutName != nil, (try? SendKeys.parse(keys)) != nil, !keys.isEmpty else { return KeySpec(k.action) }
            return k
        }
        let page = DeckPage(keys: keys, round: fit(upright.round.map(\.action), .round, base.roundIds.count).map { KeySpec($0) },
                            strip: fit(upright.strip, .strip, base.stripCount))
        let theme = config.string("keyTheme") == "dark" ? "dark" : "light"
        let profile = DeckProfile(name: "Claude Code", keyTheme: theme, pages: [page])
        let device = DeckDevice(id: unknownSerial, name: "N1", model: "n1", orientation: seen.orientation,
                                brightness: min(100, max(0, config.brightness)), profile: profile.name,
                                keyPx: config.keyPx, stripPx: config.stripPx,
                                slotScheme: config.slotScheme.flatMap { ["identity", "flip-rows"].contains($0) ? $0 : nil },
                                modeByte: config.int("modeByte").flatMap { (0...255).contains($0) ? $0 : nil })
        var settings: [String: SettingValue] = [:]
        for spec in SettingSpec.all {
            guard let v = config.raw[spec.configKey] else { continue }
            switch spec.kind {
            case .bool: if let b = v as? Bool { settings[spec.configKey] = .bool(b) }
            case .choice: if let s = v as? String { settings[spec.configKey] = .text(s) }
            case .number: if let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() { settings[spec.configKey] = .number(n.doubleValue) }
            }
            if let v = settings[spec.configKey], spec.problem(with: v) != nil { settings[spec.configKey] = nil }
        }
        let shortcuts = (config.raw["shortcuts"] as? [String: String] ?? [:]).filter {
            shortcutNames.contains($0.key) && !$0.value.isEmpty && (try? SendKeys.parse($0.value)) != nil
        }
        return DeckDocument(devices: [device], profiles: [profile], settings: settings, shortcuts: shortcuts)
    }

    // MARK: validation

    /// Throws the first thing in the document that cannot work, naming where it is.
    public func validate(base: DeviceProfile = .n1) throws {
        guard version == Self.currentVersion else { throw Problem("version \(version) is not one this app reads (\(Self.currentVersion))") }
        guard !devices.isEmpty else { throw Problem("devices is empty; it needs the pad") }
        guard !profiles.isEmpty else { throw Problem("profiles is empty; it needs at least one") }
        var names = Set<String>()
        for p in profiles {
            let at = "profile \(p.name)"
            guard !p.name.trimmingCharacters(in: .whitespaces).isEmpty else { throw Problem("a profile has no name") }
            guard names.insert(p.name).inserted else { throw Problem("two profiles are named \(p.name)") }
            guard ["light", "dark"].contains(p.keyTheme) else { throw Problem("\(at): keyTheme must be light or dark") }
            guard !p.pages.isEmpty else { throw Problem("\(at) has no pages") }
            for (n, page) in p.pages.enumerated() {
                try validate(page, at: "\(at), page \(n + 1)", base: base)
            }
        }
        for d in devices {
            let at = "device \(d.id)"
            guard profileIndex(named: d.profile) != nil else { throw Problem("\(at): there is no profile named \(d.profile)") }
            guard (0...100).contains(d.brightness) else { throw Problem("\(at): brightness must be from 0 to 100") }
            guard DeckDevice.colors.contains(d.color) else { throw Problem("\(at): color must be one of \(DeckDevice.colors.joined(separator: ", "))") }
            if let v = d.keyPx, v <= 0 { throw Problem("\(at): keyPx must be above 0") }
            if let v = d.stripPx, v <= 0 { throw Problem("\(at): stripPx must be above 0") }
            if let v = d.slotScheme, !["identity", "flip-rows"].contains(v) { throw Problem("\(at): slotScheme must be identity or flip-rows") }
            if let v = d.modeByte, !(0...255).contains(v) { throw Problem("\(at): modeByte must be from 0 to 255") }
        }
        for (key, v) in settings {
            guard let spec = SettingSpec.named(key) else { throw Problem("settings: unknown setting \(key)") }
            if let why = spec.problem(with: v) { throw Problem("settings.\(spec.group): \(why)") }
        }
        for r in appRules {
            guard !r.app.isEmpty else { throw Problem("settings.apps: a rule has no app") }
            guard profileIndex(named: r.profile) != nil else { throw Problem("settings.apps: \(r.name) points at a profile named \(r.profile), which does not exist") }
        }
        for (state, color) in statusColors {
            guard SessionState(rawValue: state) != nil else { throw Problem("settings.statusColors: unknown state \(state)") }
            guard color.range(of: "^#[0-9a-fA-F]{6}$", options: .regularExpression) != nil else { throw Problem("settings.statusColors.\(state): the colour must be #rrggbb") }
        }
        for (name, color) in projectColors where color.range(of: "^#[0-9a-fA-F]{6}$", options: .regularExpression) == nil {
            throw Problem("settings.projects.\(name): the colour must be #rrggbb")
        }
        for (name, keys) in shortcuts {
            guard shortcutNames.contains(name) else { throw Problem("settings.shortcuts: unknown shortcut \(name); use one of \(shortcutNames.joined(separator: ", "))") }
            try Self.checkKeys(keys, at: "settings.shortcuts.\(name)")
        }
    }

    func validate(_ page: DeckPage, at: String, base: DeviceProfile) throws {
        guard page.keys.count == base.keyCount else { throw Problem("\(at): keys must list \(base.keyCount) keys, not \(page.keys.count)") }
        guard page.round.count == base.roundIds.count else { throw Problem("\(at): round must list \(base.roundIds.count) buttons, not \(page.round.count)") }
        guard page.strip.count == base.stripCount else { throw Problem("\(at): strip must list \(base.stripCount) regions, not \(page.strip.count)") }
        var controls: [(Control, KeySpec)] = page.keys.enumerated().map { (.key($0), $1) }
        controls += page.round.enumerated().map { (.round($0), $1) }
        controls += page.strip.enumerated().map { (.strip($0), KeySpec($1)) }
        controls.append((.knob, KeySpec(page.knob)))
        for (c, spec) in controls {
            let allowed = Action.allowed(on: c.kind)
            guard allowed.contains(spec.action) else {
                throw Problem("\(at), \(c.title.lowercased()): \(spec.action.rawValue) does nothing there; use one of \(allowed.map(\.rawValue).joined(separator: ", "))")
            }
            let where_ = "\(at), \(c.title.lowercased())"
            if let keys = spec.keys {
                guard spec.action.shortcutName != nil else {
                    throw Problem("\(where_): \(spec.action.rawValue) sends no shortcut, so it takes no keys")
                }
                try Self.checkKeys(keys, at: where_)
            }
            if spec.action == .custom {
                guard let command = spec.command else { throw Problem("\(where_): a custom key needs something to do") }
                if let why = command.problem() { throw Problem("\(where_): \(why)") }
            } else if spec.command != nil {
                throw Problem("\(where_): \(spec.action.rawValue) is a built-in action and takes no command")
            }
            if let face = spec.face {
                guard c.kind == .key else { throw Problem("\(where_): only keys show a face") }
                if let why = face.problem { throw Problem("\(where_): \(why)") }
            }
            if let hold = spec.hold {
                guard c.kind == .key || c.kind == .round else { throw Problem("\(where_): only keys and round buttons take a hold action") }
                if let why = hold.problem() { throw Problem("\(where_), hold: \(why)") }
            }
        }
    }

    static func checkKeys(_ keys: String, at: String) throws {
        guard !keys.isEmpty else { throw Problem("\(at): the shortcut is empty") }
        do { _ = try SendKeys.parse(keys) } catch { throw Problem("\(at): \(error)") }
    }
}

// MARK: the file

extension DeckDocument {
    /// The file: a fixed key order, one row of keys per line.
    public func json(base: DeviceProfile = .n1) -> Data {
        func str(_ v: Any) -> String {
            String(data: try! JSONSerialization.data(withJSONObject: v, options: [.sortedKeys, .fragmentsAllowed, .withoutEscapingSlashes]), encoding: .utf8)!
        }
        func spec(_ k: KeySpec) -> String {
            if k.keys == nil, k.hold == nil, k.face == nil, k.action != .custom { return str(k.action.rawValue) }
            var o: [String: Any] = k.action == .custom ? (k.command?.json ?? [:]) : ["action": k.action.rawValue]
            if let keys = k.keys { o["keys"] = keys }
            if let hold = k.hold { o["hold"] = hold.json }
            if let face = k.face { o["face"] = face.json }
            return str(o)
        }
        func object(_ pairs: [(String, String)], indent: String) -> String {
            guard !pairs.isEmpty else { return "{}" }
            return "{\n" + pairs.map { "\(indent)  \(str($0.0)): \($0.1)" }.joined(separator: ",\n") + "\n\(indent)}"
        }
        func list(_ items: [String], indent: String) -> String {
            "[\n" + items.map { indent + "  " + $0 }.joined(separator: ",\n") + "\n\(indent)]"
        }
        func number(_ n: Double) -> String { SettingSpec.format(n) }

        let devices = devices.map { d -> String in
            var pairs: [(String, String)] = [
                ("id", str(d.id)), ("name", str(d.name)), ("model", str(d.model)),
                ("orientation", str(d.orientation.rawValue)), ("brightness", String(d.brightness)), ("color", str(d.color)),
                ("profile", str(d.profile)),
            ]
            if let v = d.keyPx { pairs.append(("keyPx", String(v))) }
            if let v = d.stripPx { pairs.append(("stripPx", String(v))) }
            if let v = d.slotScheme { pairs.append(("slotScheme", str(v))) }
            if let v = d.modeByte { pairs.append(("modeByte", String(v))) }
            return object(pairs, indent: "    ")
        }
        let profiles = profiles.map { p -> String in
            let pages = p.pages.map { page -> String in
                let rows = stride(from: 0, to: page.keys.count, by: base.cols).map {
                    page.keys[$0..<min($0 + base.cols, page.keys.count)].map(spec).joined(separator: ", ")
                }
                return object([
                    ("keys", list(rows, indent: "          ")),
                    ("round", "[" + page.round.map(spec).joined(separator: ", ") + "]"),
                    ("strip", "[" + page.strip.map { str($0.rawValue) }.joined(separator: ", ") + "]"),
                    ("knob", str(page.knob.rawValue)),
                ], indent: "        ")
            }
            return object([("name", str(p.name)), ("keyTheme", str(p.keyTheme)), ("pages", list(pages, indent: "      "))], indent: "    ")
        }
        var groups: [(String, String)] = SettingSpec.groups.map { g in
            let pairs = SettingSpec.all.filter { $0.group == g }.compactMap { spec -> (String, String)? in
                guard let v = settings[spec.configKey] else { return nil }
                switch v {
                case .number(let n): return (spec.key, number(n))
                case .bool(let b): return (spec.key, b ? "true" : "false")
                case .text(let s): return (spec.key, str(s))
                }
            }
            return (g, object(pairs, indent: "    "))
        }
        let shortcutPairs = shortcutNames.compactMap { n in shortcuts[n].map { (n, str($0)) } }
        groups.append(("shortcuts", object(shortcutPairs, indent: "    ")))
        if !appRules.isEmpty {
            groups.append(("apps", list(appRules.map { str(["app": $0.app, "name": $0.name, "profile": $0.profile]) }, indent: "    ")))
        }
        if !statusColors.isEmpty {
            groups.append(("statusColors", object(statusColors.keys.sorted().map { ($0, str(statusColors[$0]!)) }, indent: "    ")))
        }
        if !projectColors.isEmpty {
            groups.append(("projects", object(projectColors.keys.sorted().map { ($0, str(projectColors[$0]!)) }, indent: "    ")))
        }

        let text = object([
            ("version", String(version)),
            ("devices", list(devices, indent: "  ")),
            ("profiles", list(profiles, indent: "  ")),
            ("settings", object(groups, indent: "  ")),
        ], indent: "") + "\n"
        return Data(text.utf8)
    }

    /// Read a file. Every problem names where it is. Unknown keys are refused, so a typo
    /// does not quietly do nothing.
    public static func parse(_ data: Data) throws -> DeckDocument {
        let top: Any
        do { top = try JSONSerialization.jsonObject(with: data) } catch {
            let detail = (error as NSError).userInfo[NSDebugDescriptionErrorKey] as? String ?? "it does not parse"
            throw Problem("deck.json is not valid JSON: \(detail)")
        }
        let r = try Reader(top, at: "deck.json")
        try r.only(["version", "devices", "profiles", "settings"])
        let version = try r.int("version")
        guard (1...currentVersion).contains(version) else { throw Problem("deck.json version \(version) is not one this app reads (\(currentVersion))") }

        let devices = try r.list("devices").map { d -> DeckDevice in
            try d.only(["id", "name", "model", "orientation", "brightness", "color", "profile", "keyPx", "stripPx", "slotScheme", "modeByte"])
            let o = try d.string("orientation")
            guard let orientation = Orientation(rawValue: o) else {
                throw Problem("\(d.at).orientation: \(o) is not one of \(Orientation.allCases.map(\.rawValue).joined(separator: ", "))")
            }
            return DeckDevice(id: try d.string("id"), name: try d.optionalString("name") ?? "N1", model: try d.optionalString("model") ?? "n1",
                              orientation: orientation, brightness: try d.optionalInt("brightness") ?? 60,
                              color: try d.optionalString("color") ?? "black", profile: try d.string("profile"),
                              keyPx: try d.optionalInt("keyPx"), stripPx: try d.optionalInt("stripPx"),
                              slotScheme: try d.optionalString("slotScheme"), modeByte: try d.optionalInt("modeByte"))
        }
        let profiles = try r.list("profiles").map { p -> DeckProfile in
            try p.only(["name", "keyTheme", "pages"])
            let pages = try p.list("pages").map { g -> DeckPage in
                try g.only(["keys", "round", "strip", "knob"])
                // keys may be written as rows of keys or as one flat list.
                let raw = try g.array("keys")
                let flat: [Any] = raw.allSatisfy({ $0 is [Any] }) ? raw.flatMap { $0 as! [Any] } : raw
                let keys = try flat.enumerated().map { i, v in try spec(v, at: "\(g.at).keys, key \(i + 1)") }
                let round = try g.array("round").enumerated().map { i, v in try spec(v, at: "\(g.at).round, button \(i + 1)") }
                let strip = try g.array("strip").enumerated().map { i, v in try action(v, at: "\(g.at).strip, region \(i + 1)") }
                let knob = try g.value("knob").map { try action($0, at: "\(g.at).knob") } ?? .effort
                return DeckPage(keys: keys, round: round, strip: strip, knob: knob)
            }
            return DeckProfile(name: try p.string("name"), keyTheme: try p.optionalString("keyTheme") ?? "light", pages: pages)
        }

        var settings: [String: SettingValue] = [:]
        var shortcuts: [String: String] = [:]
        var colors: [String: String] = [:]
        var rules: [AppRule] = []
        var states: [String: String] = [:]
        if let s = try r.object("settings") {
            try s.only(SettingSpec.groups + ["shortcuts", "projects", "apps", "statusColors"])
            for g in SettingSpec.groups {
                guard let group = try s.object(g) else { continue }
                let specs = SettingSpec.all.filter { $0.group == g }
                try group.only(specs.map(\.key))
                for spec in specs {
                    guard let v = try group.value(spec.key) else { continue }
                    let at = "\(group.at).\(spec.key)"
                    switch spec.kind {
                    case .bool:
                        guard let b = v as? Bool, isBool(v) else { throw Problem("\(at) must be true or false") }
                        settings[spec.configKey] = .bool(b)
                    case .choice:
                        guard let t = v as? String else { throw Problem("\(at) must be text") }
                        settings[spec.configKey] = .text(t)
                    case .number:
                        guard let n = v as? NSNumber, !isBool(v) else { throw Problem("\(at) must be a number") }
                        settings[spec.configKey] = .number(n.doubleValue)
                    }
                }
            }
            if let sc = try s.object("shortcuts") {
                for (name, v) in sc.dict {
                    guard let t = v as? String else { throw Problem("\(sc.at).\(name) must be text in SendKeys form") }
                    shortcuts[name] = t
                }
            }
            if s.dict["apps"] != nil {
                for a in try s.list("apps") {
                    try a.only(["app", "name", "profile"])
                    rules.append(AppRule(app: try a.string("app"), name: try a.optionalString("name") ?? "", profile: try a.string("profile")))
                }
            }
            if let sc = try s.object("statusColors") {
                for (name, v) in sc.dict {
                    guard let t = v as? String else { throw Problem("\(sc.at).\(name) must be a colour such as #3b82f6") }
                    states[name] = t
                }
            }
            if let pc = try s.object("projects") {
                for (name, v) in pc.dict {
                    guard let t = v as? String else { throw Problem("\(pc.at).\(name) must be a colour such as #38bdf8") }
                    colors[name] = t
                }
            }
        }
        // An older file is read as it is and saved as the current version.
        var doc = DeckDocument(devices: devices, profiles: profiles, settings: settings, shortcuts: shortcuts)
        doc.projectColors = colors
        doc.appRules = rules
        doc.statusColors = states
        return doc
    }

    static func isBool(_ v: Any) -> Bool {
        guard let n = v as? NSNumber else { return false }
        return CFGetTypeID(n) == CFBooleanGetTypeID()
    }

    static func action(_ v: Any, at: String) throws -> Action {
        if v is NSNull { return .blank }
        guard let s = v as? String, let a = Action(rawValue: s), a != .custom else {
            throw Problem("\(at): unknown action \(v); use one of \(Action.allCases.filter { $0 != .custom }.map(\.rawValue).joined(separator: ", "))")
        }
        return a
    }

    /// A key: an action name, or an object with an action (and keys), or a general action's
    /// fields; either may carry a hold action.
    static func spec(_ v: Any, at: String) throws -> KeySpec {
        guard let o = v as? [String: Any] else { return KeySpec(try action(v, at: at)) }
        if let extra = o.keys.sorted().first(where: { !(["action", "keys", "hold", "face"] + Command.keys).contains($0) }) {
            throw Problem("\(at): unknown key \(extra)")
        }
        guard o["keys"] == nil || o["keys"] is String else { throw Problem("\(at): keys must be text in SendKeys form") }
        var hold: Command?
        if let h = o["hold"] {
            guard let ho = h as? [String: Any], let c = try Command.parse(ho, at: "\(at), hold") else {
                throw Problem("\(at): hold must be an action such as {\"text\": \"/compact\", \"enter\": true}")
            }
            hold = c
        }
        let face = try o["face"].map { try KeyFace.parse($0, at: at) }
        var spec: KeySpec
        if o["action"] == nil, let command = try Command.parse(o, at: at) { spec = KeySpec(command, hold: hold) }
        else { spec = KeySpec(try action(o["action"] ?? NSNull(), at: at), keys: o["keys"] as? String, hold: hold) }
        spec.face = face
        return spec
    }

    /// Walks the parsed JSON, keeping track of where it is for messages.
    struct Reader {
        let dict: [String: Any]
        let at: String

        init(_ v: Any, at: String) throws {
            guard let d = v as? [String: Any] else { throw Problem("\(at) must be an object") }
            dict = d; self.at = at
        }

        func only(_ keys: [String]) throws {
            if let extra = dict.keys.sorted().first(where: { !keys.contains($0) }) {
                throw Problem("\(at): unknown key \(extra); expected \(keys.joined(separator: ", "))")
            }
        }
        func value(_ k: String) throws -> Any? { dict[k] }
        func string(_ k: String) throws -> String {
            guard let s = dict[k] as? String else { throw Problem("\(at).\(k) is missing or not text") }
            return s
        }
        func optionalString(_ k: String) throws -> String? {
            guard let v = dict[k] else { return nil }
            guard let s = v as? String else { throw Problem("\(at).\(k) must be text") }
            return s
        }
        func int(_ k: String) throws -> Int {
            guard let v = try optionalInt(k) else { throw Problem("\(at).\(k) is missing") }
            return v
        }
        func optionalInt(_ k: String) throws -> Int? {
            guard let v = dict[k] else { return nil }
            guard let n = v as? NSNumber, !DeckDocument.isBool(v), n.doubleValue == n.doubleValue.rounded() else {
                throw Problem("\(at).\(k) must be a whole number")
            }
            return n.intValue
        }
        func array(_ k: String) throws -> [Any] {
            guard let a = dict[k] as? [Any] else { throw Problem("\(at).\(k) is missing or not a list") }
            return a
        }
        func list(_ k: String) throws -> [Reader] {
            try array(k).enumerated().map { try Reader($1, at: "\(at).\(k)[\($0 + 1)]") }
        }
        func object(_ k: String) throws -> Reader? {
            guard let v = dict[k] else { return nil }
            return try Reader(v, at: at == "deck.json" ? k : "\(at).\(k)")
        }
    }
}
