// Named profiles: make, copy, rename, reset, delete and switch. Each returns the changed
// document, so the config store validates and saves it like any other edit.
import Foundation

extension DeckDocument {
    public static let claudeProfile = "Claude Code"

    /// The Claude Code profile's page: v0.1's layout, as the pad sits upright.
    public static func claudePage(base: DeviceProfile = .n1) -> DeckPage {
        imported(layout: nil, config: DeckConfig(), base: base).profiles[0].pages[0]
    }

    /// A page with nothing on it but a Profile key where you see the bottom-right corner,
    /// so you can always switch back.
    public static func blankPage(orientation: Orientation, base: DeviceProfile = .n1) -> DeckPage {
        var page = DeckPage(keys: Array(repeating: KeySpec(.blank), count: base.keyCount),
                            round: Array(repeating: KeySpec(.blank), count: base.roundIds.count),
                            strip: Array(repeating: .blank, count: base.stripCount))
        let seen = orientation.seenSize(rows: base.rows, cols: base.cols)
        for i in 0..<base.keyCount {
            let s = orientation.seen(row: i / base.cols, col: i % base.cols, rows: base.rows, cols: base.cols)
            if s.row == seen.rows - 1 && s.col == seen.cols - 1 { page.keys[i] = KeySpec(.profile) }
        }
        return page
    }

    /// A name not used yet: the name, else "name 2", "name 3"…
    public func freeName(_ name: String) -> String {
        guard profileIndex(named: name) != nil else { return name }
        var n = 2
        while profileIndex(named: "\(name) \(n)") != nil { n += 1 }
        return "\(name) \(n)"
    }

    /// Add a blank profile and make it the device's active one. Returns its name.
    @discardableResult
    public mutating func newProfile(device d: Int, base: DeviceProfile = .n1) -> String {
        let name = freeName("Profile")
        let theme = profiles[profileIndex(named: devices[d].profile) ?? 0].keyTheme
        profiles.append(DeckProfile(name: name, keyTheme: theme, pages: [Self.blankPage(orientation: devices[d].orientation, base: base)]))
        devices[d].profile = name
        return name
    }

    /// Copy a profile under a new name and make the copy active.
    @discardableResult
    public mutating func duplicateProfile(_ name: String, device d: Int) -> String? {
        guard let i = profileIndex(named: name) else { return nil }
        var copy = profiles[i]
        copy.name = freeName(name + " copy")
        profiles.insert(copy, at: i + 1)
        devices[d].profile = copy.name
        return copy.name
    }

    /// Rename a profile; devices using it follow.
    public mutating func renameProfile(_ name: String, to new: String) throws {
        let trimmed = new.trimmingCharacters(in: .whitespaces)
        guard let i = profileIndex(named: name) else { return }
        guard !trimmed.isEmpty else { throw Problem("a profile needs a name") }
        guard trimmed == name || profileIndex(named: trimmed) == nil else { throw Problem("there is already a profile named \(trimmed)") }
        profiles[i].name = trimmed
        for d in devices.indices where devices[d].profile == name { devices[d].profile = trimmed }
    }

    /// Claude Code goes back to v0.1's layout; any other profile to a blank page.
    public mutating func resetProfile(_ name: String, orientation: Orientation, base: DeviceProfile = .n1) {
        guard let i = profileIndex(named: name) else { return }
        profiles[i].pages = [name == Self.claudeProfile ? Self.claudePage(base: base) : Self.blankPage(orientation: orientation, base: base)]
    }

    /// Delete a profile. The last one cannot go; devices using it move to the first left.
    public mutating func deleteProfile(_ name: String) throws {
        guard let i = profileIndex(named: name) else { return }
        guard profiles.count > 1 else { throw Problem("the last profile cannot be deleted") }
        profiles.remove(at: i)
        for d in devices.indices where devices[d].profile == name { devices[d].profile = profiles[0].name }
    }

    /// Add a page after the last: blank but for a Next page key in the bottom-right corner.
    public mutating func addPage(profile name: String, orientation: Orientation, base: DeviceProfile = .n1) {
        guard let i = profileIndex(named: name) else { return }
        var page = Self.blankPage(orientation: orientation, base: base)
        if let k = page.keys.firstIndex(where: { $0.action == .profile }) { page.keys[k] = KeySpec(.nextPage) }
        profiles[i].pages.append(page)
    }

    /// Remove a page; the last page stays.
    public mutating func removePage(profile name: String, at n: Int) throws {
        guard let i = profileIndex(named: name), profiles[i].pages.indices.contains(n) else { return }
        guard profiles[i].pages.count > 1 else { throw Problem("a profile keeps at least one page") }
        profiles[i].pages.remove(at: n)
    }

    /// Move a page one place earlier.
    public mutating func movePageEarlier(profile name: String, at n: Int) {
        guard let i = profileIndex(named: name), n > 0, n < profiles[i].pages.count else { return }
        profiles[i].pages.swapAt(n, n - 1)
    }

    /// The profile after the device's active one, wrapping round.
    public func nextProfile(device d: Int) -> String {
        let i = profileIndex(named: devices[d].profile) ?? 0
        return profiles[(i + 1) % profiles.count].name
    }
}
