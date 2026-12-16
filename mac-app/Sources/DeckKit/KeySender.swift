// Presses keys and types text in the Claude app, as the Node deck's sendkeys-mac.js did, but
// with CGEvents under the app's own Accessibility grant instead of osascript.
//
// Shortcuts use SendKeys form: ^ Control, + Shift, % Option, # Command, {ENTER} named keys,
// and the Mac-only {WAIT 450} pause. A modifier applies to the next key only.
import AppKit
import Foundation

public enum KeyStroke: Equatable {
    case key(code: CGKeyCode, flags: CGEventFlags)
    case wait(TimeInterval)

    public static func == (a: KeyStroke, b: KeyStroke) -> Bool {
        switch (a, b) {
        case let (.key(c1, f1), .key(c2, f2)): return c1 == c2 && f1.rawValue == f2.rawValue
        case let (.wait(w1), .wait(w2)): return w1 == w2
        default: return false
        }
    }
}

public enum SendKeys {
    /// SendKeys named keys to macOS virtual key codes.
    static let named: [String: CGKeyCode] = [
        "ENTER": 36, "RETURN": 36, "ESC": 53, "ESCAPE": 53, "BACKSPACE": 51, "BS": 51, "DEL": 117, "DELETE": 117,
        "TAB": 48, "UP": 126, "DOWN": 125, "LEFT": 123, "RIGHT": 124, "HOME": 115, "END": 119, "SPACE": 49,
    ]
    /// Characters to key codes on a US keyboard, for shortcuts like Cmd+A or Cmd+.
    static let chars: [Character: CGKeyCode] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12,
        "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23,
        "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34,
        "p": 35, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46,
        ".": 47, "`": 50, " ": 49,
    ]
    static let modifiers: [Character: CGEventFlags] = ["^": .maskControl, "+": .maskShift, "%": .maskAlternate, "#": .maskCommand]

    public struct Problem: Error, CustomStringConvertible { public let description: String }

    /// "#{ENTER}{WAIT 450}#{ENTER}" -> Cmd+Enter, pause 0.45 s, Cmd+Enter.
    public static func parse(_ keys: String) throws -> [KeyStroke] {
        var out: [KeyStroke] = []
        var flags: CGEventFlags = []
        var i = keys.startIndex
        while i < keys.endIndex {
            let c = keys[i]
            if let m = modifiers[c] { flags.insert(m); i = keys.index(after: i); continue }
            if c == "{", let close = keys[i...].firstIndex(of: "}") {
                let name = String(keys[keys.index(after: i)..<close])
                i = keys.index(after: close)
                let parts = name.split(separator: " ")
                if parts.count == 2, parts[0].uppercased() == "WAIT", let ms = Double(parts[1]) {
                    out.append(.wait(ms / 1000)); flags = []; continue
                }
                if let code = named[name.uppercased()] {
                    out.append(.key(code: code, flags: flags))
                } else if name.count == 1, let code = chars[Character(name.lowercased())] {
                    out.append(.key(code: code, flags: flags.union(name != name.lowercased() ? .maskShift : [])))
                } else {
                    throw Problem(description: "unknown key {\(name)} in \(keys)")
                }
                flags = []
                continue
            }
            let lower = Character(c.lowercased())
            guard let code = chars[lower] else { throw Problem(description: "no key for \"\(c)\" in \(keys)") }
            out.append(.key(code: code, flags: flags.union(c != lower ? .maskShift : [])))
            flags = []
            i = keys.index(after: i)
        }
        return out
    }
}

extension SendKeys {
    static let symbols: [String: String] = [
        "ENTER": "↩", "RETURN": "↩", "ESC": "⎋", "ESCAPE": "⎋", "BACKSPACE": "⌫", "BS": "⌫", "DEL": "⌦", "DELETE": "⌦",
        "TAB": "⇥", "UP": "↑", "DOWN": "↓", "LEFT": "←", "RIGHT": "→", "HOME": "↖", "END": "↘", "SPACE": "Space",
    ]

    /// A recorded key press in SendKeys form, or nil for a key it cannot send.
    /// flags are the event's modifier flags; chars the characters with no modifiers applied.
    public static func record(keyCode: CGKeyCode, chars: String, flags: CGEventFlags) -> String? {
        var mods = ""
        if flags.contains(.maskControl) { mods += "^" }
        if flags.contains(.maskAlternate) { mods += "%" }
        if flags.contains(.maskShift) { mods += "+" }
        if flags.contains(.maskCommand) { mods += "#" }
        let preferred = ["ENTER", "ESC", "BACKSPACE", "DEL", "TAB", "UP", "DOWN", "LEFT", "RIGHT", "HOME", "END", "SPACE"]
        if let name = preferred.first(where: { named[$0] == keyCode }) { return mods + "{\(name)}" }
        let lower = chars.lowercased()
        guard lower.count == 1, let c = lower.first, SendKeys.chars[c] != nil, !"{}^+%#".contains(c) else { return nil }
        return mods + lower
    }

    /// A shortcut as the Mac writes it: "#{ENTER}{WAIT 450}#{ENTER}" -> "⌘↩, 450 ms, ⌘↩".
    public static func display(_ keys: String) -> String {
        var parts: [String] = []
        var mods = Set<Character>()
        func modText() -> String { [("^", "⌃"), ("%", "⌥"), ("+", "⇧"), ("#", "⌘")].filter { mods.contains($0.0) }.map(\.1).joined() }
        var i = keys.startIndex
        while i < keys.endIndex {
            let c = keys[i]
            if modifiers[c] != nil { mods.insert(c); i = keys.index(after: i); continue }
            var key = String(c).uppercased()
            if c == "{", let close = keys[i...].firstIndex(of: "}") {
                let name = String(keys[keys.index(after: i)..<close])
                i = keys.index(after: close)
                let words = name.split(separator: " ")
                if words.count == 2, words[0].uppercased() == "WAIT" { parts.append("\(words[1]) ms"); mods = []; continue }
                key = symbols[name.uppercased()] ?? name.uppercased()
            } else {
                i = keys.index(after: i)
            }
            parts.append(modText() + key)
            mods = []
        }
        return parts.joined(separator: ", ")
    }
}

/// Sends keystrokes and text to the Claude app, one command at a time, in order.
public final class KeySender {
    public static let claudeBundleId = "com.anthropic.claudefordesktop"
    private let queue = DispatchQueue(label: "deck.keys")
    private let log: (String) -> Void

    public init(log: @escaping (String) -> Void) { self.log = log }

    /// Ask macOS for Accessibility once (shows the system prompt if it is missing).
    @discardableResult
    public static func checkAccess(prompt: Bool) -> Bool {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(opts)
    }

    /// Press keys in Claude, or in the app in front when the binding says so.
    public func keys(_ keys: String, toFront: Bool = false) {
        let strokes: [KeyStroke]
        do { strokes = try SendKeys.parse(keys) } catch { log("\(error)"); return }
        queue.async { [self] in
            guard toFront || focusClaude() else { return }
            for s in strokes {
                switch s {
                case .wait(let t): Thread.sleep(forTimeInterval: t)
                case .key(let code, let flags):
                    // Never press keys meant for Claude in another app: Cmd+A then Backspace would clear its text.
                    guard toFront || claudeInFront() else { log("Claude lost focus; stopped sending \(keys)"); return }
                    post(code, flags)
                }
            }
        }
    }

    /// Wait before the next command, without holding Claude in front meanwhile.
    public func pause(_ seconds: TimeInterval) {
        queue.async { Thread.sleep(forTimeInterval: seconds) }
    }

    public func type(_ text: String, enter: Bool, toFront: Bool = false) {
        queue.async { [self] in
            guard toFront || focusClaude() else { return }
            // Unicode events type the text whatever the keyboard layout, one character each.
            for ch in text {
                guard toFront || claudeInFront() else { log("Claude lost focus; stopped typing"); return }
                let chunk = Array(String(ch).utf16)
                for down in [true, false] {
                    guard let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down) else { continue }
                    e.flags = []
                    e.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
                    e.post(tap: .cghidEventTap)
                }
                Thread.sleep(forTimeInterval: 0.005)
            }
            if enter {
                Thread.sleep(forTimeInterval: 0.12)
                guard toFront || claudeInFront() else { log("Claude lost focus; did not press Enter"); return }
                post(SendKeys.named["ENTER"]!, [])
            }
        }
    }

    private func post(_ code: CGKeyCode, _ flags: CGEventFlags) {
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else { continue }
            e.flags = flags
            e.post(tap: .cghidEventTap)
        }
        Thread.sleep(forTimeInterval: 0.01)
    }

    /// Bring Claude to the front. Claude ignores Cmd+Enter and Cmd+. for about 400 ms after
    /// its window gains focus, so wait 0.5 s when it had to come forward, and not at all otherwise.
    private func focusClaude() -> Bool {
        if claudeInFront() { return true }
        let ok = DispatchQueue.main.sync { () -> Bool in
            guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.claudeBundleId).first else { return false }
            return app.activate()
        }
        if !ok { log("Claude is not running"); return false }
        // activate() only asks; wait until Claude really is in front, then for its focus delay.
        for _ in 0..<20 where !claudeInFront() { Thread.sleep(forTimeInterval: 0.05) }
        guard claudeInFront() else { log("Claude did not come to the front; sent nothing"); return false }
        Thread.sleep(forTimeInterval: 0.5)
        return true
    }

    private func claudeInFront() -> Bool {
        DispatchQueue.main.sync { NSWorkspace.shared.frontmostApplication?.bundleIdentifier } == Self.claudeBundleId
    }
}
