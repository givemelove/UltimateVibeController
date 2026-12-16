import AppKit
import DeckKit

// N1Deck --preview out.png draws the pad as you see it and exits, without touching the pad.
if let i = CommandLine.arguments.firstIndex(of: "--preview"), i + 1 < CommandLine.arguments.count {
    let configs = ConfigStore()
    let cfg = SessionConfig(configs.config)
    let store = SessionStore(cfg: cfg, persist: false)
    store.apply(SessionSource().snapshot(cfg))
    let deck = DeckController(keyMap: configs.keyMap, config: configs.config, store: store, profile: configs.hardware)
    deck.imagesDir = configs.imagesURL
    guard let image = PadPreview.image(deck, orientation: configs.device.orientation) else { exit(1) }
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
