// Finds the pad over IOKit HID, opens its vendor collection, and reports it coming and going.
// Measured on the real device: interface 0, usage page 0xFFA0, 512-byte input reports,
// 1024-byte output reports, no feature reports. Opening it is exclusive, like hidapi.
import Foundation
import IOKit.hid

public final class HIDPad {
    public enum Status: Equatable {
        case waiting            // not plugged in, or not yet seen
        case connected
        case failed(String)     // seen but could not be opened
    }

    public let profile: DeviceProfile
    private let log: (String) -> Void
    private var manager: IOHIDManager?
    private var device: IOHIDDevice?
    private var inputBuffer: UnsafeMutablePointer<UInt8>?
    private var writer: DeviceWriter?

    public private(set) var connection: PadConnection?
    /// Called on the main thread.
    public var onStatus: ((Status) -> Void)?
    public var onConnect: ((PadConnection) -> Void)?
    public var onEvents: (([PadProtocol.Event]) -> Void)?

    public init(profile: DeviceProfile, log: @escaping (String) -> Void) {
        self.profile = profile
        self.log = log
    }

    /// Start watching for the pad on the main run loop.
    public func start() {
        guard manager == nil else { return }
        let m = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        // Match the pad, then keep only its vendor collection in attach(): the first match is
        // often the fake keyboard on another interface.
        let match: [String: Any] = [kIOHIDVendorIDKey: profile.vendorId, kIOHIDProductIDKey: profile.productId]
        IOHIDManagerSetDeviceMatching(m, match as CFDictionary)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(m, { ctx, _, _, dev in
            Unmanaged<HIDPad>.fromOpaque(ctx!).takeUnretainedValue().attach(dev)
        }, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(m, { ctx, _, _, dev in
            Unmanaged<HIDPad>.fromOpaque(ctx!).takeUnretainedValue().detach(dev)
        }, ctx)
        IOHIDManagerScheduleWithRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerOpen(m, IOOptionBits(kIOHIDOptionsTypeNone))
        manager = m
        onStatus?(.waiting)
    }

    /// Say goodbye to the pad (idle logo, panel off) and let it go.
    public func stop() {
        connection?.shutdown()
        release()
        if let m = manager {
            IOHIDManagerUnscheduleFromRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerClose(m, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        manager = nil
    }

    private func attach(_ dev: IOHIDDevice) {
        guard device == nil else { return }
        let page = (IOHIDDeviceGetProperty(dev, kIOHIDPrimaryUsagePageKey as CFString) as? NSNumber)?.intValue ?? 0
        guard page == profile.usagePage || page >= 0xFF00 else { return }
        let rc = IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
        guard rc == kIOReturnSuccess else {
            let why = rc == kIOReturnNotPermitted
                ? "macOS refused access to the pad (Input Monitoring?)"
                : String(format: "could not open the pad (IOReturn 0x%08x)", rc)
            log(why)
            onStatus?(.failed(why))
            return
        }
        device = dev
        let size = profile.inputReportSize
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: size)
        inputBuffer = buffer
        IOHIDDeviceRegisterInputReportCallback(dev, buffer, size, { ctx, _, _, _, _, report, length in
            let pad = Unmanaged<HIDPad>.fromOpaque(ctx!).takeUnretainedValue()
            pad.received(Array(UnsafeBufferPointer(start: report, count: length)))
        }, Unmanaged.passUnretained(self).toOpaque())

        let w = DeviceWriter(device: dev)
        writer = w
        let conn = PadConnection(profile: profile, writer: w, log: log)
        connection = conn
        log("opened the pad (\(String(format: "%04x:%04x", profile.vendorId, profile.productId)), usage page \(String(format: "0x%04x", page)))")
        onStatus?(.connected)
        onConnect?(conn)
    }

    /// Read the firmware version: a GET_REPORT for input report 0, which only reads. It runs on
    /// the write queue between writes, so it never lands inside an image, and off the main thread
    /// so a pad that does not answer cannot stall the app.
    public func readFirmware(_ done: @escaping (String) -> Void) {
        guard let dev = device, let conn = connection else { return }
        let size = profile.inputReportSize
        conn.between {
            var buffer = [UInt8](repeating: 0, count: size)
            var length = CFIndex(size)
            let rc = IOHIDDeviceGetReport(dev, kIOHIDReportTypeInput, 0, &buffer, &length)
            let text = rc == kIOReturnSuccess ? Health.firmwareText(Array(buffer.prefix(Int(length)))) : ""
            DispatchQueue.main.async { done(text) }
        }
    }

    private func detach(_ dev: IOHIDDevice) {
        guard let current = device, CFEqual(current, dev) else { return }
        log("pad disconnected; waiting for it to come back")
        connection?.close()
        release()
        onStatus?(.waiting)
    }

    private func release() {
        if let dev = device {
            IOHIDDeviceRegisterInputReportCallback(dev, inputBuffer!, profile.inputReportSize, nil, nil)
            IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        device = nil
        connection = nil
        writer = nil
        // Input callbacks run on the main run loop, like this, so none can still be using it.
        inputBuffer?.deallocate()
        inputBuffer = nil
    }

    private func received(_ report: [UInt8]) {
        guard let conn = connection else { return }
        let events = conn.handle(report: report)
        if !events.isEmpty { onEvents?(events) }
    }
}

/// Writes output reports with report ID 0, which IOKit takes without the ID byte.
final class DeviceWriter: ReportWriter {
    private let device: IOHIDDevice
    init(device: IOHIDDevice) { self.device = device }

    struct WriteError: Error, CustomStringConvertible {
        let code: IOReturn
        var description: String { String(format: "IOHIDDeviceSetReport returned 0x%08x", code) }
    }

    func write(_ report: Data) throws {
        let rc = report.withUnsafeBytes { raw in
            IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, 0, raw.bindMemory(to: UInt8.self).baseAddress!, raw.count)
        }
        if rc != kIOReturnSuccess { throw WriteError(code: rc) }
    }
}
