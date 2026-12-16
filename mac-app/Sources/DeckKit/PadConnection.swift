// One open pad: a single serial write queue, the keep-alive, and input decoding.
// The transport (IOKit in HIDPad.swift, a recorder in tests) only has to write one
// padded output report at a time.
import Foundation

public protocol ReportWriter: AnyObject {
    /// Write one full-size output report (report ID 0 is implied, not included).
    func write(_ report: Data) throws
}

public final class PadConnection {
    public let profile: DeviceProfile
    private let writer: ReportWriter
    private let log: (String) -> Void
    /// Everything that writes goes through this queue. The firmware corrupts a frame if a
    /// keep-alive lands between an image header and its chunks, so a sequence is one block.
    private let queue = DispatchQueue(label: "pad.write")
    private var keepAliveTimer: DispatchSourceTimer?
    private var held = Set<String>()
    private var closed = false

    public init(profile: DeviceProfile, writer: ReportWriter, log: @escaping (String) -> Void = { _ in }) {
        self.profile = profile
        self.writer = writer
        self.log = log
    }

    /// Play steps in order, as one uninterruptible block on the write queue.
    public func play(_ steps: [PadProtocol.Step], completion: (() -> Void)? = nil) {
        queue.async { [self] in
            for step in steps {
                switch step {
                case .pause(let s): Thread.sleep(forTimeInterval: s)
                case .send(let payload): send(payload)
                }
            }
            completion?()
        }
    }

    /// Run work between writes, never inside a sequence (for a read such as the firmware version).
    public func between(_ work: @escaping () -> Void) { queue.async(execute: work) }

    /// Block until everything queued so far has been written.
    public func flush() { queue.sync {} }

    private func send(_ payload: Data) {
        guard !closed else { return }
        guard payload.count <= profile.outputReportSize else {
            log("payload of \(payload.count) bytes exceeds the \(profile.outputReportSize)-byte report")
            return
        }
        // Reports shorter than the full length are silently ignored by the firmware.
        var report = payload
        report.append(Data(count: profile.outputReportSize - payload.count))
        do { try writer.write(report) } catch { log("write failed: \(error)") }
    }

    public func open(config: DeckConfig, completion: (() -> Void)? = nil) {
        play(PadProtocol.initSteps(modeByte: config.modeByte, brightness: config.brightness), completion: completion)
        startKeepAlive()
    }

    private func startKeepAlive() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + PadProtocol.keepAliveInterval, repeating: PadProtocol.keepAliveInterval)
        timer.setEventHandler { [weak self] in self?.send(PadProtocol.keepAlive()) }
        timer.resume()
        keepAliveTimer = timer
    }

    public func setKeyImage(_ index: Int, jpeg: Data) {
        play(PadProtocol.imageSteps(jpeg, slot: profile.slot(forKey: index)))
    }

    public func setStripImage(_ i: Int, jpeg: Data) {
        play(PadProtocol.imageSteps(jpeg, slot: profile.slot(forStrip: i)))
    }

    public func setBrightness(_ percent: Int) { play([.send(PadProtocol.brightness(percent))]) }
    public func sleepPanel() { play(PadProtocol.sleepSteps()) }
    public func wakePanel(brightness percent: Int) { play(PadProtocol.wakeSteps(brightness: percent)) }

    /// Back to the idle logo and sleep the panel, then stop writing. Waits until it is sent.
    public func shutdown() {
        keepAliveTimer?.cancel()
        keepAliveTimer = nil
        play(PadProtocol.shutdownSteps())
        flush()
        closed = true
    }

    /// The pad went away: stop writing without trying to say goodbye.
    public func close() {
        keepAliveTimer?.cancel()
        keepAliveTimer = nil
        queue.async { [self] in closed = true }
    }

    /// Decode one input report. Held keys repeat, so that is collapsed to one down and one up.
    public func handle(report: [UInt8]) -> [PadProtocol.Event] {
        var out: [PadProtocol.Event] = []
        for event in PadProtocol.decode(report, profile: profile) {
            switch event {
            case .key(let i, let down), .round(let i, let down):
                let id: String
                if case .key = event { id = "key:\(i)" } else { id = "round:\(i)" }
                if down {
                    if held.contains(id) { continue }
                    held.insert(id)
                } else {
                    if !held.contains(id) { continue }
                    held.remove(id)
                }
                out.append(event)
            case .unknown(let id, let down):
                log(String(format: "unmapped control id 0x%02x %@", id, down ? "down" : "up"))
            default:
                out.append(event)
            }
        }
        return out
    }
}
