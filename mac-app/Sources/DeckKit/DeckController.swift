// The deck's core, ported from src/main.js: what each key shows and what a press does.
// It knows nothing about USB, windows or the clock, so tests drive it directly: presses
// go in, faces and actions come out.
import Foundation

/// Something the deck asks the app to do on the Mac.
public enum DeckAction: Equatable {
    /// Open a claude:// link and bring Claude forward.
    case open(String)
    /// Bring Claude forward and press keys, in SendKeys form.
    case keys(String)
    /// Bring Claude forward and type text, then Enter if asked.
    case type(String, enter: Bool)
    /// Wait before the next action (seconds).
    case pause(Double)
    /// Press keys in whatever app is in front.
    case frontKeys(String)
    /// Type text in whatever app is in front, then Enter if asked.
    case frontType(String, enter: Bool)
    /// Open an app, a URL or a folder.
    case openItem(String)
    /// Run a shortcut from the Shortcuts app.
    case runShortcut(String)
    /// Run a script file; flash the key red if it fails.
    case runScript(String, key: Int?)
    /// Switch to the next profile, or back to Claude Code.
    case switchProfile(next: Bool)
    /// Move through the profiles: +1 or -1.
    case stepProfile(Int)
    /// Move through the profile's pages: +1 or -1, or 0 for the first.
    case switchPage(Int)
    /// Change the Mac's volume by steps, or 0 to mute and unmute.
    case volume(Int)
    /// Change the pad's brightness by steps.
    case brightness(Int)
}

public final class DeckController {
    public static let holdMs: Double = 700

    public private(set) var keyMap: KeyMap
    public var faces: Faces
    public let profile: DeviceProfile
    public let store: SessionStore
    /// Animation step for working dots and blinking picks, advanced by the app's clock.
    public var tick = 0
    public private(set) var page = 0
    private var flash: [Int: (ok: Bool, until: Date)] = [:]
    private let now: () -> Date
    private var shortcuts = DeckController.macShortcuts
    /// The model just asked for, shown until the session's record catches up (8 s at most).
    private var modelPick: String?
    private var modelPickAt = Date.distantPast
    /// The session Needs you opened last, so the next press moves on.
    private var lastNeedsKey: String?
    /// Is dictation running? Claude does not say, so the deck keeps track.
    public private(set) var listening = false
    /// An effort level picked with the knob and not sent yet.
    public private(set) var effortPick: String?
    private var effortPickAt = Date.distantPast
    private var voice = (tapSends: true, sendMs: 1000.0, holdSendMs: 2500.0)
    private var effortApplyMs = 2000.0

    /// Claude's Mac shortcuts, from the Mac app's own code. Claude swallows the first Cmd+Enter
    /// when you have not typed since the card appeared, so approve presses twice, 450 ms apart.
    /// config.json "shortcuts" overrides any of them; a key's own "keys" in the layout wins.
    public static let macShortcuts: [String: String] = [
        "approve": "#{ENTER}{WAIT 450}#{ENTER}", "reject": "#.", "stop": "{ESC}", "clear": "#a{BACKSPACE}",
        "dictate": "#d", "archive": "#%a",
    ]

    public func shortcut(_ name: String) -> String { shortcuts[name] ?? "" }

    public init(keyMap: KeyMap, config: DeckConfig, store: SessionStore, profile: DeviceProfile = .n1,
                now: @escaping () -> Date = Date.init) {
        self.keyMap = keyMap
        self.profile = profile
        self.store = store
        self.now = now
        faces = Faces(dark: config.string("keyTheme") == "dark")
        apply(config: config)
    }

    public func setKeyMap(_ map: KeyMap) { keyMap = map }

    /// The colour band for a project's slots, or nil when bands are off.
    public var projectBand: (String) -> String? = { _ in nil }

    /// The active profile's name, shown on Profile keys.
    public var profileName = ""
    /// The profile's page on the pad and how many it has, shown on Next page keys.
    public var profilePage = (index: 0, count: 1)
    /// The Mac's output volume in percent, when the app has read it.
    public var volumeLevel: Int?
    /// The pad's brightness in percent.
    public private(set) var brightness = 60

    /// Where custom faces' image files are.
    public var imagesDir = DeckPaths.deckDir.appendingPathComponent("images")

    public func apply(config: DeckConfig) {
        faces = Faces(dark: config.string("keyTheme") == "dark")
        brightness = config.brightness
        shortcuts = Self.macShortcuts.merging(config.raw["shortcuts"] as? [String: String] ?? [:]) { $1 }
        func num(_ k: String) -> Double? { (config.raw[k] as? NSNumber).map(\.doubleValue) }
        let sendMs = num("voiceSendMs") ?? 1000
        // "voiceTapSends": false makes a tap only stop dictation, leaving the text to review.
        voice = ((config.raw["voiceTapSends"] as? Bool) != false, sendMs, num("voiceHoldSendMs") ?? sendMs + 1500)
        effortApplyMs = num("effortApplyMs") ?? 2000
    }

    // MARK: pages

    var perPage: Int { max(1, keyMap.slotsPerPage) }

    /// One page per slotsPerPage sessions on the board (slots are packed), at least one.
    public var pageCount: Int {
        let filled = store.slots.filter { $0 != nil }.count
        return max(1, Int((Double(filled) / Double(perPage)).rounded(.up)))
    }

    /// Sessions left: step back to the last page.
    func clampPage() { if page >= pageCount { page = pageCount - 1 } }

    func session(onKey k: KeyMap.Key) -> Session? {
        guard let s = k.slot else { return nil }
        return store.slot(s + page * perPage)
    }

    // MARK: faces

    /// The SVG for one physical key.
    public func face(forKey index: Int) -> String {
        clampPage()
        let k = keyMap.keys[index]
        var svg = baseFace(k)
        if let f = flash[index] {
            if f.until > now() { svg = Faces.flash(svg, ok: f.ok) } else { flash[index] = nil }
        }
        return svg
    }

    func baseFace(_ k: KeyMap.Key) -> String {
        let px = profile.keyPx
        // A key's own face, except on session slots, which always show their session.
        if let f = k.face, k.action != .slot { return faces.custom(f, images: imagesDir, size: px) }
        switch k.action {
        case .slot:
            let i = k.slot.map { $0 + page * perPage }
            let info = session(onKey: k).map {
                SlotInfo(state: $0.state, title: $0.title, project: $0.project, since: Date(millis: $0.since), index: i,
                         pinned: store.pinned[$0.key] != nil, band: projectBand($0.project))
            }
            return faces.slot(info, tick: tick, now: now(), size: px)
        case .new: return faces.command("new", label: "New", size: px)
        case .approve: return faces.command("approve", label: "Approve", size: px)
        case .reject: return faces.command("reject", label: "Reject", size: px)
        case .archive: return faces.command("archive", label: "Archive", size: px)
        case .compact: return faces.command("compact", label: "Compact", size: px)
        case .voice: return faces.command("voice", label: "Voice", size: px)
        case .stop: return faces.command("stop", label: "Stop", size: px)
        case .model:
            let shown = shownModel()
            return faces.model(shown, pending: modelPick != nil, size: px)
        case .effort: return faces.effort(effortPick ?? currentEffort, pending: effortPick != nil, tick: tick, size: px)
        case .next:
            let list = store.needsMe()
            guard !list.isEmpty else { return faces.command("next", label: "All clear", size: px) }
            let err = list.contains { $0.state == .error }
            return faces.command("next", label: "Needs you", accent: Faces.colors[err ? "error" : "input"], badge: String(list.count), size: px)
        case .page: return faces.page(page, pages: pageCount, overflow: store.overflow, perPage: perPage, size: px)
        case .project:
            let name = store.projectName
            let i = name.isEmpty ? -1 : (store.projects.firstIndex { $0.name.lowercased() == name.lowercased() } ?? -1)
            let title = i >= 0 && !store.projects[i].title.isEmpty ? store.projects[i].title : name
            return faces.project(title, index: max(0, i), total: store.projects.count,
                                 needsHere: store.needsMe().count, needsElsewhere: store.needsMe(inProject: false).count,
                                 tint: name.isEmpty ? nil : projectBand(name), size: px)
        case .blank: return faces.blank(size: px)
        case .custom: return faces.command(k.command?.kind.rawValue ?? "", label: k.command?.label ?? "", size: px)
        case .profile: return faces.command("profile", label: profileName, size: px)
        case .nextPage: return faces.command("page", label: "Page \(profilePage.index + 1)/\(profilePage.count)", size: px)
        case .volume, .brightness, .knob, .board: return faces.blank(size: px)
        }
    }

    /// The SVG for one of the small screens on the top strip.
    public func face(forStrip i: Int) -> String {
        let px = profile.stripPx
        guard i < keyMap.strip.count else { return faces.blank(size: px) }
        switch keyMap.strip[i] {
        case .effort: return faces.strip("effort", level: effortPick ?? currentEffort, pending: effortPick != nil, size: px)
        case .voice: return faces.strip("voice", listening: listening, tick: tick, size: px)
        case .stop: return faces.strip("stop", size: px)
        case .board:
            let list = store.slots.compactMap { $0 }.compactMap { store.all[$0] }
            return faces.board(working: list.filter { $0.state == .working }.count,
                               waiting: list.filter { $0.state == .input || $0.state == .error }.count,
                               done: list.filter { $0.state == .done }.count, size: px)
        case .knob:
            switch keyMap.knob {
            case .volume: return faces.knob("VOLUME", volumeLevel.map { "\($0)%" } ?? "–", size: px)
            case .brightness: return faces.knob("LIGHT", "\(brightness)%", size: px)
            case .nextPage: return faces.knob("PAGE", "\(profilePage.index + 1)/\(profilePage.count)", size: px)
            case .profile: return faces.knob("PROFILE", profileName, size: px)
            default: return faces.strip("effort", level: effortPick ?? currentEffort, pending: effortPick != nil, size: px)
            }
        case .blank: return faces.blank(size: px)
        default: return faces.strip(keyMap.strip[i].rawValue, size: px)
        }
    }

    /// The open session's model, from its own record. A pick made on the deck wins briefly,
    /// so the key reacts the moment you press it.
    public var sessionModel: String { store.focused?.model ?? "" }

    func shownModel() -> String {
        if let pick = modelPick {
            if Faces.modelFamily(sessionModel) == pick || now().timeIntervalSince(modelPickAt) > 8 { modelPick = nil } else { return pick }
        }
        return sessionModel
    }

    // MARK: presses

    func ok(_ i: Int) { flash[i] = (true, now().addingTimeInterval(0.35)) }
    func alert(_ i: Int) { flash[i] = (false, now().addingTimeInterval(0.5)) }
    /// Something a key started failed later (a script): flash it red.
    public func failed(key i: Int) { alert(i) }

    /// A grid key was released after being held for heldMs. Returns what the app should do.
    public func press(key index: Int, heldMs: Double) -> [DeckAction] {
        let k = keyMap.keys[index]
        let long = heldMs > Self.holdMs
        var out: [DeckAction] = []
        // A hold action set on the key wins over the action's own hold.
        if long, let hold = k.hold { ok(index); return hold.actions(key: index) }
        switch k.action {
        case .slot:
            let s = session(onKey: k)
            if long, let s { store.hide(s.key); ok(index); break }
            out += jump(s, index)
        case .new:
            let folder = store.projectFolder
            out.append(.open(folder.isEmpty ? "claude://code/new" : "claude://code/new?folder=\(Self.encode(folder))"))
            ok(index)
        case .page:
            page = (page + 1) % pageCount
        case .approve:
            out.append(.keys(k.keys ?? shortcut("approve"))); ok(index)
        case .reject, .stop, .voice, .effort:
            out += control(k.action, keys: k.keys, long: long, flashIndex: index)
        case .archive:
            out.append(.keys(k.keys ?? shortcut("archive"))); ok(index)
        case .compact:
            out.append(.type(long ? "/code-review" : "/compact", enter: true)); ok(index)
        case .model:
            let cur = Faces.models.firstIndex(of: Faces.modelFamily(shownModel())) ?? -1
            let next = long ? "opus" : Faces.models[(cur + 1) % Faces.models.count]
            modelPick = next
            modelPickAt = now()
            out.append(.type("/model \(next)", enter: true)); ok(index)
        case .next:
            // Each press goes to the next waiting session after the one it opened last,
            // longest wait first, wrapping round.
            let list = store.needsMe()
            guard !list.isEmpty else { ok(index); break }
            let at = list.firstIndex { $0.key == lastNeedsKey } ?? -1
            let s = list[(at + 1) % list.count]
            lastNeedsKey = s.key
            out += jump(s, index)
        case .project:
            if long { store.clearProject() } else { store.cycleProject() }
            page = 0
        case .custom:
            if let c = k.command { out += c.actions(key: index); ok(index) }
        case .profile:
            out.append(.switchProfile(next: !long)); ok(index)
        case .nextPage:
            out.append(.switchPage(long ? 0 : 1)); ok(index)
        default:
            break
        }
        return out
    }

    /// A round button was released after being held for heldMs.
    public func press(round index: Int, heldMs: Double) -> [DeckAction] {
        guard index < keyMap.round.count else { return [] }
        let spec = keyMap.round[index]
        let long = heldMs > Self.holdMs
        if long, let hold = spec.hold { return hold.actions(key: nil) }
        if spec.action == .custom { return spec.command?.actions(key: nil) ?? [] }
        return control(spec.action, keys: spec.keys, long: long, flashIndex: nil)
    }

    /// Keys that can sit on the grid or on a round button.
    func control(_ action: Action, keys: String?, long: Bool, flashIndex i: Int?) -> [DeckAction] {
        let done = { if let i { self.ok(i) } }
        switch action {
        case .reject, .stop:
            // While dictating, both cancel dictation instead (Esc cancels it in Claude).
            if listening { listening = false; done(); return [.keys("{ESC}")] }
            done()
            if action == .stop { return [.keys(keys ?? shortcut("stop"))] }
            return [.keys(long ? shortcut("clear") : keys ?? shortcut("reject"))]
        case .voice:
            // Press once to start talking. Press again to send, or hold to send with more time
            // for a long prompt's text to land.
            done()
            let dictate = keys ?? shortcut("dictate")
            if !listening { listening = true; return [.keys(dictate)] }
            listening = false
            guard long || voice.tapSends else { return [.keys(dictate)] }
            let wait = long ? voice.holdSendMs : voice.sendMs
            // Wait for the transcript to land, then bring Claude forward and press Enter.
            return [.keys(dictate), .pause(wait / 1000), .keys("{ENTER}")]
        case .effort:
            if effortPick != nil { return applyEffort(i) }
            done()
            return []
        default:
            return []
        }
    }

    // MARK: the knob

    /// The level the open session is at. The Claude app's record keeps the effort the session
    /// started with and does not follow /effort, so a level the deck sent is remembered per
    /// session until the record itself changes.
    public var currentEffort: String {
        guard let f = store.focused else { return "high" }
        if let sent = sentEffort[f.id], sent.recordEffort == f.effort { return sent.level }
        return f.effort.isEmpty ? "high" : f.effort
    }
    private var sentEffort: [String: (level: String, recordEffort: String)] = [:]

    /// One detent of the knob: pick the next effort level, sent after a pause.
    @discardableResult
    public func turn(_ delta: Int) -> [DeckAction] {
        switch keyMap.knob {
        case .volume: return [.volume(delta.signum())]
        case .brightness: return [.brightness(delta.signum())]
        case .nextPage: return [.switchPage(delta.signum())]
        case .profile: return [.stepProfile(delta.signum())]
        default: break
        }
        let cur = Faces.efforts.firstIndex(of: effortPick ?? currentEffort) ?? 2
        let next = max(0, min(Faces.efforts.count - 1, cur + delta.signum()))
        effortPick = Faces.efforts[next] == currentEffort ? nil : Faces.efforts[next]
        effortPickAt = now()
        return []
    }

    /// Knob pressed: send the pick now.
    public func pressKnob() -> [DeckAction] {
        switch keyMap.knob {
        case .volume: return [.volume(0)]
        case .brightness: return []
        case .nextPage: return [.switchPage(0)]
        case .profile: return [.switchProfile(next: false)]
        default: return effortPick == nil ? [] : applyEffort(nil)
        }
    }

    func applyEffort(_ i: Int?) -> [DeckAction] {
        let level = effortPick ?? currentEffort
        effortPick = nil
        if let f = store.focused { sentEffort[f.id] = (level, f.effort) }
        if let i { ok(i) }
        return [.type("/effort \(level)", enter: true)]
    }

    /// Called on the app's clock: sends a knob pick after effortApplyMs, drops it after 15 s.
    public func due() -> [DeckAction] {
        guard effortPick != nil else { return [] }
        let age = now().timeIntervalSince(effortPickAt) * 1000
        if effortApplyMs > 0 && age >= effortApplyMs { return applyEffort(nil) }
        if age > 15_000 { effortPick = nil }
        return []
    }

    /// Open a session in the Claude app, from somewhere other than a key (the menu bar).
    public func open(_ s: Session) -> [DeckAction] {
        if s.hostId.isEmpty, !s.cliSessionId.isEmpty { return [.open("claude://resume?session=\(Self.encode(s.cliSessionId))")] }
        guard !s.hostId.isEmpty else { return [] }
        return [.open("claude://code/continue?session=\(Self.encode(s.hostId))")]
    }

    /// Open a session in the Claude app.
    func jump(_ s: Session?, _ i: Int) -> [DeckAction] {
        // A terminal session the app has not seen yet: the resume link imports it into the app.
        if let s, s.hostId.isEmpty, !s.cliSessionId.isEmpty {
            ok(i)
            return [.open("claude://resume?session=\(Self.encode(s.cliSessionId))")]
        }
        guard let s, !s.hostId.isEmpty else { alert(i); return [] }
        ok(i)
        return [.open("claude://code/continue?session=\(Self.encode(s.hostId))")]
    }

    /// encodeURIComponent.
    static func encode(_ s: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }
}
