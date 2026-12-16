// The settings window's panes besides the pad: general, sessions, voice and effort,
// shortcuts, and setup and health.
import AppKit
@preconcurrency import DeckKit
import ServiceManagement
import SwiftUI

/// A titled list of rows, the way every pane is laid out.
struct PaneScroll<Content: View>: View {
    let title: String
    @ObservedObject var model: SettingsModel
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(title).font(.title2.weight(.semibold))
                content()
                if let refusal = model.refusal {
                    Label(refusal, systemImage: "xmark.octagon.fill").foregroundStyle(.red).font(.callout)
                }
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct Row<Content: View>: View {
    let title: String
    var detail: String? = nil
    @ViewBuilder let content: () -> Content
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 20)
            content()
        }
        Divider()
    }
}

// MARK: general

struct GeneralPane: View {
    @ObservedObject var model: SettingsModel
    @State private var brightness: Double?

    var body: some View {
        PaneScroll(title: "General", model: model) {
            Row(title: "Start at Login", detail: "Open N1 Deck when you log in.") {
                Toggle("", isOn: Binding(get: { SMAppService.mainApp.status == .enabled },
                                         set: { _ in model.toggleLogin(); model.objectWillChange.send() }))
                    .toggleStyle(.switch).labelsHidden()
            }
            Row(title: "Key theme", detail: "The background of the action, Page and Project keys.") {
                Picker("", selection: Binding(get: { model.configs.profile.keyTheme }, set: { theme in
                    model.edit { let i = model.configs.profileIndex; try model.configs.update { $0.profiles[i].keyTheme = theme } }
                })) {
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 160)
            }
            Row(title: "Pad brightness", detail: "Changes the pad as you drag. With night dimming on, this is the daytime level.") {
                HStack {
                    Slider(value: Binding(get: { brightness ?? Double(model.configs.device.brightness) },
                                          set: { v in brightness = v; model.previewBrightness(Int(v.rounded())) }),
                           in: 0...100, step: 1) { editing in
                        guard !editing, let b = brightness else { return }
                        model.edit { try model.configs.updateDevice { $0.brightness = Int(b.rounded()) } }
                        brightness = nil
                    }
                    .frame(width: 200)
                    Text("\(Int((brightness ?? Double(model.configs.device.brightness)).rounded())) %")
                        .monospacedDigit().frame(width: 44, alignment: .trailing)
                }
            }
            ForEach(SettingSpec.all.filter { $0.group == "display" }, id: \.configKey) { spec in
                if spec.configKey == "dimAtNight" || model.configs.document.value(SettingSpec.named("dimAtNight")!) == .bool(true) {
                    SettingRow(model: model, spec: spec)
                }
            }
            Row(title: "Pad colour", detail: "So the drawn pad looks like yours.") {
                Picker("", selection: Binding(get: { model.configs.device.color }, set: { color in
                    model.edit { try model.configs.updateDevice { $0.color = color } }
                })) {
                    Text("Black").tag("black")
                    Text("White").tag("white")
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 160)
            }
            Row(title: "Orientation", detail: "Which way the pad sits on your desk.") {
                Picker("", selection: Binding(get: { model.configs.device.orientation }, set: { o in
                    model.edit { try model.configs.updateDevice { $0.orientation = o } }
                })) {
                    ForEach(Orientation.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden().frame(width: 200)
            }
        }
    }
}

// MARK: sessions, voice and effort

struct SettingsPane: View {
    @ObservedObject var model: SettingsModel
    let groups: [String]

    var title: String { groups == ["sessions"] ? "Sessions" : "Voice and effort" }

    var body: some View {
        PaneScroll(title: title, model: model) {
            ForEach(SettingSpec.all.filter { groups.contains($0.group) }, id: \.configKey) { spec in
                SettingRow(model: model, spec: spec)
            }
            if groups == ["sessions"] {
                StatusColors(model: model)
                if model.configs.document.value(SettingSpec.named("projectColors")!) == .bool(true) { ProjectColors(model: model) }
            }
        }
    }
}

struct SettingRow: View {
    @ObservedObject var model: SettingsModel
    let spec: SettingSpec
    @State private var text = ""
    @FocusState private var focused: Bool

    var value: SettingValue { model.configs.document.value(spec) }
    var isSet: Bool { model.configs.document.settings[spec.configKey] != nil }

    func set(_ v: SettingValue?) {
        model.edit {
            if let v, let why = spec.problem(with: v) { throw DeckDocument.Problem(why) }
            try model.configs.update { $0.settings[spec.configKey] = v }
        }
    }

    var body: some View {
        Row(title: spec.title, detail: isSet ? nil : "Default") {
            HStack {
                switch (spec.kind, value) {
                case (.bool, .bool(let b)):
                    Toggle("", isOn: Binding(get: { b }, set: { set(.bool($0)) })).toggleStyle(.switch).labelsHidden()
                case (.choice(let options), .text(let t)):
                    Picker("", selection: Binding(get: { t }, set: { set(.text($0)) })) {
                        ForEach(options, id: \.self) { Text($0 == "input" ? "Needs you" : $0 == "error" ? "Error" : $0).tag($0) }
                    }
                    .labelsHidden().frame(width: 140)
                case let (.number(range, unit, _), .number(n)):
                    TextField("", text: $text)
                        .multilineTextAlignment(.trailing).frame(width: 80).focused($focused)
                        .onAppear { text = SettingRowFormat.number(n) }
                        .onChange(of: model.revision) { if !focused { text = SettingRowFormat.number(value.number) } }
                        .onSubmit { commit(range) }
                        .onChange(of: focused) { if !focused { commit(range) } }
                    Text(unit).foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
                default:
                    EmptyView()
                }
                Button { set(nil) } label: { Image(systemName: "arrow.counterclockwise") }
                    .buttonStyle(.borderless).help("Back to the default").opacity(isSet ? 1 : 0).disabled(!isSet)
            }
        }
    }

    func commit(_ range: ClosedRange<Double>) {
        guard let n = Double(text.trimmingCharacters(in: .whitespaces)) else {
            model.refusal = "\(spec.title): \"\(text)\" is not a number."
            text = SettingRowFormat.number(value.number)
            NSSound.beep()
            return
        }
        guard n != value.number else { return }
        set(.number(n))
        if model.refusal != nil { text = SettingRowFormat.number(value.number) }
    }
}

enum SettingRowFormat {
    static func number(_ n: Double) -> String { n == n.rounded() ? String(Int(n)) : String(n) }
}

extension SettingValue {
    var number: Double { if case .number(let n) = self { return n }; return 0 }
}

// MARK: shortcuts

struct ShortcutsPane: View {
    @ObservedObject var model: SettingsModel

    static let titles = [
        "approve": "Approve", "reject": "Reject", "stop": "Stop", "clear": "Clear the message box (hold Reject)",
        "dictate": "Dictate (Voice)", "archive": "Archive",
    ]

    var body: some View {
        PaneScroll(title: "Shortcuts", model: model) {
            Text("The keys the deck presses in Claude. Change one when the Claude app changes its shortcut.")
                .font(.callout).foregroundStyle(.secondary)
            ForEach(shortcutNames, id: \.self) { name in
                let own = model.configs.document.shortcuts[name]
                Row(title: Self.titles[name] ?? name, detail: own == nil ? "Mac default" : nil) {
                    ShortcutRecorder(model: model, keys: own ?? DeckController.macShortcuts[name] ?? "", custom: own != nil,
                                     record: { keys in model.edit { try model.configs.update { $0.shortcuts[name] = keys } } },
                                     reset: { model.edit { try model.configs.update { $0.shortcuts[name] = nil } } })
                }
            }
        }
    }
}

// MARK: setup and health

struct HealthPane: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 2)) { _ in
            PaneScroll(title: "Setup and health", model: model) {
                let hook = Health.hook()
                let access = KeySender.checkAccess(prompt: false)
                let claude = NSWorkspace.shared.urlForApplication(withBundleIdentifier: KeySender.claudeBundleId) != nil
                let login = SMAppService.mainApp.status == .enabled
                check("Pad", ok: model.padStatus == "Pad connected",
                      detail: model.padStatus + (model.firmware.isEmpty ? "" : ", firmware \(model.firmware)"))
                check("Accessibility", ok: access,
                      detail: access ? "Allowed, so the action keys can press keys in Claude."
                                     : "Not allowed yet: the action keys cannot press keys in Claude.") {
                    if !access {
                        Button("Open Privacy & Security") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                        }
                    }
                }
                let installer = HookInstaller(bundled: Bundle.main.url(forResource: "claude-deck-hook", withExtension: "mjs").flatMap { try? Data(contentsOf: $0) })
                let setup = installer.status()
                check("Claude Code hook", ok: setup.ok && hook.stateFiles > 0, detail: hookDetail(hook, setup)) {
                    if !setup.ok {
                        Button(setup.missingEvents.count == HookInstaller.events.count ? "Install Hook" : "Repair Hook") { install(installer) }
                            .disabled(installer.bundled == nil)
                    }
                }
                check("Claude app", ok: claude, detail: claude ? "Installed." : "Not found. Install the Claude desktop app.")
                check("Start at Login", ok: login, detail: login ? "On." : "Off: start N1 Deck yourself after you log in.") {
                    Toggle("", isOn: Binding(get: { login }, set: { _ in model.toggleLogin(); model.objectWillChange.send() }))
                        .toggleStyle(.switch).labelsHidden()
                }
                .onAppear { model.readFirmware() }
                HStack {
                    Button("Open Config File") { NSWorkspace.shared.open(model.configs.url) }
                    Button("Open Log") { NSWorkspace.shared.open(DeckPaths.logFile) }
                }
                .padding(.top, 4)
            }
        }
    }

    func hookDetail(_ h: Health.Hook, _ s: HookInstaller.Status) -> String {
        if s.missingEvents.count == HookInstaller.events.count {
            return "Not set up. Install Hook copies the deck's hook into ~/.claude/hooks and adds it to ~/.claude/settings.json (backed up first)."
        }
        var gaps: [String] = []
        if !s.missingEvents.isEmpty { gaps.append("missing for \(s.missingEvents.joined(separator: ", "))") }
        if !s.fileCurrent { gaps.append("the hook script is missing or out of date") }
        if !s.nodeFound { gaps.append("Node was not found at \(s.node ?? "the path it uses")") }
        if !gaps.isEmpty { return "Needs repair: " + gaps.joined(separator: "; ") + ". New sessions pick up the fix." }
        guard let latest = h.latest else { return "Set up for all \(HookInstaller.events.count) events. No session has reported yet." }
        return "Set up for all \(HookInstaller.events.count) events. Latest session report \(latest.formatted(.relative(presentation: .named)))."
    }

    func install(_ installer: HookInstaller) {
        guard let node = installer.findNode() else {
            model.refusal = "The hook needs Node, and none was found. Install Node (for example with Homebrew), then try again."
            return
        }
        model.edit { try installer.install(node: node) }
        DeckLog.shared("installed the Claude Code hook with \(node)")
    }

    func check(_ title: String, ok: Bool, detail: String) -> some View {
        check(title, ok: ok, detail: detail) { EmptyView() }
    }

    func check<Extra: View>(_ title: String, ok: Bool, detail: String, @ViewBuilder extra: () -> Extra) -> some View {
        let more = extra()
        return Row(title: title, detail: detail) {
            HStack {
                more
                Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(ok ? .green : .orange)
            }
        }
    }
}

/// Each recent project's colour band: picked from its name, or one you choose.
struct ProjectColors: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        let doc = model.configs.document
        let live = model.projects()
        let titles = Dictionary(live.map { ($0.name, $0.title) }, uniquingKeysWith: { a, _ in a })
        // Projects the app lists now, plus any you gave a colour before: a chosen colour stays
        // when its project drops off the list, and comes back with it.
        let names = Array(Set(live.map(\.name) + doc.projectColors.keys)).sorted { (titles[$0] ?? $0).lowercased() < (titles[$1] ?? $1).lowercased() }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Projects").font(.headline)
                Spacer()
                if let at = model.projectsRefreshedAt() {
                    Text("Updated \(at.formatted(.relative(presentation: .named)))").font(.caption).foregroundStyle(.secondary)
                }
                Button("Refresh Now") {
                    model.refreshProjects()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { model.objectWillChange.send() }
                }
            }
            Text("The list follows the Claude app: it updates when the app's saved folders or your sessions change, and every five minutes. Colours you choose are kept.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if names.isEmpty { Text("Projects appear here once they have sessions.").font(.caption).foregroundStyle(.secondary) }
            ForEach(names, id: \.self) { name in
                HStack {
                    RoundedRectangle(cornerRadius: 3).fill(Color(nsColor: FaceArtColor.ns(doc.projectColor(name)))).frame(width: 28, height: 8)
                    Text(titles[name] ?? name)
                    if titles[name] == nil { Text("not recent").font(.caption).foregroundStyle(.secondary) }
                    Spacer()
                    ColorPicker("", selection: Binding(get: { Color(nsColor: FaceArtColor.ns(doc.projectColor(name))) }, set: { c in
                        model.edit { try model.configs.update { $0.projectColors[name] = FaceArtColor.hex(NSColor(c)) } }
                    }), supportsOpacity: false).labelsHidden()
                    Button { model.edit { try model.configs.update { $0.projectColors[name] = nil } } } label: { Image(systemName: "arrow.counterclockwise") }
                        .buttonStyle(.borderless).help("Back to the colour picked from the name")
                        .opacity(doc.projectColors[name] == nil ? 0 : 1)
                }
            }
        }
    }
}

// MARK: follow apps

/// Rules that switch the pad's profile when an app comes to the front.
struct AppRulesPane: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        let doc = model.configs.document
        PaneScroll(title: "Follow apps", model: model) {
            Text("When one of these apps comes to the front, the pad switches to its profile. Other apps leave the pad as it is. The first rule for an app wins.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(Array(doc.appRules.enumerated()), id: \.offset) { i, rule in
                Row(title: rule.name.isEmpty ? rule.app : rule.name, detail: rule.app) {
                    HStack {
                        Picker("", selection: Binding(get: { rule.profile }, set: { p in
                            model.edit { try model.configs.update { $0.appRules[i].profile = p } }
                        })) {
                            ForEach(doc.profiles, id: \.name) { Text($0.name).tag($0.name) }
                        }
                        .labelsHidden().frame(width: 170)
                        Button { model.edit { try model.configs.update { $0.appRules.swapAt(i, i - 1) } } } label: { Image(systemName: "arrow.up") }
                            .disabled(i == 0)
                        Button { model.edit { try model.configs.update { $0.appRules.remove(at: i) } } } label: { Image(systemName: "minus.circle") }
                    }
                    .buttonStyle(.borderless)
                }
            }
            Button("Add App…") { add() }
        }
    }

    func add() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url, let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else { return }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        let profile = model.configs.profile.name
        model.edit { try model.configs.update { $0.appRules.append(.init(app: id, name: name, profile: profile)) } }
    }
}

/// The colours for each session state, on slots, the Needs you key and board counts.
struct StatusColors: View {
    @ObservedObject var model: SettingsModel

    static let states: [(SessionState, String)] = [
        (.working, "Working"), (.input, "Needs you"), (.error, "Error"), (.done, "Done"), (.seen, "Done and seen"), (.idle, "Idle"),
    ]

    var body: some View {
        let doc = model.configs.document
        VStack(alignment: .leading, spacing: 8) {
            Text("Status colours").font(.headline)
            ForEach(Self.states, id: \.0) { state, title in
                let hex = doc.statusColors[state.rawValue] ?? Faces.defaultColors[state.rawValue]!
                HStack {
                    Circle().fill(Color(nsColor: FaceArtColor.ns(hex))).frame(width: 12, height: 12)
                    Text(title)
                    Spacer()
                    ColorPicker("", selection: Binding(get: { Color(nsColor: FaceArtColor.ns(hex)) }, set: { c in
                        model.edit { try model.configs.update { $0.statusColors[state.rawValue] = FaceArtColor.hex(NSColor(c)) } }
                    }), supportsOpacity: false).labelsHidden()
                    Button { model.edit { try model.configs.update { $0.statusColors[state.rawValue] = nil } } } label: { Image(systemName: "arrow.counterclockwise") }
                        .buttonStyle(.borderless).help("Back to the default colour")
                        .opacity(doc.statusColors[state.rawValue] == nil ? 0 : 1)
                }
            }
        }
        .padding(.bottom, 8)
    }
}
