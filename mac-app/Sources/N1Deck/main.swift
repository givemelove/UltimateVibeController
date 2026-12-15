import AppKit
import DeckKit

// N1Deck --preview out.png draws the pad as you see it and exits, without touching the pad.
if let i = CommandLine.arguments.firstIndex(of: "--preview"), i + 1 < CommandLine.arguments.count {
    let config = DeckConfig.load()
    let profile = DeviceProfile.n1(config: config)
    let layouts = LayoutStore(config: config, profile: profile)
    let cfg = SessionConfig(config)
    let store = SessionStore(cfg: cfg, persist: false)
    store.apply(SessionSource().snapshot(cfg))
    let deck = DeckController(keyMap: layouts.keyMap, config: config, store: store, profile: profile)
    guard let image = PadPreview.image(deck, orientation: layouts.layout.orientation) else { exit(1) }
    try PadPreview.writePNG(image, to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
    exit(0)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)

    // launchctl, logout and kill send SIGTERM: quit normally so the pad gets its goodbye.
    signal(SIGTERM, SIG_IGN)
    let term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
    term.setEventHandler { NSApp.terminate(nil) }
    term.resume()

    app.run()
}
