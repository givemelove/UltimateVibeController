// One driver at a time. The Node deck writes its pid to ClaudeDeck/deck.pid and exits if a
// live process already holds it. The app uses the same file, so the two never share the pad.
import Foundation

public enum DriverLock {
    public enum Result: Equatable {
        case acquired
        case heldBy(pid: Int32)
    }

    public static func isAlive(_ pid: Int32) -> Bool {
        pid > 0 && (kill(pid, 0) == 0 || errno == EPERM)
    }

    /// Take the lock unless another live process holds it.
    public static func claim(at url: URL = DeckPaths.lockFile, pid: Int32 = getpid()) -> Result {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let text = try? String(contentsOf: url, encoding: .utf8),
           let prev = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)),
           prev != pid, isAlive(prev) {
            return .heldBy(pid: prev)
        }
        try? String(pid).write(to: url, atomically: true, encoding: .utf8)
        return .acquired
    }

    /// Give the lock back, only if it is still ours.
    public static func release(at url: URL = DeckPaths.lockFile, pid: Int32 = getpid()) {
        if let text = try? String(contentsOf: url, encoding: .utf8),
           Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)) == pid {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
