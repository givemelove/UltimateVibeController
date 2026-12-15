// The settings the Node deck already reads from ~/Library/Application Support/ClaudeDeck/config.json.
// The app reads the same file, so existing tuning carries over.
import Foundation

public enum DeckPaths {
    /// Same folder as src/platform.js DECK_DIR.
    public static var deckDir: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/ClaudeDeck", isDirectory: true)
    }
    public static var configFile: URL { deckDir.appendingPathComponent("config.json") }
    public static var lockFile: URL { deckDir.appendingPathComponent("deck.pid") }
    public static var logFile: URL { deckDir.appendingPathComponent("deck-app.log") }
    public static var layoutFile: URL { deckDir.appendingPathComponent("layout.json") }
}

public struct DeckConfig {
    /// Every key in the file, for settings later tickets read.
    public var raw: [String: Any]

    public init(raw: [String: Any] = [:]) { self.raw = raw }

    public static func load(from url: URL = DeckPaths.configFile) -> DeckConfig {
        guard let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return DeckConfig() }
        return DeckConfig(raw: obj)
    }

    public func int(_ key: String) -> Int? {
        guard let n = raw[key] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
        return n.intValue
    }
    public func string(_ key: String) -> String? { raw[key] as? String }

    public var keyPx: Int? { int("keyPx").flatMap { $0 > 0 ? $0 : nil } }
    public var stripPx: Int? { int("stripPx").flatMap { $0 > 0 ? $0 : nil } }
    public var slotScheme: String? { string("slotScheme") }
    /// Only for a pad whose firmware uses another mode base; see tools/modesweep.js.
    public var modeByte: UInt8 { int("modeByte").flatMap { (0...255).contains($0) ? UInt8($0) : nil } ?? PadProtocol.modeDock }
    public var brightness: Int { int("brightness") ?? 60 }
}
