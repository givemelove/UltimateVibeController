// The deck's core: what each key shows. It knows nothing about USB or windows, so tests
// can drive it directly. Later tickets add the session list and what presses do.
import Foundation

public final class DeckController {
    public private(set) var keyMap: KeyMap
    public var faces: Faces
    public let profile: DeviceProfile
    /// Animation step for working dots and blinking picks, advanced by the app's clock.
    public var tick = 0

    public init(keyMap: KeyMap, config: DeckConfig, profile: DeviceProfile = .n1) {
        self.keyMap = keyMap
        self.profile = profile
        faces = Faces(dark: config.string("keyTheme") == "dark")
    }

    public func setKeyMap(_ map: KeyMap) { keyMap = map }

    public func apply(config: DeckConfig) { faces = Faces(dark: config.string("keyTheme") == "dark") }

    /// The SVG for one physical key.
    public func face(forKey index: Int) -> String {
        let px = profile.keyPx
        switch keyMap.keys[index].action {
        case .slot: return faces.slot(nil, tick: tick, now: Date(), size: px)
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
        case .page: return faces.page(0, pages: 1, overflow: 0, perPage: max(1, keyMap.slotsPerPage), size: px)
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
}
