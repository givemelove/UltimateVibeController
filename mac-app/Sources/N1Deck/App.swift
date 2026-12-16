// N1 Deck: the menu bar app that drives the VSD N1 pad.
import AppKit
@preconcurrency import DeckKit
import ServiceManagement
import UserNotifications

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, UNUserNotificationCenterDelegate {
    private let log = DeckLog.shared
    private var statusItem: NSStatusItem!
    private let statusLine = NSMenuItem(title: "Starting…", action: nil, keyEquivalent: "")
    private let problemLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private lazy var loginItem: NSMenuItem = item("Start at Login", #selector(toggleLogin), "")
    private lazy var accessLine: NSMenuItem = item("Allow Accessibility so keys reach Claude…", #selector(openAccessibility), "")
    private let orientationMenu = NSMenu()
    private let profileMenu = NSMenu()
    private let pinMenu = NSMenu()
    /// The session items at the top of the menu, rebuilt each time it opens.
    private var sessionItems: [NSMenuItem] = []

    private lazy var configs = ConfigStore { [log] in log($0) }
    private lazy var profile = configs.hardware
    private lazy var sessions = SessionStore(cfg: SessionConfig(configs.config)) { [log] in log($0) }
    private let source = SessionSource()
    private lazy var deck = DeckController(keyMap: configs.keyMap, config: configs.config, store: sessions, profile: profile)
    private lazy var painter = PadPainter { [log] in log($0) }
    private lazy var runner = ActionRunner { [log] in log($0) }

    private var pad: HIDPad?
    private var lockTimer: Timer?
    private var clock: Timer?
    private var refreshTimer: Timer?
    private var configTimer: Timer?
    private var refreshing = false
    private let refreshQueue = DispatchQueue(label: "deck.refresh", qos: .utility)
    private lazy var input = PadInput(deck: deck) { [log] in log($0) }
    private var settings: SettingsWindowController?
    private var firmware = ""
    /// The Mac's display is asleep or the screen is locked: the pad is dark.
    private var asleep = false
    private var sentBrightness: Int?
    private var dayTimer: Timer?
    private let watcher = NeedsYouWatcher()
    private var askedToNotify = false

    func applicationDidFinishLaunching(_ note: Notification) {
        log("starting, app \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev")")
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.menu = buildMenu()
        show(.starting)
        configs.onChange = { [weak self] in self?.configChanged() }
        deck.imagesDir = configs.imagesURL
        configChanged()
        runner.onFailure = { [weak self] key in self?.deck.failed(key: key); self?.paint() }
        runner.onApp = { [weak self] a in self?.appAction(a) }
        deck.profileName = configs.profile.name
        // Hand edits to deck.json apply without a restart.
        configTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { _ = self?.configs.checkForEdits() }
        }
        // Brightness through the day.
        dayTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyBrightness() }
        }
        // The pad goes dark with the display and when the Mac locks.
        let ws = NSWorkspace.shared.notificationCenter
        for (name, sleep) in [(NSWorkspace.screensDidSleepNotification, true), (NSWorkspace.screensDidWakeNotification, false),
                              (NSWorkspace.sessionDidResignActiveNotification, true), (NSWorkspace.sessionDidBecomeActiveNotification, false)] {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.setAsleep(sleep) } }
        }
        // Profiles follow the app in front, when a rule names it.
        ws.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated { self?.followApp(id) }
        }
        let dist = DistributedNotificationCenter.default()
        for (name, sleep) in [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)] {
            dist.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.setAsleep(sleep) } }
        }
        if Self.bundled { UNUserNotificationCenter.current().delegate = self }
        // A trial build in another folder (N1DECK_DIR) does not ask for Accessibility.
        let trial = ProcessInfo.processInfo.environment["N1DECK_DIR"] != nil
        if !KeySender.checkAccess(prompt: !trial) { log("Accessibility is not granted yet; the action keys cannot press keys in Claude") }
        claimPad()
        if CommandLine.arguments.contains("--settings") { openSettings() }
        // --settings-png out.png [pane]: draw the settings window to a file and quit (for checking the look).
        if let i = CommandLine.arguments.firstIndex(of: "--settings-png"), i + 1 < CommandLine.arguments.count {
            openSettings()
            if i + 2 < CommandLine.arguments.count, let pane = SettingsModel.Pane(rawValue: CommandLine.arguments[i + 2]) {
                settings?.model.pane = pane
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [self] in
                settings?.snapshot(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
                NSApp.terminate(nil)
            }
        }
    }

    func applicationWillTerminate(_ note: Notification) {
        log("shutting down")
        lockTimer?.invalidate()
        clock?.invalidate()
        refreshTimer?.invalidate()
        configTimer?.invalidate()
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
        menu.addItem(accessLine)
        menu.addItem(.separator())
        let pins = NSMenuItem(title: "Pin to Slot", action: nil, keyEquivalent: "")
        pins.submenu = pinMenu
        menu.addItem(pins)
        menu.addItem(.separator())
        menu.addItem(item("Settings…", #selector(openSettings), ","))
        let orientation = NSMenuItem(title: "Orientation", action: nil, keyEquivalent: "")
        for o in Orientation.allCases {
            let item = NSMenuItem(title: o.title, action: #selector(pickOrientation(_:)), keyEquivalent: "")
            item.representedObject = o.rawValue
            item.target = self
            orientationMenu.addItem(item)
        }
        orientation.submenu = orientationMenu
        menu.addItem(orientation)
        let profiles = NSMenuItem(title: "Profile", action: nil, keyEquivalent: "")
        profiles.submenu = profileMenu
        menu.addItem(profiles)
        menu.addItem(item("Open Log", #selector(openLog), ""))
        menu.addItem(.separator())
        menu.addItem(loginItem)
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
        // Recent sessions, needs-you first; a click opens one.
        for i in sessionItems { menu.removeItem(i) }
        sessionItems = []
        let recent = sessions.recent(limit: 10)
        var at = menu.index(of: accessLine) + 1
        if !recent.isEmpty {
            let sep = NSMenuItem.separator()
            menu.insertItem(sep, at: at); at += 1; sessionItems.append(sep)
            for s in recent {
                let item = NSMenuItem(title: String(s.title.prefix(48)), action: #selector(openSession(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = s.key
                item.image = Self.dot(s.state)
                item.toolTip = "\(s.project) · \(s.state.rawValue)"
                menu.insertItem(item, at: at); at += 1
                sessionItems.append(item)
            }
        }
        // Pins: the sessions on the board, checked when pinned.
        pinMenu.removeAllItems()
        for (i, key) in sessions.slots.enumerated() {
            guard let key, let s = sessions.all[key] else { continue }
            let item = NSMenuItem(title: "\(i + 1). \(s.title.prefix(40))", action: #selector(togglePin(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = key
            item.state = sessions.pinned[key] != nil ? .on : .off
            pinMenu.addItem(item)
        }
        if pinMenu.items.isEmpty { pinMenu.addItem(NSMenuItem(title: "No sessions on the board", action: nil, keyEquivalent: "")) }
        problemLine.title = configs.problem ?? ""
        problemLine.isHidden = configs.problem == nil
        accessLine.isHidden = KeySender.checkAccess(prompt: false)
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        profileMenu.removeAllItems()
        for p in configs.document.profiles {
            let item = NSMenuItem(title: p.name, action: #selector(pickProfile(_:)), keyEquivalent: "")
            item.representedObject = p.name
            item.target = self
            item.state = p.name == configs.device.profile ? .on : .off
            profileMenu.addItem(item)
        }
        for i in orientationMenu.items {
            i.state = (i.representedObject as? String) == configs.device.orientation.rawValue ? .on : .off
        }
    }

    @objc private func pickOrientation(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let o = Orientation(rawValue: raw) else { return }
        do {
            try configs.updateDevice { $0.orientation = o }
            log("orientation -> \(o.rawValue)")
        } catch {
            log("orientation: \(error)")
        }
    }

    @objc private func openSession(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String, let s = sessions.all[key] else { return }
        runner.run(deck.open(s))
    }

    @objc private func togglePin(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        sessions.setPinned(key, sessions.pinned[key] == nil)
        log("\(sessions.pinned[key] == nil ? "unpinned" : "pinned") \(key)")
        paint()
    }

    /// A small dot in the session's state colour.
    static func dot(_ state: SessionState) -> NSImage {
        let hex = Faces.color(state)
        let v = Int(hex.dropFirst(), radix: 16) ?? 0x888888
        let color = NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
        return NSImage(size: NSSize(width: 10, height: 10), flipped: false) { r in
            color.setFill(); NSBezierPath(ovalIn: r.insetBy(dx: 1, dy: 1)).fill(); return true
        }
    }

    /// The menu bar shows how many sessions need you.
    private func showCount() {
        let n = sessions.needsYouCount
        statusItem.button?.title = n > 0 ? " \(n)" : ""
        statusItem.button?.imagePosition = .imageLeading
        statusItem.length = n > 0 ? NSStatusItem.variableLength : NSStatusItem.squareLength
    }

    @objc private func pickProfile(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        setProfile(name)
    }

    /// Profile and page keys, and the knob's modes.
    private func appAction(_ a: DeckAction) {
        let doc = configs.document
        switch a {
        case .switchProfile(let next):
            setProfile(next ? doc.nextProfile(device: configs.deviceIndex)
                       : (doc.profileIndex(named: DeckDocument.claudeProfile) != nil ? DeckDocument.claudeProfile : doc.profiles[0].name))
        case .stepProfile(let d):
            let i = configs.profileIndex, n = doc.profiles.count
            setProfile(doc.profiles[((i + d) % n + n) % n].name)
        case .switchPage(let d):
            let n = configs.profile.pages.count
            configs.pageIndex = d == 0 ? 0 : ((configs.pageIndex + d) % n + n) % n
            configChanged()
        case .volume(let d):
            deck.volumeLevel = d == 0 ? SystemVolume.toggleMute() : SystemVolume.step(d)
            paint()
        case .brightness(let d):
            try? configs.updateDevice { $0.brightness = min(100, max(0, $0.brightness + 5 * d)) }
        default:
            break
        }
    }

    private func setProfile(_ name: String) {
        do {
            configs.pageIndex = 0
            try configs.updateDevice { $0.profile = name }
            log("profile -> \(name)")
        } catch {
            log("profile: \(error)")
        }
    }

    @objc private func openSettings() {
        if settings == nil {
            let model = SettingsModel(configs: configs, deck: deck) { [weak self] in self?.handle($0) }
            model.previewBrightness = { [weak self] in self?.pad?.connection?.setBrightness($0) }
            model.toggleLogin = { [weak self] in self?.toggleLogin() }
            model.refreshProjects = { [weak self] in
                self?.sessions.refreshProjects()
                self?.refresh()
            }
            model.projectsRefreshedAt = { [weak self] in
                guard let t = self?.sessions.projectsRefreshedAt, t > 0 else { return nil }
                return Date(millis: t)
            }
            model.projects = { [weak self] in self?.sessions.projects.map { ($0.name, $0.title.isEmpty ? $0.name : $0.title) } ?? [] }
            model.pageShown = { [weak self] n in
                guard let self else { return }
                configs.pageIndex = n
                configChanged()
            }
            model.padStatus = statusLine.title
            model.firmware = firmware
            model.readFirmware = { [weak self] in self?.readFirmware() }
            settings = SettingsWindowController(model: model)
        }
        settings?.show()
    }

    /// Start at login through the system's login items. Off until turned on.
    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister(); log("start at login off") }
            else { try service.register(); log("start at login on") }
        } catch {
            log("start at login: \(error.localizedDescription)")
            let alert = NSAlert()
            alert.messageText = "Could not change Start at Login"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    @objc private func openAccessibility() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
    @objc private func openLog() { NSWorkspace.shared.open(DeckPaths.logFile) }

    /// Notifications need the app bundle; a bare trial binary has none.
    static let bundled = Bundle.main.bundleURL.pathExtension == "app"

    /// Switch to the profile a rule names for the app now in front; no rule, no change.
    private func followApp(_ bundleId: String?) {
        guard let bundleId, bundleId != Bundle.main.bundleIdentifier,
              let name = configs.document.profile(forApp: bundleId), name != configs.profile.name else { return }
        log("front app \(bundleId) -> profile \(name)")
        setProfile(name)
    }

    /// Dark while the display sleeps or the Mac is locked; everything redrawn on wake.
    private func setAsleep(_ on: Bool) {
        guard on != asleep else { return }
        asleep = on
        log(on ? "display asleep or locked: pad dark" : "display awake: pad back")
        guard let conn = pad?.connection else { return }
        if on {
            conn.sleepPanel()
        } else {
            let b = Daylight.brightness(configs.document, device: configs.device)
            conn.wakePanel(brightness: b)
            sentBrightness = b
            painter.reset()
            paint()
        }
    }

    /// The device's brightness, or the level for this time of day when dimming at night.
    private func applyBrightness() {
        let b = Daylight.brightness(configs.document, device: configs.device)
        guard !asleep, b != sentBrightness, let conn = pad?.connection else { return }
        conn.setBrightness(b)
        sentBrightness = b
    }

    /// Tell the user about sessions that just started needing them, when they asked for that.
    private func notifyWaits() {
        let waiting = sessions.needsMe(inProject: true) + sessions.needsMe(inProject: false)
        let fresh = watcher.newWaits(waiting)
        // A new wait brings the pad back to the Claude Code profile, and it stays there.
        if !fresh.isEmpty, configs.document.value(SettingSpec.named("jumpToClaude")!) == .bool(true),
           configs.profile.name != DeckDocument.claudeProfile, configs.document.profileIndex(named: DeckDocument.claudeProfile) != nil {
            setProfile(DeckDocument.claudeProfile)
        }
        guard Self.bundled, configs.document.value(SettingSpec.named("notify")!) == .bool(true) else { return }
        for s in fresh {
            let content = UNMutableNotificationContent()
            content.title = s.state == .error ? "A session hit an error" : "A session needs you"
            content.body = s.detail.isEmpty ? s.title : "\(s.title): \(s.detail)"
            content.subtitle = s.project
            content.userInfo = ["key": s.key]
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "\(s.key)@\(s.since)", content: content, trigger: nil))
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler done: @escaping () -> Void) {
        let key = response.notification.request.content.userInfo["key"] as? String
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                if let key, let s = self.sessions.all[key] { self.runner.run(self.deck.open(s)) }
            }
        }
        done()
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .sound])
    }

    /// The firmware version, read once per connection when the health pane asks for it.
    private func readFirmware() {
        guard firmware.isEmpty, let pad, pad.connection != nil else { return }
        pad.readFirmware { [weak self] text in
            guard let self else { return }
            firmware = text.isEmpty ? "no version text" : text
            settings?.model.firmware = firmware
            log("firmware: \(firmware)")
        }
    }

    /// The config changed (an edit, an undo or a hand edit): apply it everywhere and redraw.
    private func configChanged() {
        let config = configs.config
        deck.apply(config: config)
        deck.profileName = configs.profile.name
        let doc = configs.document
        Faces.setStatusColors(doc.statusColors)
        let bands = doc.value(SettingSpec.named("projectColors")!) == .bool(true)
        deck.projectBand = { bands && !$0.isEmpty ? doc.projectColor($0) : nil }
        deck.profilePage = (configs.pageIndex, configs.profile.pages.count)
        if configs.page.knob == .volume || configs.page.strip.contains(.knob) { deck.volumeLevel = SystemVolume.level() }
        sessions.setConfig(SessionConfig(config))
        deck.setKeyMap(configs.keyMap)
        sentBrightness = nil
        applyBrightness()
        if Self.bundled, configs.document.value(SettingSpec.named("notify")!) == .bool(true), !askedToNotify {
            askedToNotify = true
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { [log] ok, _ in log("notifications \(ok ? "allowed" : "not allowed")") }
        }
        painter.reset()
        paint()
        settings?.model.configChanged()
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
        pad.onEvents = { [weak self] events in self?.handle(events) }
        self.pad = pad
        pad.start()
        // Animation (working dots, blinking picks) and the session list.
        clock = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.deck.tick += 1
                self.runner.run(self.deck.due())
                self.paint()
            }
        }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    /// Read the session files off the main thread, then update the board.
    private func refresh() {
        guard !refreshing else { return }
        refreshing = true
        let cfg = sessions.cfg
        refreshQueue.async { [source] in
            let snap = source.snapshot(cfg)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.sessions.apply(snap)
                    self.refreshing = false
                    self.showCount()
                    self.notifyWaits()
                    self.paint()
                }
            }
        }
    }

    // MARK: input

    /// Events from the pad or from the settings window's on-screen pad.
    func handle(_ events: [PadProtocol.Event]) {
        runner.run(input.handle(events))
        paint()
        if events.contains(where: { if case .key(_, false) = $0 { return true }; return false }) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { self.refresh() }
        }
    }

    private func ready(_ conn: PadConnection) {
        let config = configs.config
        deck.apply(config: config)
        conn.open(config: config)
        sentBrightness = config.brightness
        applyBrightness()
        if asleep { conn.sleepPanel() }
        painter.reset()
        paint()
        log("deck ready: \(conn.profile.keyCount) keys at \(conn.profile.keyPx)px, \(configs.device.orientation.rawValue)")
    }

    private func paint() {
        if settings?.window?.isVisible == true { settings?.model.refresh() }
        guard !asleep, let conn = pad?.connection else { return }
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
        settings?.model.padStatus = text
        if case .connected = s {} else { firmware = ""; settings?.model.firmware = "" }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: text)
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.toolTip = "N1 Deck: \(text)"
    }
}
