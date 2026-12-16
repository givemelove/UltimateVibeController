// Carries out what the deck asks for on the Mac: open claude:// links and bring Claude forward,
// press keys and type, open things, and run shortcuts and scripts. Waits in a sequence delay
// everything after them.
import AppKit
import DeckKit

@MainActor
final class ActionRunner {
    static let claudeBundleId = "com.anthropic.claudefordesktop"
    static let scriptLimit: TimeInterval = 30
    private let log: (String) -> Void
    private let sender: KeySender
    /// A script failed: flash its key red.
    var onFailure: (Int) -> Void = { _ in }
    /// Actions the app itself carries out: profiles, pages, volume and brightness.
    var onApp: (DeckAction) -> Void = { _ in }

    init(log: @escaping (String) -> Void) {
        self.log = log
        sender = KeySender(log: log)
    }

    func run(_ actions: [DeckAction]) {
        // Keys and text queue in order in the key sender; everything else waits for the
        // pauses before it.
        var delay: TimeInterval = 0
        func later(_ work: @escaping @MainActor () -> Void) {
            if delay == 0 { work() } else { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { MainActor.assumeIsolated(work) } }
        }
        for a in actions {
            switch a {
            case .open(let link):
                guard let url = URL(string: link) else { log("bad link \(link)"); continue }
                later {
                    NSWorkspace.shared.open(url)
                    // The link switches the session; then Claude comes forward, as the Node deck did.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { Self.activateClaude() }
                }
            case .keys(let k):
                sender.keys(k)
            case .type(let text, let enter):
                log("type \(text)\(enter ? " + Enter" : "")")
                sender.type(text, enter: enter)
            case .pause(let seconds):
                sender.pause(seconds)
                delay += seconds
            case .frontKeys(let k):
                sender.keys(k, toFront: true)
            case .frontType(let text, let enter):
                log("type in the front app\(enter ? " + Enter" : "")")
                sender.type(text, enter: enter, toFront: true)
            case .openItem(let item):
                later { [log] in
                    let url = item.contains("://") ? URL(string: item) : URL(fileURLWithPath: (item as NSString).expandingTildeInPath)
                    guard let url else { log("cannot open \(item)"); return }
                    log("open \(item)")
                    NSWorkspace.shared.open(url)
                }
            case .switchProfile, .stepProfile, .switchPage, .volume, .brightness:
                later { self.onApp(a) }
            case .runShortcut(let name):
                later { self.process("/usr/bin/shortcuts", ["run", name], label: "shortcut \(name)", key: nil) }
            case .runScript(let path, let key):
                later {
                    let ext = (path as NSString).pathExtension.lowercased()
                    if ext == "scpt" || ext == "applescript" {
                        self.process("/usr/bin/osascript", [path], label: "script \(path)", key: key)
                    } else {
                        self.process(path, [], label: "script \(path)", key: key)
                    }
                }
            }
        }
    }

    /// Run a program with no shell, stop it after the limit, log its output, flash on failure.
    private func process(_ program: String, _ args: [String], label: String, key: Int?) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: program)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = out
        p.standardInput = FileHandle.nullDevice
        let log = self.log
        p.terminationHandler = { [weak self] proc in
            let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let status = proc.terminationStatus
            log("\(label) exited \(status)\(text.isEmpty ? "" : ": " + String(text.prefix(500)))")
            if status != 0, let key {
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.onFailure(key) } }
            }
        }
        do {
            try p.run()
            log("run \(label)")
        } catch {
            log("\(label) could not start: \(error.localizedDescription)")
            if let key { onFailure(key) }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.scriptLimit) {
            if p.isRunning { log("\(label) ran past \(Int(Self.scriptLimit)) s; stopped"); p.terminate() }
        }
    }

    @discardableResult
    static func activateClaude() -> Bool {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: claudeBundleId).first else { return false }
        return app.activate()
    }
}
