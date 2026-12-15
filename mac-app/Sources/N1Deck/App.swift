// N1 Deck: the menu bar app that drives the VSD N1 pad.
import AppKit
import DeckKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let log = DeckLog.shared
    private var statusItem: NSStatusItem!
    private let statusLine = NSMenuItem(title: "Starting…", action: nil, keyEquivalent: "")
    private let problemLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let orientationMenu = NSMenu()

    private var config = DeckConfig.load()
    private lazy var profile = DeviceProfile.n1(config: config)
    private lazy var layouts = LayoutStore(config: config, profile: profile)
    private lazy var deck = DeckController(keyMap: layouts.keyMap, config: config, profile: profile)
    private lazy var painter = PadPainter { [log] in log($0) }

    private var pad: HIDPad?
    private var lockTimer: Timer?
    private var clock: Timer?

    func applicationDidFinishLaunching(_ note: Notification) {
        log("starting, app \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev")")
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.menu = buildMenu()
        show(.starting)
        if let problem = layouts.problem { log(problem) }
        claimPad()
    }

    func applicationWillTerminate(_ note: Notification) {
        log("shutting down")
        lockTimer?.invalidate()
        clock?.invalidate()
        pad?.stop()
        DriverLock.release()
    }

    // MARK: menu

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        statusLine.isEnabled = false
        problemLine.isEnabled = false
        menu.addItem(statusLine)
        menu.addItem(problemLine)
        menu.addItem(.separator())
        let orientation = NSMenuItem(title: "Orientation", action: nil, keyEquivalent: "")
        for o in Orientation.allCases {
            let item = NSMenuItem(title: o.title, action: #selector(pickOrientation(_:)), keyEquivalent: "")
            item.representedObject = o.rawValue
            item.target = self
            orientationMenu.addItem(item)
        }
        orientation.submenu = orientationMenu
        menu.addItem(orientation)
        menu.addItem(item("Reload Layout", #selector(reloadLayout), "r"))
        menu.addItem(item("Open Layout File", #selector(openLayout), ""))
        menu.addItem(item("Open Log", #selector(openLog), ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit N1 Deck", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return menu
    }

    private func item(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        return i
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        problemLine.title = layouts.problem ?? ""
        problemLine.isHidden = layouts.problem == nil
        for i in orientationMenu.items {
            i.state = (i.representedObject as? String) == layouts.layout.orientation.rawValue ? .on : .off
        }
    }

    @objc private func pickOrientation(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let o = Orientation(rawValue: raw) else { return }
        layouts.setOrientation(o)
        log("orientation -> \(o.rawValue)")
        layoutChanged()
    }

    @objc private func reloadLayout() {
        config = DeckConfig.load()
        deck.apply(config: config)
        if layouts.reload() { log("layout reloaded") } else { log(layouts.problem ?? "layout problem") }
        layoutChanged()
    }

    @objc private func openLayout() { NSWorkspace.shared.open(layouts.url) }
    @objc private func openLog() { NSWorkspace.shared.open(DeckPaths.logFile) }

    private func layoutChanged() {
        deck.setKeyMap(layouts.keyMap)
        painter.reset()
        paint()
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
        clock = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.deck.tick += 1
                self?.paint()
            }
        }
    }

    private func ready(_ conn: PadConnection) {
        config = DeckConfig.load()
        deck.apply(config: config)
        conn.open(config: config)
        painter.reset()
        paint()
        log("deck ready: \(conn.profile.keyCount) keys at \(conn.profile.keyPx)px, \(layouts.layout.orientation.rawValue)")
    }

    private func paint() {
        guard let conn = pad?.connection else { return }
        painter.paint(deck, on: conn)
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
