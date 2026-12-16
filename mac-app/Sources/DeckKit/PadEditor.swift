// The settings window's pad editor, without the window: which control is selected, what it
// can be set to, swaps, and the on-screen pad's presses. Every change goes through the config
// store, so it is validated, saved and can be undone.
import AppKit

public final class PadEditor {
    public enum Mode { case edit, press }

    public let store: ConfigStore
    public var selection: Control?
    public var mode: Mode = .edit

    public init(store: ConfigStore) { self.store = store }

    public var geometry: PadGeometry { store.hardware.geometry }
    public var orientation: Orientation { store.device.orientation }

    /// The control under a point on the drawn pad, in millimetres as you see it.
    public func control(at p: CGPoint) -> Control? { geometry.control(at: p, orientation) }

    public func binding(_ c: Control) -> KeySpec { store.page.binding(c) ?? KeySpec(.blank) }

    /// The actions this control can be set to.
    public func actions(for c: Control) -> [Action] { Action.allowed(on: c.kind) }

    /// Keys and round buttons take their own shortcut, for actions that send one.
    public func takesShortcut(_ c: Control) -> Bool {
        (c.kind == .key || c.kind == .round) && binding(c).action.shortcutName != nil
    }

    /// Keys and round buttons take a hold action.
    public func takesHold(_ c: Control) -> Bool { c.kind == .key || c.kind == .round }

    /// Click in edit mode: select the control (or nothing).
    public func select(at p: CGPoint) { selection = control(at: p) }

    /// Set the selected control's action. A shortcut set for the old action is dropped; a hold
    /// action stays.
    public func setAction(_ a: Action) throws {
        guard let c = selection, a != .custom else { return }
        let hold = binding(c).hold
        try store.updatePage { $0.set(c, KeySpec(a, hold: hold)) }
    }

    /// Make the selected control run a general action.
    public func setCommand(_ command: Command) throws {
        guard let c = selection else { return }
        let hold = binding(c).hold
        try store.updatePage { $0.set(c, KeySpec(command, hold: hold)) }
    }

    /// Set what holding the selected control does, or nil for the action's own hold.
    public func setHold(_ command: Command?) throws {
        guard let c = selection else { return }
        guard takesHold(c) else { throw DeckDocument.Problem("only keys and round buttons take a hold action") }
        var spec = binding(c)
        spec.hold = command
        try store.updatePage { $0.set(c, spec) }
    }

    /// Set the selected key's own face, or nil for the action's.
    public func setFace(_ face: KeyFace?) throws {
        guard let c = selection else { return }
        guard c.kind == .key else { throw DeckDocument.Problem("only keys show a face") }
        var spec = binding(c)
        spec.face = face
        try store.updatePage { $0.set(c, spec) }
    }

    /// Copy an image into the deck's images folder and return its file name there.
    public func importImage(_ file: URL) throws -> String {
        guard NSImage(contentsOf: file) != nil else { throw DeckDocument.Problem("\(file.lastPathComponent) is not an image the Mac can read") }
        let fm = FileManager.default
        try fm.createDirectory(at: store.imagesURL, withIntermediateDirectories: true)
        let name = UUID().uuidString.prefix(8).lowercased() + "-" + file.lastPathComponent.replacingOccurrences(of: " ", with: "-")
        try fm.copyItem(at: file, to: store.imagesURL.appendingPathComponent(name))
        return name
    }

    /// Set the selected key's own shortcut, or nil for the action's usual one.
    public func setShortcut(_ keys: String?) throws {
        guard let c = selection else { return }
        var spec = binding(c)
        spec.keys = keys
        try store.updatePage { $0.set(c, spec) }
    }

    /// Swap two keys' bindings. Only grid keys swap.
    public func swap(_ a: Control, _ b: Control) throws {
        guard case .key = a, case .key = b, a != b else { return }
        let first = binding(a), second = binding(b)
        try store.updatePage { $0.set(a, second); $0.set(b, first) }
        selection = b
    }

    /// A drag in edit mode from one point to another: a key dropped on a key swaps them.
    public func drag(from: CGPoint, to: CGPoint) throws {
        guard let a = control(at: from), let b = control(at: to) else { return }
        try swap(a, b)
    }

    /// The pad events a press on the drawn pad stands for, as the pad would send them.
    public func events(_ c: Control, down: Bool) -> [PadProtocol.Event] {
        switch c {
        case .key(let i): return [.key(index: i, down: down)]
        case .round(let i): return [.round(index: i, down: down)]
        case .knob: return [.knobPress(down: down)]
        case .strip: return []
        }
    }
}
