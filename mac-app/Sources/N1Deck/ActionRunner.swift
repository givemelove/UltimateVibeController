// Carries out what the deck asks for on the Mac: open claude:// links and bring Claude forward.
import AppKit
import DeckKit

@MainActor
final class ActionRunner {
    static let claudeBundleId = "com.anthropic.claudefordesktop"
    private let log: (String) -> Void
    private let sender: KeySender

    init(log: @escaping (String) -> Void) {
        self.log = log
        sender = KeySender(log: log)
    }

    func run(_ actions: [DeckAction]) {
        for a in actions {
            switch a {
            case .open(let link):
                guard let url = URL(string: link) else { log("bad link \(link)"); continue }
                NSWorkspace.shared.open(url)
                // The link switches the session; then Claude comes forward, as the Node deck did.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { Self.activateClaude() }
            case .keys(let k):
                sender.keys(k)
            case .type(let text, let enter):
                log("type \(text)\(enter ? " + Enter" : "")")
                sender.type(text, enter: enter)
            case .pause(let seconds):
                sender.pause(seconds)
            }
        }
    }

    @discardableResult
    static func activateClaude() -> Bool {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: claudeBundleId).first else { return false }
        return app.activate()
    }
}
