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
