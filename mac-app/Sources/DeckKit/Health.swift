// The checks the settings window's Setup and health pane shows that need neither the pad nor
// the system: whether the Claude Code hook is registered, and whether its state files arrive.
import Foundation

public enum Health {
    public struct Hook: Equatable {
        /// ~/.claude/settings.json runs claude-deck-hook.
        public var registered: Bool
        /// How many state files the hook has written.
        public var stateFiles: Int
        /// When the newest one was written.
        public var latest: Date?
    }

    public static func hook(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Hook {
        let settings = home.appendingPathComponent(".claude/settings.json")
        let text = (try? String(contentsOf: settings, encoding: .utf8)) ?? ""
        let stateDir = home.appendingPathComponent("Library/Application Support/ClaudeDeck/state")
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: stateDir.path)) ?? []).filter { $0.hasSuffix(".json") }
        let latest = files.compactMap { SessionSource.mtime(stateDir.appendingPathComponent($0).path) }.max().map { Date(millis: $0) }
        return Hook(registered: text.contains("claude-deck-hook"), stateFiles: files.count, latest: latest)
    }

    /// The firmware's version text from the 512-byte input report the pad answers a
    /// GET_REPORT with, e.g. "N3.02.013". Empty when it holds no readable text.
    public static func firmwareText(_ report: [UInt8]) -> String {
        let text = report.split(separator: 0).map { String(decoding: $0, as: UTF8.self) }
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
        guard text.range(of: "[\\x20-\\x7e]{3,}", options: .regularExpression) != nil else { return "" }
        return String(text.prefix(64))
    }
}
