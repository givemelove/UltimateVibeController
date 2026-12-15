// Sends faces to the pad, skipping any key whose face has not changed since it was last sent.
import Foundation

public final class PadPainter {
    private var lastSent: [String: String] = [:]
    private let log: (String) -> Void

    public init(log: @escaping (String) -> Void = { _ in }) { self.log = log }

    /// Forget what the pad shows, so the next paint sends every face (after a reconnect,
    /// or when the orientation changes and every image must turn).
    public func reset() { lastSent.removeAll() }

    /// Send every face that changed. Returns how many images were written.
    @discardableResult
    public func paint(_ deck: DeckController, on conn: PadConnection) -> Int {
        var sent = 0
        let turns = deck.keyMap.imageTurns
        for i in 0..<deck.keyMap.keys.count {
            if send("key:\(i)", deck.face(forKey: i), px: deck.profile.keyPx, turns: turns, { conn.setKeyImage(i, jpeg: $0) }) { sent += 1 }
        }
        for i in 0..<min(deck.keyMap.strip.count, deck.profile.stripCount) {
            if send("strip:\(i)", deck.face(forStrip: i), px: deck.profile.stripPx, turns: turns, { conn.setStripImage(i, jpeg: $0) }) { sent += 1 }
        }
        return sent
    }

    private func send(_ id: String, _ svg: String, px: Int, turns: Int, _ write: (Data) -> Void) -> Bool {
        let identity = "\(turns):\(svg)"
        if lastSent[id] == identity { return false }
        guard let jpeg = FaceRasterizer.jpeg(svg, px: px, quarterTurns: turns) else {
            log("could not draw \(id)")
            return false
        }
        lastSent[id] = identity
        write(jpeg)
        return true
    }
}
