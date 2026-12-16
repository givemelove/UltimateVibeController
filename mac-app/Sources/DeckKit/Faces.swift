// Key faces as SVG, ported from src/render.js so the pad looks the same as with the Node deck.
// macOS draws SVG natively (FaceRasterizer.swift). Tests compare these strings with the
// Node module's output, so keep the markup and number formatting identical.
import Foundation

public enum SessionState: String, Codable, CaseIterable {
    case idle, working, done, input, error, seen
}

/// What a slot key shows. `since` is when the session entered its current state.
public struct SlotInfo: Equatable {
    public var state: SessionState
    public var title: String
    public var project: String
    public var since: Date
    /// The slot's number on the board (0-based), shown in the corner.
    public var index: Int?
    /// The session is pinned to this slot.
    public var pinned = false
    /// The project's colour, drawn as a band along the bottom edge.
    public var band: String?
    public init(state: SessionState, title: String, project: String, since: Date, index: Int? = nil, pinned: Bool = false, band: String? = nil) {
        self.state = state; self.title = title; self.project = project; self.since = since; self.index = index
        self.pinned = pinned; self.band = band
    }
}

public struct Faces {
    /// config.json "keyTheme": "dark" draws the action, Page and Project keys on black.
    public var dark: Bool
    public init(dark: Bool) { self.dark = dark }

    static let U = 144
    public static let fontFamily = "Helvetica Neue"

    public static let defaultColors: [String: String] = [
        "idle": "#c7c9d1", "working": "#3b82f6", "done": "#22c55e", "input": "#f5b014",
        "error": "#ef4444", "seen": "#8b8f99", "empty": "#2a2c31",
    ]
    /// The status colours in use: the defaults with the ones you chose on top.
    nonisolated(unsafe) public private(set) static var colors = defaultColors
    public static func setStatusColors(_ overrides: [String: String]) { colors = defaultColors.merging(overrides) { $1 } }
    public static func color(_ s: SessionState) -> String { colors[s.rawValue]! }
    static let labels: [SessionState: String] = [
        .idle: "idle", .working: "working", .done: "done", .input: "needs you", .error: "error", .seen: "seen",
    ]

    /// 24x24 stroke icons.
    public static let icons: [String: String] = [
        // General actions (v0.3), until a key has its own face.
        "shortcut": ##"<path d="M9 6a3 3 0 1 0-3 3h12a3 3 0 1 0-3-3v12a3 3 0 1 0 3-3H6a3 3 0 1 0 3 3z"/>"##,
        "text": ##"<path d="M5 6V4.5h14V6M12 4.5v15M9 19.5h6"/>"##,
        "open": ##"<path d="M14 4h6v6M20 4l-9 9"/><path d="M18 14v5a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1h5"/>"##,
        "shortcuts": ##"<path d="M12 3l9 4.5-9 4.5-9-4.5z"/><path d="M3 12l9 4.5 9-4.5M3 16.5 12 21l9-4.5"/>"##,
        "script": ##"<path d="M8.5 7 3.5 12l5 5M15.5 7l5 5-5 5M13.5 4.5l-3 15"/>"##,
        "profile": ##"<rect x="3.5" y="4" width="17" height="13" rx="2"/><path d="M8 20.5h8M12 17v3.5"/><path d="M8 9h8M8 12.5h5"/>"##,
        "sequence": ##"<path d="M9 6h11M9 12h11M9 18h11"/><circle cx="4.5" cy="6" r="1.3"/><circle cx="4.5" cy="12" r="1.3"/><circle cx="4.5" cy="18" r="1.3"/>"##,
        "new": ##"<path d="M13 2 4.5 13.5H11l-1 8.5 8.5-11.5H12z" stroke-linejoin="round" fill="#f5b014"/>"##,
        "approve": ##"<circle cx="12" cy="12" r="9"/><path d="M8 12.4l2.8 2.8L16.2 9.8"/>"##,
        "reject": ##"<circle cx="12" cy="12" r="9"/><path d="M9.2 9.2l5.6 5.6M14.8 9.2l-5.6 5.6"/>"##,
        "archive": ##"<rect x="3" y="4" width="18" height="4.5" rx="1"/><path d="M5 8.5v10a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-10"/><path d="M10 12.5h4"/>"##,
        "voice": ##"<rect x="9" y="2.5" width="6" height="11.5" rx="3"/><path d="M5.5 11a6.5 6.5 0 0 0 13 0"/><path d="M12 17.5V21.5"/>"##,
        "next": ##"<path d="M6 16.5V11a6 6 0 0 1 12 0v5.5l1.6 2H4.4z" stroke-linejoin="round"/><path d="M10 20.8a2 2 0 0 0 4 0"/>"##,
        "compact": ##"<path d="M12 3v6M9 6.5 12 9.5l3-3"/><path d="M12 21v-6M9 17.5l3-3 3 3"/><path d="M4.5 12h15"/>"##,
        "page": ##"<rect x="3.5" y="7.5" width="12" height="12" rx="2"/><path d="M8.5 4.5h10a2 2 0 0 1 2 2v10"/>"##,
        "stop": ##"<circle cx="12" cy="12" r="9"/><rect x="8.6" y="8.6" width="6.8" height="6.8" rx="1.2" fill="currentColor"/>"##,
        "effort": ##"<path d="M4 16.5a8 8 0 1 1 16 0"/><path d="M12 16.5l4.2-5.2"/><circle cx="12" cy="16.5" r="1.4" fill="currentColor"/>"##,
        "slot": ##"<rect x="3.5" y="3.5" width="17" height="17" rx="4"/><circle cx="12" cy="12" r="3" fill="currentColor"/>"##,
        "folder": ##"<path d="M3 7.5a2 2 0 0 1 2-2h4.2l2 2.2H19a2 2 0 0 1 2 2V17a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z" stroke-linejoin="round"/>"##,
        "remote": ##"<rect x="2.5" y="4" width="19" height="12.5" rx="2"/><path d="M8.5 20.5h7M12 16.5v4"/>"##,
        "model": ##"<path d="M12 3 3.5 7.6v8.8L12 21l8.5-4.6V7.6z" stroke-linejoin="round"/><path d="M3.5 7.6 12 12.2l8.5-4.6M12 12.2V21"/>"##,
    ]

    public static let efforts = ["low", "medium", "high", "xhigh", "max"]
    public static let models = ["opus", "sonnet", "haiku", "fable"]
    static let modelTint = ["opus": "#a78bfa", "sonnet": "#38bdf8", "haiku": "#34d399", "fable": "#fb923c"]

    // MARK: helpers

    /// Formats a number the way JavaScript's template strings do.
    static func n(_ v: Double) -> String {
        if v == v.rounded(), abs(v) < 1e15 { return String(Int(v)) }
        return "\(v)"
    }
    static func n(_ v: Int) -> String { String(v) }

    static func esc(_ s: String) -> String {
        var out = ""
        for c in s {
            switch c {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&apos;"
            default: out.append(c)
            }
        }
        return out
    }

    /// JavaScript's String.slice(0, n), counted in UTF-16 units.
    static func jsPrefix(_ s: String, _ count: Int) -> String {
        let u = Array(s.utf16)
        return u.count <= count ? s : String(decoding: u[0..<count], as: UTF16.self)
    }

    static func wrap(_ text: String, maxChars: Int, maxLines: Int) -> [String] {
        let words = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var lines: [String] = []
        var cur = ""
        for word in words {
            var w = word
            while w.utf16.count > maxChars { // hard-split long words
                if !cur.isEmpty { lines.append(cur); cur = "" }
                lines.append(jsPrefix(w, maxChars))
                w = String(decoding: Array(w.utf16)[maxChars...], as: UTF16.self)
            }
            let next = cur.isEmpty ? w : "\(cur) \(w)"
            if next.utf16.count > maxChars { lines.append(cur); cur = w } else { cur = next }
        }
        if !cur.isEmpty { lines.append(cur) }
        if lines.count > maxLines {
            var kept = Array(lines[0..<maxLines])
            var last = kept[maxLines - 1]
            if last.utf16.count > maxChars - 1 { last = jsPrefix(last, maxChars - 1) }
            while let ch = last.last, " .,;:-".contains(ch) || ch.isWhitespace { last.removeLast() }
            kept[maxLines - 1] = last + "…"
            return kept
        }
        return lines
    }

    static func ago(_ seconds: Double) -> String {
        let s = max(0, (seconds).rounded(.toNearestOrAwayFromZero))
        if s < 60 { return "now" }
        let m = (s / 60).rounded(.toNearestOrAwayFromZero)
        if m < 60 { return "\(Int(m))m" }
        let h = (m / 60).rounded(.toNearestOrAwayFromZero)
        return h < 48 ? "\(Int(h))h" : "\(Int((h / 24).rounded(.toNearestOrAwayFromZero)))d"
    }

    public static func frame(_ inner: String, bg: String = "#0d0e10", size: Int) -> String {
        "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(size)\" height=\"\(size)\" viewBox=\"0 0 \(U) \(U)\" font-family=\"\(fontFamily)\">" +
            "<rect width=\"\(U)\" height=\"\(U)\" fill=\"\(bg)\"/>\(inner)</svg>"
    }

    static func icon(_ name: String, _ x: Int, _ y: Int, _ size: Int, _ color: String, _ strokeW: Double = 1.9) -> String {
        let k = Double(size) / 24
        return "<g transform=\"translate(\(x) \(y)) scale(\(n(k)))\" fill=\"none\" stroke=\"\(color)\" color=\"\(color)\" stroke-width=\"\(n(strokeW))\" stroke-linecap=\"round\" stroke-linejoin=\"round\">\(icons[name] ?? "")</g>"
    }

    var iconColors: [String: String] {
        dark ? ["new": "#fbbf24", "approve": "#22c55e", "reject": "#ef4444", "archive": "#38bdf8"]
            : ["new": "#a16207", "approve": "#16a34a", "reject": "#dc2626", "archive": "#0284c7"]
    }

    public static func modelFamily(_ id: String) -> String {
        let s = id.lowercased()
        return models.first { s.contains($0) } ?? ""
    }

    /// "claude-opus-5" -> "opus 5", "claude-sonnet-5-5" -> "sonnet 5.5".
    public static func modelLabel(_ id: String) -> String {
        let s = id.lowercased()
        let fam = modelFamily(s)
        if fam.isEmpty {
            guard !s.isEmpty else { return "?" }
            let bare = s.hasPrefix("claude-") ? String(s.dropFirst(7)) : s
            return jsPrefix(bare, 12)
        }
        let parts = s.components(separatedBy: fam)
        var ver = parts.count > 1 ? parts[1] : ""
        if let f = ver.first, f == "-" || f == "_" { ver.removeFirst() }
        ver = ver.replacingOccurrences(of: "-", with: ".").replacingOccurrences(of: "_", with: ".")
        return ver.isEmpty ? fam : "\(fam) \(ver)"
    }

    // MARK: faces

    /// Command keys: icon and label, an optional accent ring and corner badge.
    public func command(_ name: String, label: String, accent: String? = nil, badge: String? = nil, dim: Bool = false, size: Int) -> String {
        let U = Self.U
        let bg = dark ? (dim ? "#26272b" : "#0d0e10") : (dim ? "#9a9ca3" : "#e9eaee")
        var inner = "<defs><radialGradient id=\"g\" cx=\"50%\" cy=\"38%\" r=\"70%\"><stop offset=\"0\" stop-color=\"\(dark ? "#2a2c31" : "#ffffff")\"/><stop offset=\"1\" stop-color=\"\(bg)\"/></radialGradient></defs>" +
            "<rect width=\"\(U)\" height=\"\(U)\" fill=\"url(#g)\"/>"
        if let accent { inner += "<rect x=\"4\" y=\"4\" width=\"\(U - 8)\" height=\"\(U - 8)\" rx=\"18\" fill=\"none\" stroke=\"\(accent)\" stroke-width=\"8\"/>" }
        let ic = iconColors[name]
        inner += Self.icon(name, 38, 26, 68, ic ?? (dark ? "#e6e7eb" : "#1c1d21"), ic != nil ? 2.2 : 1.7)
        if !label.isEmpty {
            inner += "<text x=\"72\" y=\"124\" text-anchor=\"middle\" font-size=\"17\" font-weight=\"600\" fill=\"\(dark ? "#a3a6ad" : "#5d6068")\" letter-spacing=\"1.5\">\(Self.esc(label.uppercased()))</text>"
        }
        if let badge {
            inner += "<circle cx=\"116\" cy=\"28\" r=\"20\" fill=\"\(accent ?? Self.colors["input"]!)\"/>" +
                "<text x=\"116\" y=\"36\" text-anchor=\"middle\" font-size=\"22\" font-weight=\"700\" fill=\"#111\">\(Self.esc(badge))</text>"
        }
        return Self.frame(inner, bg: bg, size: size)
    }

    static func glyph(_ state: SessionState, _ cx: Double, _ cy: Double, _ r: Double, _ tick: Int) -> String {
        let c = color(state)
        switch state {
        case .done, .seen:
            let fill = state == .done ? c : "none"
            let stroke = state == .done ? "#0d0e10" : c
            return "<circle cx=\"\(n(cx))\" cy=\"\(n(cy))\" r=\"\(n(r))\" fill=\"\(fill)\" stroke=\"\(c)\" stroke-width=\"3\"/>" +
                "<path d=\"M\(n(cx - r * 0.45)) \(n(cy + r * 0.02))l\(n(r * 0.3)) \(n(r * 0.32)) \(n(r * 0.6))-\(n(r * 0.62))\" fill=\"none\" stroke=\"\(stroke)\" stroke-width=\"4\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>"
        case .input:
            return "<circle cx=\"\(n(cx))\" cy=\"\(n(cy))\" r=\"\(n(r))\" fill=\"\(c)\"/>" +
                "<path d=\"M\(n(cx)) \(n(cy - r * 0.5))v\(n(r * 0.55))\" stroke=\"#0d0e10\" stroke-width=\"4.5\" stroke-linecap=\"round\"/>" +
                "<circle cx=\"\(n(cx))\" cy=\"\(n(cy + r * 0.45))\" r=\"2.6\" fill=\"#0d0e10\"/>"
        case .error:
            let d = r * 0.4
            return "<circle cx=\"\(n(cx))\" cy=\"\(n(cy))\" r=\"\(n(r))\" fill=\"\(c)\"/>" +
                "<path d=\"M\(n(cx - d)) \(n(cy - d))l\(n(2 * d)) \(n(2 * d))M\(n(cx + d)) \(n(cy - d))l-\(n(2 * d)) \(n(2 * d))\" stroke=\"#0d0e10\" stroke-width=\"4\" stroke-linecap=\"round\"/>"
        case .working:
            var out = ""
            for i in 0..<3 {
                out += "<circle cx=\"\(n(cx - r * 0.75 + Double(i) * r * 0.75))\" cy=\"\(n(cy))\" r=\"\(n(r * 0.28))\" fill=\"\(c)\" opacity=\"\(i == tick % 3 ? "1" : "0.3")\"/>"
            }
            return out
        case .idle:
            return "<circle cx=\"\(n(cx))\" cy=\"\(n(cy))\" r=\"\(n(r * 0.7))\" fill=\"none\" stroke=\"\(c)\" stroke-width=\"3\"/>"
        }
    }

    /// One session slot: a state-coloured glow, glyph, age, title and footer. nil = empty slot.
    public func slot(_ slot: SlotInfo?, tick: Int, now: Date, size: Int) -> String {
        let U = Self.U
        guard let slot else {
            return Self.frame("<rect x=\"10\" y=\"10\" width=\"\(U - 20)\" height=\"\(U - 20)\" rx=\"18\" fill=\"none\" stroke=\"\(Self.colors["empty"]!)\" stroke-width=\"3\" stroke-dasharray=\"7 7\"/>", size: size)
        }
        let st = slot.state
        let c = Self.color(st)
        let pulse: String = st == .working ? (tick % 2 == 1 ? "0.5" : "0.26") : (st == .input || st == .error) ? "0.5" : st == .done ? "0.42" : "0.12"
        let quiet = st == .seen || st == .idle
        var inner = "<defs><radialGradient id=\"g\" cx=\"50%\" cy=\"0%\" r=\"110%\"><stop offset=\"0\" stop-color=\"\(c)\" stop-opacity=\"\(pulse)\"/><stop offset=\"1\" stop-color=\"\(c)\" stop-opacity=\"0\"/></radialGradient></defs>" +
            "<rect width=\"\(U)\" height=\"\(U)\" fill=\"url(#g)\"/>" +
            "<rect x=\"3\" y=\"3\" width=\"\(U - 6)\" height=\"\(U - 6)\" rx=\"16\" fill=\"none\" stroke=\"\(c)\" stroke-opacity=\"\(quiet ? "0.35" : "0.95")\" stroke-width=\"5\"/>"
        inner += Self.glyph(st, 30, 30, 15, tick)
        let age = Self.ago(now.timeIntervalSince(slot.since))
        inner += "<text x=\"\(U - 14)\" y=\"37\" text-anchor=\"end\" font-size=\"19\" font-weight=\"600\" fill=\"#9ea2ad\">\(Self.esc(age))</text>"
        let titleColor = quiet ? "#b9bcc5" : "#ffffff"
        for (i, ln) in Self.wrap(slot.title, maxChars: 13, maxLines: 3).enumerated() {
            inner += "<text x=\"14\" y=\"\(70 + i * 22)\" font-size=\"19\" font-weight=\"600\" fill=\"\(titleColor)\">\(Self.esc(ln))</text>"
        }
        let foot = quiet ? slot.project : Self.labels[st]!
        inner += "<text x=\"14\" y=\"\(U - 12)\" font-size=\"16\" font-weight=\"600\" fill=\"\(quiet ? "#6f7380" : c)\">\(Self.esc(Self.jsPrefix(foot, 16)))</text>"
        if let index = slot.index {
            inner += "<text x=\"\(U - 14)\" y=\"\(U - 12)\" text-anchor=\"end\" font-size=\"15\" font-weight=\"600\" fill=\"#4b4f59\">\(index + 1)</text>"
        }
        if let band = slot.band {
            inner += "<rect x=\"18\" y=\"\(U - 9)\" width=\"\(U - 36)\" height=\"6\" rx=\"3\" fill=\"\(Self.esc(band))\"/>"
        }
        if slot.pinned {
            // A pin head and needle, left of the slot number.
            inner += "<g transform=\"translate(\(U - 44) \(U - 28)) rotate(35)\" fill=\"#c7c9d1\"><circle cx=\"0\" cy=\"0\" r=\"5\"/><rect x=\"-1\" y=\"4\" width=\"2\" height=\"9\"/></g>"
        }
        return Self.frame(inner, size: size)
    }

    public func effort(_ level: String, pending: Bool, tick: Int, size: Int) -> String {
        let idx = max(0, Self.efforts.firstIndex(of: level) ?? -1)
        let c = pending ? Self.colors["input"]! : "#a78bfa"
        var inner = "<text x=\"72\" y=\"30\" text-anchor=\"middle\" font-size=\"15\" font-weight=\"600\" fill=\"#8a8e99\" letter-spacing=\"2\">REASONING</text>"
        inner += "<text x=\"72\" y=\"76\" text-anchor=\"middle\" font-size=\"\(level == "medium" ? 30 : 34)\" font-weight=\"700\" fill=\"#fff\">\(Self.esc(level.isEmpty ? "?" : level))</text>"
        for i in 0..<5 {
            let h = 10 + i * 6
            inner += "<rect x=\"\(24 + i * 20)\" y=\"\(112 - h)\" width=\"14\" height=\"\(h)\" rx=\"3\" fill=\"\(i <= idx ? c : "#2c2e35")\"/>"
        }
        if pending {
            inner += "<text x=\"72\" y=\"134\" text-anchor=\"middle\" font-size=\"14\" font-weight=\"600\" fill=\"\(c)\" opacity=\"\(tick % 2 == 1 ? "1" : "0.45")\">PRESS KNOB</text>"
        } else {
            inner += "<text x=\"72\" y=\"134\" text-anchor=\"middle\" font-size=\"14\" font-weight=\"600\" fill=\"#5d6068\">TURN KNOB</text>"
        }
        return Self.frame(inner, size: size)
    }

    /// The Page key. The app only drives this Mac, so the source tag always reads THIS PC.
    public func page(_ page: Int, pages: Int, overflow: Int, perPage: Int = 6, size: Int) -> String {
        let bg = dark ? "#0d0e10" : "#e9eaee"
        let (fg, sub) = dark ? ("#e6e7eb", "#a3a6ad") : ("#1c1d21", "#5d6068")
        var inner = Self.icon("page", 50, 10, 44, fg, 1.8)
        inner += "<text x=\"72\" y=\"84\" text-anchor=\"middle\" font-size=\"22\" font-weight=\"700\" fill=\"\(fg)\">\(page * perPage + 1)–\((page + 1) * perPage)</text>"
        inner += "<text x=\"72\" y=\"105\" text-anchor=\"middle\" font-size=\"14\" font-weight=\"600\" fill=\"\(sub)\">\(pages > 1 ? "PAGE \(page + 1)/\(pages)" : "SLOTS")\(overflow != 0 ? " +\(overflow)" : "")</text>"
        inner += "<rect x=\"10\" y=\"114\" width=\"124\" height=\"24\" rx=\"12\" fill=\"#5d6068\"/>" +
            "<text x=\"72\" y=\"131\" text-anchor=\"middle\" font-size=\"13\" font-weight=\"700\" fill=\"#fff\" letter-spacing=\"1\">THIS PC</text>"
        return Self.frame(inner, bg: bg, size: size)
    }

    /// The Project key. An empty name means all projects.
    /// tint: the project's own colour, used as the background when a project is chosen.
    public func project(_ name: String, index: Int, total: Int, needsHere: Int, needsElsewhere: Int, tint: String? = nil, size: Int) -> String {
        let all = name.isEmpty
        let (fg, sub) = dark && all ? ("#e6e7eb", "#a3a6ad") : ("#1c1d21", "#5d6068")
        var inner = Self.icon("folder", 46, 10, 52, fg, 1.8)
        let label = all ? "ALL" : name
        let len = label.utf16.count
        let fontSize = len > 11 ? 16 : len > 8 ? 19 : 23
        inner += "<text x=\"72\" y=\"90\" text-anchor=\"middle\" font-size=\"\(fontSize)\" font-weight=\"700\" fill=\"\(fg)\">\(Self.esc(Self.jsPrefix(label, 15)))</text>"
        inner += "<text x=\"72\" y=\"114\" text-anchor=\"middle\" font-size=\"14\" font-weight=\"600\" fill=\"\(sub)\" letter-spacing=\"1\">\(all ? "PROJECTS" : "PROJECT \(index + 1)/\(total)")</text>"
        if needsHere != 0 {
            inner += "<circle cx=\"118\" cy=\"26\" r=\"17\" fill=\"\(Self.colors["input"]!)\"/><text x=\"118\" y=\"33\" text-anchor=\"middle\" font-size=\"19\" font-weight=\"700\" fill=\"#111\">\(needsHere)</text>"
        }
        if needsElsewhere != 0 && !all {
            inner += "<rect x=\"12\" y=\"122\" width=\"120\" height=\"17\" rx=\"8.5\" fill=\"\(Self.colors["input"]!)\" opacity=\"0.9\"/>" +
                "<text x=\"72\" y=\"135\" text-anchor=\"middle\" font-size=\"12\" font-weight=\"700\" fill=\"#111\">+\(needsElsewhere) ELSEWHERE</text>"
        }
        return Self.frame(inner, bg: all ? (dark ? "#0d0e10" : "#e9eaee") : (tint ?? "#c9b8ff"), size: size)
    }

    /// The Model key. `pending` is a pick the session has not caught up with yet.
    public func model(_ model: String, pending: Bool, size: Int) -> String {
        let name = Self.modelLabel(model)
        let fam = Self.modelFamily(model)
        let c = Self.modelTint[fam] ?? "#8a8e99"
        var inner = "<text x=\"72\" y=\"28\" text-anchor=\"middle\" font-size=\"15\" font-weight=\"600\" fill=\"#8a8e99\" letter-spacing=\"2\">MODEL</text>"
        inner += Self.icon("model", 54, 36, 36, c, 1.8)
        let len = name.utf16.count
        let fontSize = len > 9 ? 22 : len > 6 ? 26 : 31
        inner += "<text x=\"72\" y=\"104\" text-anchor=\"middle\" font-size=\"\(fontSize)\" font-weight=\"700\" fill=\"#fff\">\(Self.esc(name))</text>"
        let i = Self.models.firstIndex(of: fam) ?? -1
        for k in 0..<Self.models.count {
            inner += "<circle cx=\"\(54 + k * 12)\" cy=\"120\" r=\"\(k == i ? "4.5" : "3")\" fill=\"\(k == i ? c : "#34363d")\"/>"
        }
        inner += pending
            ? "<text x=\"72\" y=\"140\" text-anchor=\"middle\" font-size=\"13\" font-weight=\"700\" fill=\"\(Self.colors["input"]!)\">SENDING…</text>"
            : "<text x=\"72\" y=\"140\" text-anchor=\"middle\" font-size=\"13\" font-weight=\"600\" fill=\"#5d6068\">TAP TO CHANGE</text>"
        return Self.frame(inner, size: size)
    }

    /// The small screens on the top strip: voice, stop and the knob's effort readout.
    public func strip(_ action: String, level: String = "high", pending: Bool = false, listening: Bool = false, tick: Int = 0, size: Int) -> String {
        if action == "effort" {
            let lvl = level.isEmpty ? "high" : level
            let idx = max(0, Self.efforts.firstIndex(of: lvl) ?? -1)
            let c = pending ? Self.colors["input"]! : "#a78bfa"
            var inner = "<text x=\"72\" y=\"36\" text-anchor=\"middle\" font-size=\"19\" font-weight=\"600\" fill=\"#8a8e99\" letter-spacing=\"1\">EFFORT</text>"
            inner += "<text x=\"72\" y=\"86\" text-anchor=\"middle\" font-size=\"\(lvl.utf16.count > 5 ? 32 : 38)\" font-weight=\"700\" fill=\"#fff\">\(Self.esc(lvl))</text>"
            for i in 0..<Self.efforts.count {
                let h = 10 + i * 6
                inner += "<rect x=\"\(20 + i * 22)\" y=\"\(128 - h)\" width=\"16\" height=\"\(h)\" rx=\"3\" fill=\"\(i <= idx ? c : "#2c2e35")\"/>"
            }
            return Self.frame(inner, size: size)
        }
        let live = action == "voice" && listening
        let tint = live ? "#ef4444" : (["voice": "#38bdf8", "stop": "#ef4444"][action] ?? "#c7c9d1")
        let label = live ? "LISTENING" : (["voice": "VOICE", "stop": "STOP"][action] ?? "")
        var inner = ""
        if live { inner += "<rect width=\"144\" height=\"144\" fill=\"\(tint)\" opacity=\"\(tick % 2 == 1 ? "0.22" : "0.1")\"/>" }
        inner += Self.icon(action, 36, 18, 72, tint, 2.1)
        if !label.isEmpty {
            let long = label.count > 6
            inner += "<text x=\"72\" y=\"128\" text-anchor=\"middle\" font-size=\"\(long ? 17 : 20)\" font-weight=\"700\" fill=\"\(tint)\" letter-spacing=\"\(long ? 1 : 2)\">\(label)</text>"
        }
        return Self.frame(inner, size: size)
    }

    /// A bar region showing the knob's mode and value.
    public func knob(_ title: String, _ value: String, size: Int) -> String {
        var inner = "<text x=\"72\" y=\"36\" text-anchor=\"middle\" font-size=\"19\" font-weight=\"600\" fill=\"#8a8e99\" letter-spacing=\"1\">\(Self.esc(title))</text>"
        inner += "<text x=\"72\" y=\"94\" text-anchor=\"middle\" font-size=\"\(value.count > 6 ? 24 : 36)\" font-weight=\"700\" fill=\"#fff\">\(Self.esc(String(value.prefix(12))))</text>"
        return Self.frame(inner, size: size)
    }

    /// A bar region counting the sessions on the board: working, waiting on you, done.
    public func board(working: Int, waiting: Int, done: Int, size: Int) -> String {
        var inner = "<text x=\"72\" y=\"30\" text-anchor=\"middle\" font-size=\"17\" font-weight=\"600\" fill=\"#8a8e99\" letter-spacing=\"1\">BOARD</text>"
        for (i, (n, state)) in [(working, SessionState.working), (waiting, .input), (done, .done)].enumerated() {
            let y = 64 + i * 30
            inner += "<circle cx=\"38\" cy=\"\(y - 7)\" r=\"8\" fill=\"\(Self.color(state))\"/>"
            inner += "<text x=\"104\" y=\"\(y)\" text-anchor=\"end\" font-size=\"26\" font-weight=\"700\" fill=\"#fff\">\(n)</text>"
        }
        return Self.frame(inner, size: size)
    }

    /// A key with nothing on it.
    public func blank(size: Int) -> String { Self.frame("", size: size) }

    /// A brief tint over a pressed key: green when it worked, red when it did not.
    public static func flash(_ svg: String, ok: Bool) -> String {
        let c = ok ? colors["done"]! : colors["error"]!
        guard svg.hasSuffix("</svg>") else { return svg }
        return String(svg.dropLast(6)) + "<rect width=\"100%\" height=\"100%\" fill=\"\(c)\" opacity=\"0.28\"/></svg>"
    }
}
