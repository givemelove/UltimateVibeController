// N1 Deck: the menu bar app that drives the VSD N1 pad.
import AppKit
import DeckKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let log = DeckLog.shared
    private var statusItem: NSStatusItem!
    private let statusLine = NSMenuItem(title: "Starting…", action: nil, keyEquivalent: "")
    private var pad: HIDPad?
    private var lockTimer: Timer?
    private var config = DeckConfig.load()

    func applicationDidFinishLaunching(_ note: Notification) {
        log("starting, app \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev")")
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit N1 Deck", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
        show(.starting)
        claimPad()
    }

    func applicationWillTerminate(_ note: Notification) {
        log("shutting down")
        lockTimer?.invalidate()
        pad?.stop()
        DriverLock.release()
    }

    // MARK: one driver at a time

    /// Take the pad only when no other driver (the Node deck) holds the lock, and keep
    /// checking, so the app takes over as soon as the other one stops.
    private func claimPad() {
        switch DriverLock.claim() {
        case .acquired:
            lockTimer?.invalidate()
            lockTimer = nil
            startPad()
        case .heldBy(let pid):
            show(.otherDriver(pid))
            if lockTimer == nil {
                log("another deck is running as pid \(pid); waiting for it to stop")
                lockTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.claimPad() } }
            }
        }
    }

    private func startPad() {
        let profile = DeviceProfile.n1(config: config)
        let pad = HIDPad(profile: profile) { [log] in log($0) }
        pad.onStatus = { [weak self] status in
            switch status {
            case .waiting: self?.show(.waiting)
            case .connected: self?.show(.connected)
            case .failed(let why): self?.show(.failed(why))
            }
        }
        pad.onConnect = { [weak self] conn in self?.ready(conn) }
        pad.onEvents = { [log] events in events.forEach { log("input \($0)") } }
        self.pad = pad
        pad.start()
    }

    private func ready(_ conn: PadConnection) {
        config = DeckConfig.load()
        conn.open(config: config)
        TestFaces.draw(on: conn, log: { [log] in log($0) })
        log("deck ready: \(conn.profile.keyCount) keys at \(conn.profile.keyPx)px")
    }

    // MARK: menu bar status

    enum Shown { case starting, waiting, connected, otherDriver(Int32), failed(String) }

    private func show(_ s: Shown) {
        let (symbol, text): (String, String)
        switch s {
        case .starting: (symbol, text) = ("square.grid.3x3", "Starting…")
        case .waiting: (symbol, text) = ("square.grid.3x3", "Waiting for the pad")
        case .connected: (symbol, text) = ("square.grid.3x3.fill", "Pad connected")
        case .otherDriver(let pid): (symbol, text) = ("square.grid.3x3.topleft.filled", "Another deck is running (pid \(pid))")
        case .failed(let why): (symbol, text) = ("exclamationmark.triangle", why)
        }
        statusLine.title = text
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: text)
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.toolTip = "N1 Deck: \(text)"
    }
}
