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

    public init(keyMap: KeyMap, config: DeckConfig, store: SessionStore, profile: DeviceProfile = .n1,
                now: @escaping () -> Date = Date.init) {
        self.keyMap = keyMap
        self.profile = profile
        self.store = store
        self.now = now
        faces = Faces(dark: config.string("keyTheme") == "dark")
    }

    public func setKeyMap(_ map: KeyMap) { keyMap = map }

    public func apply(config: DeckConfig) { faces = Faces(dark: config.string("keyTheme") == "dark") }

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
        switch k.action {
        case .slot:
            let i = k.slot.map { $0 + page * perPage }
            let info = session(onKey: k).map {
                SlotInfo(state: $0.state, title: $0.title, project: $0.project, since: Date(millis: $0.since), index: i)
            }
            return faces.slot(info, tick: tick, now: now(), size: px)
        case .new: return faces.command("new", label: "New", size: px)
        case .approve: return faces.command("approve", label: "Approve", size: px)
        case .reject: return faces.command("reject", label: "Reject", size: px)
        case .archive: return faces.command("archive", label: "Archive", size: px)
        case .compact: return faces.command("compact", label: "Compact", size: px)
        case .voice: return faces.command("voice", label: "Voice", size: px)
        case .stop: return faces.command("stop", label: "Stop", size: px)
        case .model: return faces.model("", pending: false, size: px)
        case .effort: return faces.effort("high", pending: false, tick: tick, size: px)
        case .next: return faces.command("next", label: "All clear", size: px)
        case .page: return faces.page(page, pages: pageCount, overflow: store.overflow, perPage: perPage, size: px)
        case .project: return faces.project("", index: 0, total: 0, needsHere: 0, needsElsewhere: 0, size: px)
        case .blank: return faces.blank(size: px)
        }
    }

    /// The SVG for one of the small screens on the top strip.
    public func face(forStrip i: Int) -> String {
        let px = profile.stripPx
        guard i < keyMap.strip.count else { return faces.blank(size: px) }
        switch keyMap.strip[i] {
        case .effort: return faces.strip("effort", level: "high", size: px)
        case .voice: return faces.strip("voice", listening: false, tick: tick, size: px)
        case .stop: return faces.strip("stop", size: px)
        case .blank: return faces.blank(size: px)
        default: return faces.strip(keyMap.strip[i].rawValue, size: px)
        }
    }

    // MARK: presses

    func ok(_ i: Int) { flash[i] = (true, now().addingTimeInterval(0.35)) }
    func alert(_ i: Int) { flash[i] = (false, now().addingTimeInterval(0.5)) }

    /// A grid key was released after being held for heldMs. Returns what the app should do.
    public func press(key index: Int, heldMs: Double) -> [DeckAction] {
        let k = keyMap.keys[index]
        let long = heldMs > Self.holdMs
        var out: [DeckAction] = []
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
        default:
            break
        }
        return out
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
