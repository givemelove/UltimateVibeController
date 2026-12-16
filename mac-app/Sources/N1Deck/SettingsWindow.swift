// The settings window: the pad drawn to scale with its live faces, an inspector for the
// selected control, and panes for the rest of the settings. SwiftUI inside the AppKit app.
import AppKit
@preconcurrency import DeckKit
import SwiftUI

/// What the window shows, kept in step with the deck by the app.
@MainActor
final class SettingsModel: ObservableObject {
    let configs: ConfigStore
    let deck: DeckController
    let editor: PadEditor
    /// Sends events from the on-screen pad into the app's input path.
    let send: ([PadProtocol.Event]) -> Void

    @Published var pane: Pane = .pad
    @Published private(set) var faces: [Control: CGImage] = [:]
    /// The last refused edit, shown until the next edit.
    @Published var refusal: String?
    /// Bumped when the config changes, so views re-read it.
    @Published private(set) var revision = 0
    /// The pad as the menu bar shows it, and its firmware once read.
    @Published var padStatus = ""
    @Published var firmware = ""
    /// Set by the app: change the pad's brightness without saving (while a slider drags).
    var previewBrightness: (Int) -> Void = { _ in }
    var toggleLogin: () -> Void = {}
    /// Set by the app: show a page of the active profile on the pad.
    var pageShown: (Int) -> Void = { _ in }

    func showPage(_ n: Int) {
        pageShown(n)
        objectWillChange.send()
    }
    var readFirmware: () -> Void = {}
    /// Set by the app: the recent projects, as folder name (the colour's key) and shown name.
    var projects: () -> [(name: String, title: String)] = { [] }
    /// Set by the app: rebuild the project list now, and when it was last rebuilt.
    var refreshProjects: () -> Void = {}
    var projectsRefreshedAt: () -> Date? = { nil }
    private var shown: [Control: String] = [:]

    init(configs: ConfigStore, deck: DeckController, send: @escaping ([PadProtocol.Event]) -> Void) {
        self.configs = configs
        self.deck = deck
        self.editor = PadEditor(store: configs)
        self.send = send
    }

    enum Pane: String, CaseIterable, Identifiable {
        case pad = "Pad"
        case general = "General"
        case sessions = "Sessions"
        case voice = "Voice and effort"
        case shortcuts = "Shortcuts"
        case apps = "Follow apps"
        case health = "Setup and health"
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .pad: return "square.grid.3x3"
            case .general: return "gearshape"
            case .sessions: return "rectangle.stack"
            case .voice: return "mic"
            case .shortcuts: return "command"
            case .apps: return "macwindow.on.rectangle"
            case .health: return "stethoscope"
            }
        }
    }

    /// Redraw any face that changed since the window last drew it.
    func refresh() {
        let p = deck.profile
        func update(_ c: Control, _ svg: String, _ px: Int) {
            guard shown[c] != svg, let img = FaceRasterizer.image(svg, px: px * 2) else { return }
            shown[c] = svg
            faces[c] = img
        }
        for i in 0..<deck.keyMap.keys.count { update(.key(i), deck.face(forKey: i), p.keyPx) }
        for i in 0..<p.stripCount { update(.strip(i), deck.face(forStrip: i), p.stripPx) }
    }

    func configChanged() {
        revision += 1
        refresh()
    }

    /// Set a control to an action from the palette (a click on a tile, or a tile dropped on the pad).
    func apply(_ pick: ActionChoice, to c: Control) {
        editor.selection = c
        guard ActionChoice.all(for: editor.actions(for: c)).contains(pick) else {
            refusal = "\(pick.title) does nothing on \(c.title.lowercased())."
            NSSound.beep()
            objectWillChange.send()
            return
        }
        switch pick {
        case .action(let a): edit { try editor.setAction(a) }
        case .general(.script):
            let panel = NSOpenPanel()
            panel.message = "Choose an executable or AppleScript file"
            NSApp.activate(ignoringOtherApps: true)
            guard panel.runModal() == .OK, let path = panel.url?.path else { objectWillChange.send(); return }
            edit { try editor.setCommand(.script(path)) }
        case .general(let k): edit { try editor.setCommand(k.starter) }
        case .claudeProject:
            // Start with a project this Mac knows; paste another project's link to change it.
            let id = ClaudeProjects.known().first ?? ""
            edit { try editor.setCommand(.open("claude://code/project/\(id)")) }
        }
    }

    /// Run an edit, keeping its refusal for the window to show.
    func edit(_ change: () throws -> Void) {
        do {
            try change()
            refusal = nil
        } catch {
            refusal = "\(error)"
            NSSound.beep()
        }
        objectWillChange.send()
    }
}

@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    let model: SettingsModel

    init(model: SettingsModel) {
        self.model = model
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 680),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "N1 Deck Settings"
        window.contentViewController = NSHostingController(rootView: SettingsView(model: model))
        window.setContentSize(NSSize(width: 1100, height: 680))
        window.minSize = NSSize(width: 760, height: 480)
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
        window.delegate = self
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// The window's content as a PNG.
    func snapshot(to url: URL) {
        guard let view = window?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    func show() {
        model.refresh()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        NavigationSplitView {
            List(SettingsModel.Pane.allCases, selection: Binding(get: { model.pane }, set: { model.pane = $0 ?? .pad })) { pane in
                Label(pane.rawValue, systemImage: pane.symbol).tag(pane)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 180)
        } detail: {
            VStack(spacing: 0) {
                if let problem = model.configs.problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(.orange.opacity(0.12))
                }
                switch model.pane {
                case .pad: PadPane(model: model)
                case .general: GeneralPane(model: model)
                case .sessions: SettingsPane(model: model, groups: ["sessions"])
                case .voice: SettingsPane(model: model, groups: ["voice", "effort"])
                case .shortcuts: ShortcutsPane(model: model)
                case .apps: AppRulesPane(model: model)
                case .health: HealthPane(model: model)
                }
            }
            .toolbar {
                ToolbarItemGroup {
                    Button { model.edit { model.configs.undo() } } label: { Image(systemName: "arrow.uturn.backward") }
                        .keyboardShortcut("z").disabled(!model.configs.canUndo).help("Undo")
                    Button { model.edit { model.configs.redo() } } label: { Image(systemName: "arrow.uturn.forward") }
                        .keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!model.configs.canRedo).help("Redo")
                }
            }
        }
    }
}

// MARK: the pad pane

struct PadPane: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 12) {
                HStack(spacing: 24) { ProfileBar(model: model); PageBar(model: model); Spacer() }
                HStack {
                    Picker("", selection: Binding(get: { model.editor.mode }, set: { model.editor.mode = $0; model.objectWillChange.send() })) {
                        Text("Edit").tag(PadEditor.Mode.edit)
                        Text("Press").tag(PadEditor.Mode.press)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 160)
                    Text(model.editor.mode == .edit
                         ? "Click to select. Drag a key onto another to swap."
                         : "Click to press, hold to hold. Scroll over the knob to turn it.")
                        .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                    TurnBar(model: model)
                }
                PadCanvas(model: model)
            }
            .padding(16)
            Divider()
            Inspector(model: model)
                .frame(width: 300)
        }
    }
}

/// The pad drawn from its geometry, turned the way it sits, with the live faces.
struct PadCanvas: View {
    @ObservedObject var model: SettingsModel
    @State private var dragStart: CGPoint?
    @State private var pressed: Control?
    @State private var hover: CGPoint?
    @State private var scrollMonitor: Any?
    @State private var scrolled: CGFloat = 0

    /// The body's colours for each pad colour. The screens are black on every pad.
    struct Palette {
        let body, well, knob, round, legend, edge: Color
        static func of(_ color: String) -> Palette {
            func c(_ hex: Int) -> Color { Color(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
            if color == "white" {
                return Palette(body: c(0xe9e9e6), well: c(0xd6d6d3), knob: c(0xdededb), round: c(0xdcdcd9), legend: c(0x6b6e72), edge: .black.opacity(0.12))
            }
            return Palette(body: c(0x26282a), well: c(0x18191a), knob: c(0x303233), round: c(0x202222), legend: c(0x8a8d91), edge: .white.opacity(0.12))
        }
    }

    /// Millimetres to points for a view of this size: scale and offset that centre the pad.
    struct Fit {
        let scale: CGFloat, origin: CGPoint
        init(_ size: CGSize, _ seen: CGSize) {
            scale = min(size.width / seen.width, size.height / seen.height) * 0.96
            origin = CGPoint(x: (size.width - seen.width * scale) / 2, y: (size.height - seen.height * scale) / 2)
        }
        func rect(_ r: CGRect) -> CGRect {
            CGRect(x: origin.x + r.minX * scale, y: origin.y + r.minY * scale, width: r.width * scale, height: r.height * scale)
        }
        func mm(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - origin.x) / scale, y: (p.y - origin.y) / scale) }
    }

    var body: some View {
        GeometryReader { proxy in
            let g = model.editor.geometry
            let o = model.editor.orientation
            let fit = Fit(proxy.size, g.seenSize(o))
            Canvas { ctx, _ in draw(ctx, g, o, fit) }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { v in began(v.startLocation, fit) }
                    .onEnded { v in ended(v.startLocation, v.location, fit) })
                .dropDestination(for: String.self) { items, p in
                    guard model.editor.mode == .edit, let pick = items.first.flatMap(ActionChoice.init(id:)),
                          let c = model.editor.control(at: fit.mm(p)), c.kind == .key || c.kind == .round else { return false }
                    model.apply(pick, to: c)
                    return true
                }
                .onContinuousHover { phase in
                    if case .active(let p) = phase { hover = fit.mm(p) } else { hover = nil }
                }
                .onAppear { installScroll() }
                .onDisappear { removeScroll() }
        }
    }

    // MARK: drawing

    func draw(_ ctx: GraphicsContext, _ g: PadGeometry, _ o: Orientation, _ fit: Fit) {
        let pal = Palette.of(model.configs.device.color)
        let seen = g.seenSize(o)
        let bodyRect = fit.rect(CGRect(origin: .zero, size: seen))
        ctx.fill(Path(roundedRect: bodyRect, cornerRadius: g.cornerRadius * fit.scale), with: .color(pal.body))
        ctx.stroke(Path(roundedRect: bodyRect, cornerRadius: g.cornerRadius * fit.scale), with: .color(pal.edge), lineWidth: 1)
        ctx.fill(Path(roundedRect: fit.rect(g.seen(g.strip, o)), cornerRadius: 1.5 * fit.scale), with: .color(.black))

        let editing = model.editor.mode == .edit
        let selected = editing ? model.editor.selection : nil
        for c in g.controls {
            guard let area = g.rect(c) else { continue }
            let r = fit.rect(g.seen(area, o))
            switch c.kind {
            case .key:
                let cap = Path(roundedRect: r, cornerRadius: g.capRadius * fit.scale)
                ctx.fill(cap, with: .color(pal.well))
                ctx.stroke(cap, with: .color(pal.edge), lineWidth: 1)
                if let s = g.screen(c) { face(ctx, c, fit.rect(g.seen(s, o))) }
            case .strip:
                face(ctx, c, r)
            case .round:
                ctx.fill(Path(ellipseIn: r), with: .color(pal.round))
                ctx.stroke(Path(ellipseIn: r), with: .color(pal.edge), lineWidth: 1)
                label(ctx, model.editor.binding(c).action.title, in: r, size: max(8, r.width * 0.2), pal.legend)
            case .knob:
                ctx.fill(Path(ellipseIn: r), with: .color(pal.knob))
                ctx.stroke(Path(ellipseIn: r), with: .color(pal.edge), lineWidth: 1)
                ctx.stroke(Path(ellipseIn: r.insetBy(dx: r.width * 0.12, dy: r.height * 0.12)), with: .color(pal.edge), lineWidth: 1)
                label(ctx, model.editor.binding(c).action.title, in: r, size: max(8, r.width * 0.15), pal.legend)
            }
            if pressed == c {
                ctx.fill(shape(c, r.insetBy(dx: -2, dy: -2), g, fit), with: .color(.white.opacity(0.25)))
            }
            if selected == c {
                ctx.stroke(shape(c, r.insetBy(dx: -3, dy: -3), g, fit), with: .color(.accentColor), lineWidth: 3)
            }
        }
    }

    func shape(_ c: Control, _ r: CGRect, _ g: PadGeometry, _ fit: Fit) -> Path {
        c.kind == .round || c.kind == .knob ? Path(ellipseIn: r) : Path(roundedRect: r, cornerRadius: g.capRadius * fit.scale + 3)
    }

    func face(_ ctx: GraphicsContext, _ c: Control, _ r: CGRect) {
        guard let img = model.faces[c] else { return }
        ctx.draw(Image(decorative: img, scale: 1), in: r)
    }

    func label(_ ctx: GraphicsContext, _ text: String, in r: CGRect, size: CGFloat, _ color: Color) {
        ctx.draw(Text(text).font(.system(size: size, weight: .medium)).foregroundColor(color), at: CGPoint(x: r.midX, y: r.midY))
    }

    // MARK: mouse

    func began(_ p: CGPoint, _ fit: Fit) {
        guard dragStart == nil else { return }
        dragStart = p
        guard model.editor.mode == .press, let c = model.editor.control(at: fit.mm(p)) else { return }
        pressed = c
        model.send(model.editor.events(c, down: true))
    }

    func ended(_ start: CGPoint, _ end: CGPoint, _ fit: Fit) {
        dragStart = nil
        if model.editor.mode == .press {
            if let c = pressed { model.send(model.editor.events(c, down: false)) }
            pressed = nil
            return
        }
        if hypot(end.x - start.x, end.y - start.y) < 4 {
            model.editor.select(at: fit.mm(start))
            model.refusal = nil
            model.objectWillChange.send()
        } else {
            model.edit { try model.editor.drag(from: fit.mm(start), to: fit.mm(end)) }
        }
    }

    /// Scrolling over the knob in press mode turns it, one detent per step.
    func installScroll() {
        guard scrollMonitor == nil else { return }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { e in
            MainActor.assumeIsolated {
                guard model.editor.mode == .press, let p = hover, model.editor.control(at: p) == .knob else { return }
                scrolled += e.hasPreciseScrollingDeltas ? e.scrollingDeltaY / 12 : e.scrollingDeltaY
                while abs(scrolled) >= 1 {
                    let step = scrolled > 0 ? 1 : -1
                    scrolled -= CGFloat(step)
                    model.send([.knob(delta: step)])
                }
            }
            return e
        }
    }

    func removeScroll() {
        if let m = scrollMonitor { NSEvent.removeMonitor(m) }
        scrollMonitor = nil
    }
}

// MARK: the inspector

struct Inspector: View {
    @ObservedObject var model: SettingsModel

    func pickScript() -> String? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.message = "Choose an executable or AppleScript file"
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK ? panel.url?.path : nil
    }

    func choice(_ spec: KeySpec) -> ActionChoice {
        if case .open(let link)? = spec.command, link.hasPrefix("claude://code/project/") { return .claudeProject }
        return spec.action == .custom ? .general(spec.command?.kind ?? .shortcut) : .action(spec.action)
    }

    var body: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 14) {
            if let c = model.editor.selection {
                let spec = model.editor.binding(c)
                Text(c.title).font(.title2.weight(.semibold))
                Text(where_(c)).font(.callout).foregroundStyle(.secondary)
                Divider()
                Text(c.kind == .strip ? "What it shows" : c.kind == .knob ? "What the knob does"
                     : model.editor.takesHold(c) ? "When tapped" : "What it does").font(.headline)
                ActionPalette(model: model, choices: ActionChoice.all(for: model.editor.actions(for: c)), selected: choice(spec)) { pick in
                    model.apply(pick, to: c)
                }
                if spec.action == .custom, let command = spec.command {
                    CommandEditor(model: model, command: command) { new in model.edit { try model.editor.setCommand(new) } }
                } else {
                    Text(spec.action.summary(on: c.kind)).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let name = spec.action.shortcutName, c.kind == .key || c.kind == .round {
                    Divider()
                    Text("Keys it presses").font(.headline)
                    shortcutRow(c, spec, name)
                }
                if c.kind == .key, spec.action != .slot {
                    Divider()
                    Text("What the key shows").font(.headline)
                    FaceEditor(model: model, face: spec.face)
                }
                if model.editor.takesHold(c) {
                    Divider()
                    Text("When held (longer than 0.7 s)").font(.headline)
                    Picker("", selection: Binding(get: { spec.hold?.kind }, set: { k in
                        model.edit { try model.editor.setHold(k.map { $0 == .script ? (pickScript().map(Command.script) ?? spec.hold ?? $0.starter) : $0.starter }) }
                    })) {
                        Text(spec.action == .custom || spec.action == .blank ? "Nothing" : "The action's own hold").tag(Command.Kind?.none)
                        ForEach(Command.Kind.allCases.filter { $0 != .wait }, id: \.self) { k in Text(k.title).tag(Command.Kind?.some(k)) }
                    }
                    .labelsHidden()
                    if let hold = spec.hold {
                        CommandEditor(model: model, command: hold) { new in model.edit { try model.editor.setHold(new) } }
                    }
                }
            } else {
                Text("Actions").font(.title2.weight(.semibold))
                Text("Drag an action onto a key or round button. Or click a control on the pad to see and change what it does.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                ActionPalette(model: model, choices: ActionChoice.all(for: Action.allowed(on: .key)), selected: nil) { _ in }
            }
            if let refusal = model.refusal {
                Label(refusal, systemImage: "xmark.octagon.fill").foregroundStyle(.red).font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .padding(16)
        }
    }

    func where_(_ c: Control) -> String {
        switch c.kind {
        case .key: return "Counted row by row from the top left of the pad standing upright, knob at the top right."
        case .round: return "Round buttons are counted in the order the pad reports them."
        case .strip: return "The bar's screens, counted left to right on the upright pad. They show; they do not press."
        case .knob: return "What turning and pressing the knob does on this page."
        }
    }

    @ViewBuilder
    func shortcutRow(_ c: Control, _ spec: KeySpec, _ name: String) -> some View {
        let own = spec.keys
        VStack(alignment: .leading, spacing: 8) {
            if model.editor.takesShortcut(c) {
                ShortcutRecorder(model: model, keys: own ?? model.deck.shortcut(name), custom: own != nil,
                                 record: { keys in model.edit { try model.editor.setShortcut(keys) } },
                                 reset: { model.edit { try model.editor.setShortcut(nil) } })
                Text(own == nil ? "The \(name) shortcut from Shortcuts settings." : "This key's own shortcut.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text(SendKeys.display(model.deck.shortcut(name))).font(.system(.title3, design: .rounded).weight(.medium))
                Text("Round buttons use the \(name) shortcut from Shortcuts settings.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// Shows a shortcut, records a new one from the next key press, and resets it.
struct ShortcutRecorder: View {
    @ObservedObject var model: SettingsModel
    let keys: String
    let custom: Bool
    let record: (String) -> Void
    let reset: () -> Void
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 8) {
            Text(recording ? "Press the shortcut…" : SendKeys.display(keys))
                .font(.system(.body, design: .rounded).weight(.medium))
                .frame(minWidth: 120, alignment: .leading)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 6).fill(recording ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.12)))
            Button(recording ? "Cancel" : "Record") { recording ? stop() : start() }
            if custom { Button("Use default", action: reset) }
        }
        .onDisappear { stop() }
    }

    func start() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            MainActor.assumeIsolated {
                if let keys = SendKeys.record(keyCode: CGKeyCode(e.keyCode), chars: e.charactersIgnoringModifiers ?? "",
                                              flags: CGEventFlags(rawValue: UInt64(e.modifierFlags.rawValue))) {
                    record(keys)
                } else {
                    model.refusal = "That key cannot be sent; try another."
                    NSSound.beep()
                }
                stop()
            }
            return nil
        }
    }

    func stop() {
        recording = false
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
    }
}

// MARK: words for the actions

extension Action {
    var title: String {
        switch self {
        case .slot: return "Session slot"
        case .new: return "New session"
        case .approve: return "Approve"
        case .reject: return "Reject"
        case .stop: return "Stop"
        case .archive: return "Archive"
        case .compact: return "Compact"
        case .model: return "Model"
        case .next: return "Needs you"
        case .project: return "Project"
        case .page: return "Page"
        case .effort: return "Effort"
        case .voice: return "Voice"
        case .blank: return "Nothing"
        case .custom: return "General action"
        case .profile: return "Profile"
        case .nextPage: return "Next page"
        case .volume: return "Volume"
        case .brightness: return "Pad brightness"
        case .knob: return "Knob"
        case .board: return "Board counts"
        }
    }

    func summary(on kind: Control.Kind) -> String {
        if kind == .knob {
            switch self {
            case .volume: return "Turn to change the Mac's volume, press to mute."
            case .brightness: return "Turn to change the pad's brightness."
            case .nextPage: return "Turn to move through this profile's pages, press for the first."
            case .profile: return "Turn to move through the profiles, press for Claude Code."
            default: return "Turn to pick the effort level; it applies after a pause or on a press."
            }
        }
        if kind == .strip {
            switch self {
            case .knob: return "Shows what the knob does and its value."
            case .board: return "Counts the sessions on the board that are working, waiting on you and done."
            case .voice: return "Shows whether dictation is on."
            case .stop: return "Shows the Stop button's label."
            case .effort: return "Shows the effort level and the knob's pick."
            default: return "Shows nothing."
            }
        }
        switch self {
        case .slot: return "Shows a session from the board. Press to open it, hold to hide it."
        case .new: return "Starts a new Code session, in the chosen project when there is one."
        case .approve: return "Approves the permission card in Claude."
        case .reject: return "Rejects the permission card. Hold to clear the message box. Cancels dictation while it runs."
        case .stop: return "Stops Claude's turn. Cancels dictation while it runs."
        case .archive: return "Archives the open session."
        case .compact: return "Types /compact. Hold for /code-review."
        case .model: return "Cycles the open session's model. Hold for Opus."
        case .next: return "Opens the next session that needs you, longest wait first."
        case .project: return "Cycles the projects shown on the board. Hold to show all."
        case .page: return "Shows the next page of sessions."
        case .effort: return kind == .knob ? "Turn to pick the effort level; it applies after a pause or on a press." : "Applies the effort level the knob picked."
        case .voice: return "Starts dictation. Press again to send, hold to send with more time."
        case .blank: return "Does nothing."
        case .custom: return "Runs the general action below."
        case .profile: return "Switches to the next profile. Hold to go back to Claude Code."
        case .nextPage: return "Shows this profile's next page. Hold for the first page."
        case .volume, .brightness, .knob: return "Only the knob does this."
        case .board: return "Only a bar region shows this."
        }
    }
}
