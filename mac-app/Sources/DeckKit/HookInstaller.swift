// Installs the Claude Code hook the deck needs: copies claude-deck-hook.mjs into ~/.claude/hooks
// and registers it in ~/.claude/settings.json for every event it handles. The hook is the repo's
// Node script, shared with the Node deck, so it runs with Node.
import Foundation

public struct HookInstaller {
    /// The events the hook turns into session states (hooks/claude-deck-hook.mjs stateFor).
    public static let events = [
        "SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure", "PermissionDenied",
        "PermissionRequest", "Notification", "Stop", "StopFailure", "SessionEnd",
    ]
    static let fileName = "claude-deck-hook.mjs"

    public let home: URL
    /// The hook script this app ships with.
    public let bundled: Data?

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser, bundled: Data?) {
        self.home = home
        self.bundled = bundled
    }

    var settingsURL: URL { home.appendingPathComponent(".claude/settings.json") }
    var hookURL: URL { home.appendingPathComponent(".claude/hooks/\(Self.fileName)") }

    public struct Status: Equatable {
        /// Events with no deck hook registered.
        public var missingEvents: [String]
        /// The script in ~/.claude/hooks matches the one this app ships.
        public var fileCurrent: Bool
        /// The Node the registered command runs, and whether it is there.
        public var node: String?
        public var nodeFound: Bool
        public var ok: Bool { missingEvents.isEmpty && fileCurrent && nodeFound }
    }

    public func status() -> Status {
        let settings = readSettings() ?? [:]
        let hooks = settings["hooks"] as? [String: Any] ?? [:]
        var missing: [String] = []
        var node: String?
        for e in Self.events {
            let commands = Self.commands(in: hooks[e]).filter { $0.contains(Self.fileName) }
            if commands.isEmpty { missing.append(e) }
            if node == nil { node = commands.first.flatMap(Self.nodePath) }
        }
        let onDisk = try? Data(contentsOf: hookURL)
        let current = onDisk != nil && (bundled == nil || onDisk == bundled)
        let found = node.map { FileManager.default.isExecutableFile(atPath: $0) } ?? false
        return Status(missingEvents: missing, fileCurrent: current, node: node, nodeFound: found)
    }

    /// Where Node is: the one the hook already uses, else Homebrew's, else the newest nvm one.
    public func findNode() -> String? {
        var candidates: [String] = []
        if let n = status().node { candidates.append(n) }
        candidates += ["/opt/homebrew/bin/node", "/usr/local/bin/node"]
        let nvm = home.appendingPathComponent(".nvm/versions/node")
        let versions = ((try? FileManager.default.contentsOfDirectory(atPath: nvm.path)) ?? [])
            .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
        candidates += versions.map { nvm.appendingPathComponent("\($0)/bin/node").path }
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    public struct Problem: Error, CustomStringConvertible { public let description: String }

    /// Copy the script and register it for every event. Other hooks are left as they are; an
    /// older deck hook entry is replaced. settings.json is backed up first.
    public func install(node: String) throws {
        guard let bundled else { throw Problem(description: "this build of N1 Deck has no hook script to install") }
        let fm = FileManager.default
        try fm.createDirectory(at: hookURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bundled.write(to: hookURL, options: .atomic)

        var settings: [String: Any] = [:]
        if fm.fileExists(atPath: settingsURL.path) {
            guard let s = readSettings() else { throw Problem(description: "~/.claude/settings.json is not valid JSON; fix it first") }
            settings = s
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "")
            try fm.copyItem(at: settingsURL, to: settingsURL.deletingLastPathComponent().appendingPathComponent("settings.json.bak-n1deck-\(stamp)"))
        }
        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        let command = "\"\(node)\" \"$HOME/.claude/hooks/\(Self.fileName)\""
        for e in Self.events {
            // Drop the deck's own entries, keep everyone else's, then add ours.
            var groups = (hooks[e] as? [[String: Any]] ?? []).compactMap { group -> [String: Any]? in
                var g = group
                let inner = (g["hooks"] as? [[String: Any]] ?? []).filter { !(($0["command"] as? String) ?? "").contains(Self.fileName) }
                if inner.isEmpty, (g["hooks"] as? [Any])?.isEmpty == false { return nil }
                g["hooks"] = inner
                return g
            }
            groups.append(["hooks": [["type": "command", "command": command, "timeout": 5, "async": true]]])
            hooks[e] = groups
        }
        settings["hooks"] = hooks
        let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try fm.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: settingsURL, options: .atomic)
    }

    func readSettings() -> [String: Any]? {
        guard let d = try? Data(contentsOf: settingsURL) else { return nil }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }

    static func commands(in event: Any?) -> [String] {
        (event as? [[String: Any]] ?? []).flatMap { ($0["hooks"] as? [[String: Any]] ?? []).compactMap { $0["command"] as? String } }
    }

    /// The program a command runs: its first word, unquoted.
    static func nodePath(_ command: String) -> String? {
        let t = command.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("\"") { return t.dropFirst().split(separator: "\"", maxSplits: 1).first.map(String.init) }
        return t.split(separator: " ").first.map(String.init)
    }
}
