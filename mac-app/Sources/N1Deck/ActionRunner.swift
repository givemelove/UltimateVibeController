// Carries out what the deck asks for on the Mac: open claude:// links and bring Claude forward.
import AppKit
import DeckKit

@MainActor
final class ActionRunner {
    static let claudeBundleId = "com.anthropic.claudefordesktop"
    private let log: (String) -> Void

    init(log: @escaping (String) -> Void) { self.log = log }

    func run(_ actions: [DeckAction]) {
        for a in actions {
            switch a {
            case .open(let link):
                guard let url = URL(string: link) else { log("bad link \(link)"); continue }
                NSWorkspace.shared.open(url)
                // The link switches the session; then Claude comes forward, as the Node deck did.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { Self.activateClaude() }
            case .keys, .type:
                log("not handled yet: \(a)")
            }
        }
    }

    @discardableResult
    static func activateClaude() -> Bool {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: claudeBundleId).first else { return false }
        return app.activate()
    }
}
