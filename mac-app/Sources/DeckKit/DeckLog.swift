// Appends to ClaudeDeck/deck-app.log, rotated to .old at 1 MB like the Node deck's log.
import Foundation

public final class DeckLog {
    public static let shared = DeckLog()

    private let url: URL
    private let queue = DispatchQueue(label: "deck.log")
    private let limit: Int
    private let stamp = ISO8601DateFormatter()

    public init(url: URL = DeckPaths.logFile, limit: Int = 1024 * 1024) {
        self.url = url
        self.limit = limit
        stamp.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    public func callAsFunction(_ message: String) {
        let line = "[\(stamp.string(from: Date()))] \(message)\n"
        queue.async { [url, limit] in
            let fm = FileManager.default
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int, size > limit {
                let old = url.appendingPathExtension("old")
                try? fm.removeItem(at: old)
                try? fm.moveItem(at: url, to: old)
            }
            if let handle = try? FileHandle(forWritingTo: url) {
                handle.seekToEndOfFile()
                handle.write(Data(line.utf8))
                try? handle.close()
            } else {
                try? Data(line.utf8).write(to: url)
            }
        }
    }
}
