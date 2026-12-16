// Turns the pad's input events into deck presses: timing holds from down to up. The pad and
// the settings window's on-screen pad both feed it, so a click acts exactly like a press.
import Foundation

public final class PadInput {
    private let deck: DeckController
    private let now: () -> Date
    private let log: (String) -> Void
    private var downAt: [String: Date] = [:]

    public init(deck: DeckController, now: @escaping () -> Date = Date.init, log: @escaping (String) -> Void = { _ in }) {
        self.deck = deck
        self.now = now
        self.log = log
    }

    /// What the deck asks for in answer to these events.
    public func handle(_ events: [PadProtocol.Event]) -> [DeckAction] {
        var out: [DeckAction] = []
        for e in events {
            switch e {
            case .key(let i, true): downAt["key:\(i)"] = now()
            case .key(let i, false):
                let held = heldMs("key:\(i)")
                guard i < deck.keyMap.keys.count else { log("press on unmapped key \(i)"); continue }
                let k = deck.keyMap.keys[i]
                log("press key \(i + 1) -> \(k.action.rawValue)\(k.slot.map { " #\($0 + 1)" } ?? "")\(held > DeckController.holdMs ? " HOLD" : "") \(Int(held))ms")
                out += deck.press(key: i, heldMs: held)
            case .round(let i, true): downAt["round:\(i)"] = now()
            case .round(let i, false):
                let held = heldMs("round:\(i)")
                log("press round \(i + 1)\(held > DeckController.holdMs ? " HOLD" : "") \(Int(held))ms")
                out += deck.press(round: i, heldMs: held)
            case .knob(let delta):
                out += deck.turn(delta)
            case .knobPress(true):
                out += deck.pressKnob()
            default:
                break
            }
        }
        return out
    }

    private func heldMs(_ id: String) -> Double {
        now().timeIntervalSince(downAt.removeValue(forKey: id) ?? now()) * 1000
    }
}
