// General actions a key can run besides the built-in Claude ones: press a shortcut, type text,
// open something, run a Shortcuts shortcut or a script, or a sequence of these with waits.
import Foundation

/// Where keys and text go.
public enum Target: String, CaseIterable, Equatable {
    /// The Claude app, brought forward first (the default; the only target in v0.1).
    case claude
    /// Whatever app is in front.
    case front
}

public indirect enum Command: Equatable {
    case shortcut(String, to: Target)
    case text(String, enter: Bool, to: Target)
    /// An app, a URL or a folder.
    case open(String)
    /// A shortcut from the Shortcuts app, by name.
    case shortcuts(String)
    /// An executable or AppleScript file.
    case script(String)
    case sequence([Command])
    /// A pause inside a sequence, in milliseconds.
    case wait(Double)

    public static let maxSteps = 20

    public enum Kind: String, CaseIterable {
        case shortcut, text, open, shortcuts, script, sequence, wait
    }

    public var kind: Kind {
        switch self {
        case .shortcut: return .shortcut
        case .text: return .text
        case .open: return .open
        case .shortcuts: return .shortcuts
        case .script: return .script
        case .sequence: return .sequence
        case .wait: return .wait
        }
    }

    /// A short name for the key's face until it has its own.
    public var label: String {
        switch self {
        case .shortcut(let k, _): return SendKeys.display(k)
        case .text(let t, _, _): return t
        case .open(let s) where s.hasPrefix("claude://code/project/"): return "Project"
        case .open(let s): return URL(string: s)?.host ?? (s as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: "")
        case .shortcuts(let n): return n
        case .script(let p): return (p as NSString).lastPathComponent
        case .sequence(let steps): return "\(steps.count) steps"
        case .wait(let ms): return "\(Int(ms)) ms"
        }
    }

    /// Why this cannot work, or nil. Files are checked when they are picked, not here, so a
    /// script that moved does not break the whole file.
    public func problem(inSequence: Bool = false) -> String? {
        switch self {
        case .shortcut(let k, _):
            guard !k.isEmpty else { return "the shortcut is empty" }
            do { _ = try SendKeys.parse(k) } catch { return "\(error)" }
            return nil
        case .text(let t, _, _): return t.isEmpty ? "the text is empty" : nil
        case .open(let s): return s.trimmingCharacters(in: .whitespaces).isEmpty ? "nothing to open" : nil
        case .shortcuts(let n): return n.isEmpty ? "no shortcut name" : nil
        case .script(let p): return p.hasPrefix("/") ? nil : "the script needs a full path"
        case .sequence(let steps):
            guard !inSequence else { return "a sequence cannot hold another sequence" }
            guard !steps.isEmpty else { return "the sequence is empty" }
            guard steps.count <= Self.maxSteps else { return "a sequence holds at most \(Self.maxSteps) steps, not \(steps.count)" }
            for (i, s) in steps.enumerated() { if let why = s.problem(inSequence: true) { return "step \(i + 1): \(why)" } }
            return nil
        case .wait(let ms):
            guard inSequence else { return "a wait only goes inside a sequence" }
            return (0...60_000).contains(ms) ? nil : "a wait must be from 0 to 60000 ms"
        }
    }

    // MARK: JSON

    /// The command as a JSON object.
    public var json: [String: Any] {
        func to(_ t: Target, _ d: [String: Any]) -> [String: Any] { var d = d; if t == .front { d["to"] = "front" }; return d }
        switch self {
        case .shortcut(let k, let t): return to(t, ["shortcut": k])
        case .text(let s, let enter, let t): return to(t, enter ? ["text": s, "enter": true] : ["text": s])
        case .open(let s): return ["open": s]
        case .shortcuts(let n): return ["shortcuts": n]
        case .script(let p): return ["script": p]
        case .sequence(let steps): return ["sequence": steps.map(\.json)]
        case .wait(let ms): return ["wait": ms]
        }
    }

    static let keys: Set<String> = ["shortcut", "text", "enter", "to", "open", "shortcuts", "script", "sequence", "wait"]

    /// A command from a JSON object, or nil when the object holds none.
    public static func parse(_ o: [String: Any], at: String) throws -> Command? {
        func target() throws -> Target {
            guard let t = o["to"] else { return .claude }
            guard let s = t as? String, let v = Target(rawValue: s) else { throw DeckDocument.Problem("\(at): to must be claude or front") }
            return v
        }
        func text(_ k: String) throws -> String {
            guard let s = o[k] as? String else { throw DeckDocument.Problem("\(at): \(k) must be text") }
            return s
        }
        if o["shortcut"] != nil { return .shortcut(try text("shortcut"), to: try target()) }
        if o["text"] != nil { return .text(try text("text"), enter: o["enter"] as? Bool ?? false, to: try target()) }
        if o["open"] != nil { return .open(try text("open")) }
        if o["shortcuts"] != nil { return .shortcuts(try text("shortcuts")) }
        if o["script"] != nil { return .script(try text("script")) }
        if let steps = o["sequence"] {
            guard let list = steps as? [[String: Any]] else { throw DeckDocument.Problem("\(at): sequence must be a list of steps") }
            return .sequence(try list.enumerated().map { i, s in
                guard let c = try parse(s, at: "\(at), step \(i + 1)") else { throw DeckDocument.Problem("\(at), step \(i + 1): not a step") }
                return c
            })
        }
        if let w = o["wait"] {
            guard let n = w as? NSNumber, !DeckDocument.isBool(w) else { throw DeckDocument.Problem("\(at): wait must be a number of ms") }
            return .wait(n.doubleValue)
        }
        return nil
    }

    // MARK: what the deck asks for

    /// The deck actions this command stands for. key is the key to flash if a script fails.
    public func actions(key: Int?) -> [DeckAction] {
        switch self {
        case .shortcut(let k, .claude): return [.keys(k)]
        case .shortcut(let k, .front): return [.frontKeys(k)]
        case .text(let s, let enter, .claude): return [.type(s, enter: enter)]
        case .text(let s, let enter, .front): return [.frontType(s, enter: enter)]
        case .open(let s): return [.openItem(s)]
        case .shortcuts(let n): return [.runShortcut(n)]
        case .script(let p): return [.runScript(p, key: key)]
        case .sequence(let steps): return steps.flatMap { $0.actions(key: key) }
        case .wait(let ms): return [.pause(ms / 1000)]
        }
    }
}
