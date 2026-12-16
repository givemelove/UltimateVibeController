// The inspector's forms for general actions: shortcut, text, open, Shortcuts, script and
// sequence. Text fields save when you press Return or leave the field, so each edit is one undo step.
import AppKit
@preconcurrency import DeckKit
import SwiftUI

extension Command.Kind {
    var title: String {
        switch self {
        case .shortcut: return "Press a shortcut"
        case .text: return "Type text"
        case .open: return "Open an app, URL or folder"
        case .shortcuts: return "Run a Shortcuts shortcut"
        case .script: return "Run a script"
        case .sequence: return "Run a sequence"
        case .wait: return "Wait"
        }
    }

    /// A command of this kind that is valid as it stands, to start editing from.
    var starter: Command {
        switch self {
        case .shortcut: return .shortcut("{ENTER}", to: .claude)
        case .text: return .text("/", enter: false, to: .claude)
        case .open: return .open("https://claude.ai")
        case .shortcuts: return .shortcuts("My Shortcut")
        case .script: return .script("/usr/bin/true")
        case .sequence: return .sequence([.text("/compact", enter: true, to: .claude)])
        case .wait: return .wait(500)
        }
    }
}

/// Edits one command. Changes go out through change; the caller saves them.
struct CommandEditor: View {
    @ObservedObject var model: SettingsModel
    let command: Command
    var inSequence = false
    let change: (Command) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch command {
            case .shortcut(let keys, let to):
                ShortcutRecorder(model: model, keys: keys, custom: false, record: { change(.shortcut($0, to: to)) }, reset: {})
                target(to) { change(.shortcut(keys, to: $0)) }
            case .text(let text, let enter, let to):
                CommitField(placeholder: "Text or a saved prompt", text: text, multiline: true) { change(.text($0, enter: enter, to: to)) }
                Toggle("Press Enter after it", isOn: Binding(get: { enter }, set: { change(.text(text, enter: $0, to: to)) }))
                target(to) { change(.text(text, enter: enter, to: $0)) }
            case .open(let item) where item.hasPrefix("claude://code/project/"):
                CommitField(placeholder: "Paste the project's link", text: item) { t in
                    if let link = ClaudeProjects.link(from: t) { change(.open(link)) } else { model.refusal = "That is not a Claude project link." }
                }
                Text("Opens the project's chat in the Claude app. Paste a project's link from the Claude app to point at another one.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            case .open(let item):
                CommitField(placeholder: "https://… or a path", text: item) { change(.open($0)) }
                Button("Choose an App or Folder…") {
                    if let path = pick(apps: true) { change(.open(path)) }
                }
            case .shortcuts(let name):
                CommitField(placeholder: "Shortcut name, as in the Shortcuts app", text: name) { change(.shortcuts($0)) }
            case .script(let path):
                Text(path).font(.callout.monospaced()).lineLimit(2).truncationMode(.middle)
                if !FileManager.default.fileExists(atPath: path) {
                    Label("The file is not there.", systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.caption)
                }
                Button("Choose a Script…") { if let p = pick(apps: false) { change(.script(p)) } }
                Text("An executable or AppleScript file. It runs with no arguments, stops after 30 seconds, and its output goes to the log.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            case .wait(let ms):
                CommitField(placeholder: "ms", text: SettingRowFormat.number(ms)) { t in
                    if let n = Double(t) { change(.wait(n)) } else { model.refusal = "A wait is a number of milliseconds." }
                }
            case .sequence(let steps):
                SequenceEditor(model: model, steps: steps) { change(.sequence($0)) }
            }
        }
    }

    func target(_ to: Target, _ set: @escaping (Target) -> Void) -> some View {
        HStack {
            Text("To").foregroundStyle(.secondary)
            Picker("", selection: Binding(get: { to }, set: set)) {
                Text("Claude").tag(Target.claude)
                Text("App in front").tag(Target.front)
            }
            .pickerStyle(.segmented).labelsHidden()
        }
    }

    func pick(apps: Bool) -> String? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = apps
        panel.allowsMultipleSelection = false
        if apps { panel.directoryURL = URL(fileURLWithPath: "/Applications") }
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK ? panel.url?.path : nil
    }
}

/// The steps of a sequence: each one editable, with add, remove and move up.
struct SequenceEditor: View {
    @ObservedObject var model: SettingsModel
    let steps: [Command]
    let change: ([Command]) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("\(i + 1)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        Picker("", selection: Binding(get: { step.kind }, set: { k in replace(i, k.starter) })) {
                            ForEach(Command.Kind.allCases.filter { $0 != .sequence }, id: \.self) { Text($0.title).tag($0) }
                        }
                        .labelsHidden()
                        Button { move(i) } label: { Image(systemName: "arrow.up") }.buttonStyle(.borderless).disabled(i == 0)
                        Button { remove(i) } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless).disabled(steps.count == 1)
                    }
                    CommandEditor(model: model, command: step, inSequence: true) { replace(i, $0) }
                        .padding(.leading, 16)
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.07)))
            }
            Button("Add Step") { change(steps + [.wait(500)]) }.disabled(steps.count >= Command.maxSteps)
        }
    }

    func replace(_ i: Int, _ c: Command) { var s = steps; s[i] = c; change(s) }
    func remove(_ i: Int) { var s = steps; s.remove(at: i); change(s) }
    func move(_ i: Int) { var s = steps; s.swapAt(i, i - 1); change(s) }
}

/// A text field that hands its text over on Return or when it loses focus.
struct CommitField: View {
    let placeholder: String
    let text: String
    var multiline = false
    let commit: (String) -> Void
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(placeholder, text: $draft, axis: multiline ? .vertical : .horizontal)
            .lineLimit(multiline ? 1...4 : 1...1)
            .textFieldStyle(.roundedBorder)
            .focused($focused)
            .onAppear { draft = text }
            .onChange(of: text) { if !focused { draft = text } }
            .onSubmit { if draft != text { commit(draft) } }
            .onChange(of: focused) { if !focused, draft != text { commit(draft) } }
    }
}

/// A key's own face: the action's face, a system symbol or an image, with a label and a colour.
struct FaceEditor: View {
    @ObservedObject var model: SettingsModel
    let face: KeyFace?

    static let symbols = [
        "star.fill", "bolt.fill", "heart.fill", "flag.fill", "bookmark.fill", "tag.fill", "bell.fill", "gearshape.fill",
        "terminal.fill", "chevron.left.forwardslash.chevron.right", "hammer.fill", "wrench.and.screwdriver.fill", "ant.fill",
        "doc.text.fill", "folder.fill", "tray.full.fill", "paperplane.fill", "envelope.fill", "calendar", "clock.fill",
        "globe", "link", "safari.fill", "music.note", "speaker.wave.2.fill", "mic.fill", "video.fill", "camera.fill",
        "play.fill", "pause.fill", "stop.fill", "forward.fill", "backward.fill", "arrow.clockwise", "checkmark.seal.fill",
        "xmark.octagon.fill", "lightbulb.fill", "sparkles", "brain.head.profile", "cup.and.saucer.fill",
    ]

    enum Kind: Hashable { case action, symbol, image }

    var kind: Kind { face == nil ? .action : face?.image != nil ? .image : .symbol }

    func set(_ f: KeyFace?) { model.edit { try model.editor.setFace(f) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("", selection: Binding(get: { kind }, set: { k in
                switch k {
                case .action: set(nil)
                case .symbol: set(KeyFace(symbol: "star.fill", label: face?.label ?? "", color: face?.color ?? "#f5b014"))
                case .image: chooseImage()
                }
            })) {
                Text("The action's face").tag(Kind.action)
                Text("Symbol").tag(Kind.symbol)
                Text("Image").tag(Kind.image)
            }
            .labelsHidden()
            if let face {
                if face.image == nil {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(28), spacing: 4), count: 8), spacing: 4) {
                        ForEach(Self.symbols, id: \.self) { name in
                            Button { var f = face; f.symbol = name; set(f) } label: {
                                Image(systemName: name).frame(width: 26, height: 26)
                                    .background(RoundedRectangle(cornerRadius: 5).fill(face.symbol == name ? Color.accentColor.opacity(0.25) : .clear))
                            }
                            .buttonStyle(.plain).help(name)
                        }
                    }
                    CommitField(placeholder: "Any SF Symbol name", text: face.symbol ?? "") { var f = face; f.symbol = $0; set(f) }
                    ColorPicker("Colour", selection: Binding(get: { Color(nsColor: FaceArtColor.ns(face.color)) }, set: { c in
                        var f = face; f.color = FaceArtColor.hex(NSColor(c)); set(f)
                    }), supportsOpacity: false)
                } else {
                    HStack {
                        Text(face.image ?? "").font(.caption.monospaced()).lineLimit(1).truncationMode(.middle)
                        Button("Choose…") { chooseImage() }
                    }
                }
                CommitField(placeholder: "Label (optional)", text: face.label) { var f = face; f.label = $0; set(f) }
            }
        }
    }

    func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .heic, .tiff, .gif]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.edit {
            let name = try model.editor.importImage(url)
            try model.editor.setFace(KeyFace(image: name, label: face?.label ?? "", color: face?.color ?? "#e6e7eb"))
        }
    }
}

enum FaceArtColor {
    static func ns(_ hex: String) -> NSColor {
        let v = Int(hex.dropFirst(), radix: 16) ?? 0xe6e7eb
        return NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
    static func hex(_ c: NSColor) -> String {
        let s = c.usingColorSpace(.sRGB) ?? c
        return String(format: "#%02x%02x%02x", Int(s.redComponent * 255), Int(s.greenComponent * 255), Int(s.blueComponent * 255))
    }
}

/// The profile list above the drawn pad: pick one, or make, copy, rename, reset and delete.
struct ProfileBar: View {
    @ObservedObject var model: SettingsModel
    @State private var renaming = false
    @State private var newName = ""

    var configs: ConfigStore { model.configs }
    var current: String { configs.device.profile }

    var body: some View {
        HStack(spacing: 8) {
            Text("Profile").foregroundStyle(.secondary)
            Picker("", selection: Binding(get: { current }, set: { name in
                configs.pageIndex = 0
                model.edit { try configs.updateDevice { $0.profile = name } }
            })) {
                ForEach(configs.document.profiles, id: \.name) { Text($0.name).tag($0.name) }
            }
            .labelsHidden().frame(width: 180)
            Menu {
                Button("New Profile") { model.edit { let d = configs.deviceIndex; try configs.update { $0.newProfile(device: d, base: configs.base) } } }
                Button("Duplicate") { model.edit { let d = configs.deviceIndex; try configs.update { $0.duplicateProfile(current, device: d) } } }
                Button("Rename…") { newName = current; renaming = true }
                Divider()
                Button("Export…") { export() }
                Button("Import…") { importFile() }
                Divider()
                Button(current == DeckDocument.claudeProfile ? "Reset to the Claude Code Layout" : "Reset to Blank") {
                    model.edit { let o = configs.device.orientation; try configs.update { $0.resetProfile(current, orientation: o, base: configs.base) } }
                }
                Button("Delete", role: .destructive) {
                    model.edit {
                        var doc = configs.document
                        try doc.deleteProfile(current)
                        try configs.update { $0 = doc }
                    }
                }
                .disabled(configs.document.profiles.count < 2)
            } label: { Image(systemName: "ellipsis.circle") }
            .menuStyle(.borderlessButton).fixedSize()
        }
        .alert("Rename Profile", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Rename") {
                model.edit {
                    var doc = configs.document
                    try doc.renameProfile(current, to: newName)
                    try configs.update { $0 = doc }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}

extension ProfileBar {
    func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(current).\(ProfileFile.fileExtension)"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.edit { try ProfileFile.export(current, from: configs.document, images: configs.imagesURL).write(to: url, options: .atomic) }
    }

    func importFile() {
        let panel = NSOpenPanel()
        panel.message = "Choose an N1 Deck profile (.\(ProfileFile.fileExtension))"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.edit {
            let (doc, name) = try ProfileFile.importing(Data(contentsOf: url), into: configs.document, images: configs.imagesURL, base: configs.base)
            configs.pageIndex = 0
            try configs.update { $0 = doc; $0.devices[configs.deviceIndex].profile = name }
        }
    }
}

/// The active profile's pages: pick the one to edit (and show on the pad), add, remove, move.
struct PageBar: View {
    @ObservedObject var model: SettingsModel
    var configs: ConfigStore { model.configs }

    var body: some View {
        let count = configs.profile.pages.count
        let current = min(configs.pageIndex, count - 1)
        HStack(spacing: 8) {
            Text("Page").foregroundStyle(.secondary)
            Picker("", selection: Binding(get: { current }, set: { model.showPage($0) })) {
                ForEach(0..<count, id: \.self) { Text("\($0 + 1)").tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            Button { model.edit {
                let name = configs.profile.name, o = configs.device.orientation
                try configs.update { $0.addPage(profile: name, orientation: o, base: configs.base) }
                model.showPage(count)
            } } label: { Image(systemName: "plus") }.help("Add a page")
            Button { model.edit {
                let name = configs.profile.name
                var doc = configs.document
                try doc.removePage(profile: name, at: current)
                try configs.update { $0 = doc }
                model.showPage(max(0, current - 1))
            } } label: { Image(systemName: "minus") }.disabled(count < 2).help("Remove this page")
            Button { model.edit {
                let name = configs.profile.name
                try configs.update { $0.movePageEarlier(profile: name, at: current) }
                model.showPage(current - 1)
            } } label: { Image(systemName: "arrow.left") }.disabled(current == 0).help("Move this page earlier")
        }
        .buttonStyle(.borderless)
    }
}

/// Turn the drawn pad to match how it sits on the desk. Bindings stay on their buttons.
struct TurnBar: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        let o = model.configs.device.orientation
        HStack(spacing: 6) {
            Button { turn(o, -1) } label: { Image(systemName: "rotate.left") }.help("Turn the pad a quarter turn to the left")
            Menu(o.title) {
                ForEach(Orientation.allCases, id: \.self) { x in
                    Button(x.title) { set(x) }
                }
            }
            .fixedSize()
            Button { turn(o, 1) } label: { Image(systemName: "rotate.right") }.help("Turn the pad a quarter turn to the right")
        }
        .buttonStyle(.borderless)
    }

    func turn(_ o: Orientation, _ d: Int) { set(Orientation(turns: o.turns + d)) }
    func set(_ o: Orientation) { model.edit { try model.configs.updateDevice { $0.orientation = o } } }
}

/// One tile in the action palette: a built-in action or a kind of general action.
enum ActionChoice: Hashable {
    case action(Action)
    case general(Command.Kind)
    /// Open a Claude project (an Open action with a claude://code/project link).
    case claudeProject

    /// The tiles for a control that allows these actions, built-in ones first.
    static func all(for allowed: [Action]) -> [ActionChoice] {
        allowed.filter { $0 != .custom }.map(ActionChoice.action)
            + (allowed.contains(.custom) ? Command.Kind.allCases.filter { $0 != .wait }.map(ActionChoice.general) + [.claudeProject] : [])
    }

    /// For dragging: "a:approve" or "c:text".
    var id: String {
        switch self {
        case .action(let a): return "a:\(a.rawValue)"
        case .general(let k): return "c:\(k.rawValue)"
        case .claudeProject: return "p:claude"
        }
    }

    init?(id: String) {
        let parts = id.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        if parts[0] == "a", let a = Action(rawValue: parts[1]) { self = .action(a) }
        else if parts[0] == "c", let k = Command.Kind(rawValue: parts[1]) { self = .general(k) }
        else if parts[0] == "p" { self = .claudeProject }
        else { return nil }
    }

    var title: String {
        switch self {
        case .action(let a): return a.title
        case .general(let k): return k.shortTitle
        case .claudeProject: return "Claude project"
        }
    }

    var symbol: String {
        switch self {
        case .action(let a):
            switch a {
            case .slot: return "rectangle.stack"
            case .new: return "bolt"
            case .approve: return "checkmark.circle"
            case .reject: return "xmark.circle"
            case .stop: return "stop.circle"
            case .archive: return "archivebox"
            case .compact: return "arrow.down.right.and.arrow.up.left"
            case .model: return "cube"
            case .next: return "bell"
            case .project: return "folder"
            case .page: return "doc.on.doc"
            case .effort: return "gauge.with.dots.needle.67percent"
            case .voice: return "mic"
            case .blank: return "circle.dashed"
            case .custom: return "sparkles"
            case .profile: return "person.crop.rectangle"
            case .nextPage: return "book.pages"
            case .volume: return "speaker.wave.2"
            case .brightness: return "sun.max"
            case .knob: return "dial.medium"
            case .board: return "chart.bar"
            }
        case .general(let k):
            switch k {
            case .shortcut: return "command"
            case .text: return "textformat"
            case .open: return "arrow.up.forward.app"
            case .shortcuts: return "square.2.layers.3d"
            case .script: return "chevron.left.forwardslash.chevron.right"
            case .sequence: return "list.number"
            case .wait: return "hourglass"
            }
        case .claudeProject: return "bubble.left.and.text.bubble.right"
        }
    }
}

extension Command.Kind {
    var shortTitle: String {
        switch self {
        case .shortcut: return "Shortcut"
        case .text: return "Type text"
        case .open: return "Open"
        case .shortcuts: return "Shortcuts"
        case .script: return "Script"
        case .sequence: return "Sequence"
        case .wait: return "Wait"
        }
    }
}

/// Actions as tiles with icons. Click one to set it on the selected control; drag one onto a
/// key or round button on the pad.
struct ActionPalette: View {
    @ObservedObject var model: SettingsModel
    let choices: [ActionChoice]
    let selected: ActionChoice?
    let pick: (ActionChoice) -> Void

    var body: some View {
        let builtIn = choices.filter { if case .action = $0 { return true }; return false }
        let general = choices.filter { if case .general = $0 { return true }; return false }
        VStack(alignment: .leading, spacing: 8) {
            if !builtIn.isEmpty { section("Claude", builtIn) }
            if !general.isEmpty { section("General", general) }
        }
    }

    func section(_ title: String, _ list: [ActionChoice]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(list, id: \.self) { c in tile(c) }
            }
        }
    }

    func tile(_ c: ActionChoice) -> some View {
        let on = c == selected
        return Button { pick(c) } label: {
            VStack(spacing: 4) {
                Image(systemName: c.symbol).font(.system(size: 17)).frame(height: 20)
                Text(c.title).font(.system(size: 10)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(RoundedRectangle(cornerRadius: 7).fill(on ? Color.accentColor.opacity(0.22) : Color.secondary.opacity(0.09)))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(on ? Color.accentColor : .clear, lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .draggable(c.id)
        .help(c.title)
    }
}

/// Claude projects (the kind with an orchestrator and threads). This Mac only knows the ids of
/// projects whose threads it runs; titles and task status stay in the cloud.
enum ClaudeProjects {
    static func known() -> [String] {
        let file = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Claude/remote-control-state.json")
        guard let data = try? Data(contentsOf: file), let text = String(data: data, encoding: .utf8) else { return [] }
        var seen: [String] = []
        let re = try! NSRegularExpression(pattern: "\"channel_id\"\\s*:\\s*\"(chan_[A-Za-z0-9]+)\"")
        for m in re.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            if let r = Range(m.range(at: 1), in: text), !seen.contains(String(text[r])) { seen.append(String(text[r])) }
        }
        return seen
    }

    /// A pasted project link (https://claude.ai/code/project/chan_…) as the app's own link.
    static func link(from pasted: String) -> String? {
        guard let r = pasted.range(of: "chan_[A-Za-z0-9]+", options: .regularExpression) else { return nil }
        return "claude://code/project/\(pasted[r])"
    }
}
