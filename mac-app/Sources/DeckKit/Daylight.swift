// Brightness through the day: the day level, easing to the night level over the hour after the
// evening time and back over the hour after the morning time.
import Foundation

public enum Daylight {
    /// The brightness at a time of day (hours since midnight, 0..<24).
    public static func brightness(day: Int, night: Int, start: Int, end: Int, hour: Double) -> Int {
        func since(_ h: Int) -> Double { (hour - Double(h) + 24).truncatingRemainder(dividingBy: 24) }
        let nightLength = Double((end - start + 24) % 24)
        let intoNight = since(start)
        let f: Double
        if intoNight < nightLength {
            // Dimming over the first hour of the night; full night after that.
            f = min(1, intoNight)
        } else {
            // Brightening over the first hour of the day.
            f = max(0, 1 - since(end))
        }
        return Int((Double(day) + (Double(night) - Double(day)) * f).rounded())
    }

    /// The brightness for the document's settings now, or the device's own when dimming is off.
    public static func brightness(_ doc: DeckDocument, device d: DeckDevice, at date: Date = Date(), calendar: Calendar = .current) -> Int {
        guard doc.value(SettingSpec.named("dimAtNight")!) == .bool(true) else { return d.brightness }
        func n(_ k: String) -> Int { if case .number(let v) = doc.value(SettingSpec.named(k)!) { return Int(v) }; return 0 }
        let c = calendar.dateComponents([.hour, .minute], from: date)
        let hour = Double(c.hour ?? 12) + Double(c.minute ?? 0) / 60
        return brightness(day: d.brightness, night: n("nightBrightness"), start: n("nightStart"), end: n("nightEnd"), hour: hour)
    }
}

/// Which sessions to notify about: each wait once.
public final class NeedsYouWatcher {
    private var notified: Set<String> = []
    private var primed = false
    public init() {}

    /// The sessions that started needing you since the last call. The first call only takes
    /// note, so starting the app does not notify about waits that were already there.
    public func newWaits(_ waiting: [Session]) -> [Session] {
        let ids = Set(waiting.map { "\($0.key)@\($0.since)" })
        let fresh = primed ? waiting.filter { !notified.contains("\($0.key)@\($0.since)") } : []
        notified = ids
        primed = true
        return fresh
    }
}
