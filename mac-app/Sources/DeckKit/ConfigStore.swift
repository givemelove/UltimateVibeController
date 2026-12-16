// The one owner of deck.json. The settings window, the Orientation menu and hand edits all
// change the config through here: it validates, saves atomically, keeps undo history, and
// tells the app to redraw. A file that breaks keeps the last good config and says why.
import Foundation

public final class ConfigStore {
    public let url: URL
    public let base: DeviceProfile
    public private(set) var document: DeckDocument
    /// Why the file on disk could not be used, shown in the menu and the window. nil when it loaded.
    public private(set) var problem: String?
    /// Called after the document changes, from an edit, an undo or a hand edit.
    public var onChange: (() -> Void)?
    /// The pad's USB serial, when it reports one, to pick its device entry.
    public var serial: String?

    private var undoStack: [DeckDocument] = []
    private var redoStack: [DeckDocument] = []
    private var lastWritten: Data?
    private var lastModified: Date?
    private let log: (String) -> Void

    /// Opens deck.json, building it from layout.json and config.json the first time.
    /// The two v0.1 files are only read, never changed.
    public init(url: URL = DeckPaths.deckFile, layoutURL: URL = DeckPaths.layoutFile, configURL: URL = DeckPaths.configFile,
                base: DeviceProfile = .n1, log: @escaping (String) -> Void = { _ in }) {
        self.url = url
        self.base = base
        self.log = log
        let config = DeckConfig.load(from: configURL)
        let layout = (try? Data(contentsOf: layoutURL)).flatMap { try? Layout.parse($0) }
        let imported = DeckDocument.imported(layout: layout, config: config, base: base)
        document = imported
        if FileManager.default.fileExists(atPath: url.path) {
            reload()
        } else {
            log("deck.json not found; imported it from \(layout == nil ? "the v0.1 default layout" : "layout.json") and config.json")
            do { try imported.validate(base: base) } catch { problem = "deck.json: \(error)" }
            save()
        }
    }

    // MARK: what the deck runs from

    public var deviceIndex: Int { document.deviceIndex(serial: serial) }
    public var device: DeckDevice { document.devices[deviceIndex] }
    public var profileIndex: Int { document.profileIndex(named: device.profile) ?? 0 }
    public var profile: DeckProfile { document.profiles[profileIndex] }
    public var page: DeckPage { profile.pages[0] }
    public var hardware: DeviceProfile { document.hardware(device: device, base: base) }
    public var config: DeckConfig { document.config(device: device) }
    public var layout: Layout { document.layout(device: device, base: base) }
    /// The document is validated before it is kept, so its key map always resolves.
    public var keyMap: KeyMap { try! layout.keyMap(profile: hardware) }

    // MARK: changes

    /// Change the document. A change that does not validate is refused and nothing is saved.
    public func update(_ change: (inout DeckDocument) -> Void) throws {
        var next = document
        change(&next)
        guard next != document else { return }
        try next.validate(base: base)
        undoStack.append(document)
        redoStack.removeAll()
        document = next
        problem = nil
        save()
        onChange?()
    }

    /// Change the current device entry.
    public func updateDevice(_ change: (inout DeckDevice) -> Void) throws {
        let i = deviceIndex
        try update { change(&$0.devices[i]) }
    }

    /// Change the active profile's first page.
    public func updatePage(_ change: (inout DeckPage) -> Void) throws {
        let i = profileIndex
        try update { change(&$0.profiles[i].pages[0]) }
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public func undo() {
        guard let prev = undoStack.popLast() else { return }
        redoStack.append(document)
        document = prev
        problem = nil
        save()
        onChange?()
    }

    public func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(document)
        document = next
        problem = nil
        save()
        onChange?()
    }

    // MARK: the file

    /// Read the file if it changed since the app last read or wrote it. Returns true when the
    /// document changed. Called on a timer: atomic writes replace the file, so a file watcher
    /// would stop after the first save.
    @discardableResult
    public func checkForEdits() -> Bool {
        let modified = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        guard modified != lastModified else { return false }
        lastModified = modified
        guard let data = try? Data(contentsOf: url), data != lastWritten else { return false }
        let before = document
        reload(data)
        guard document != before else { return false }
        log("deck.json changed on disk; reloaded")
        onChange?()
        return true
    }

    /// Read the file again. On a problem, keep the current document and report it.
    @discardableResult
    public func reload(_ data: Data? = nil) -> Bool {
        do {
            guard let data = data ?? (try? Data(contentsOf: url)) else { throw DeckDocument.Problem("deck.json cannot be read") }
            lastWritten = data
            lastModified = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
            let doc = try DeckDocument.parse(data)
            try doc.validate(base: base)
            if doc != document { undoStack.append(document); redoStack.removeAll() }
            document = doc
            problem = nil
            return true
        } catch {
            problem = "deck.json: \(error)"
            log(problem!)
            return false
        }
    }

    func save() {
        let data = document.json(base: base)
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            lastWritten = data
            lastModified = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        } catch {
            log("could not save deck.json: \(error.localizedDescription)")
        }
    }
}
