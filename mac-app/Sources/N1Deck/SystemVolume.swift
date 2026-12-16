// The Mac's output volume, for the knob's volume mode, through Core Audio.
import AudioToolbox
import CoreAudio
import Foundation

enum SystemVolume {
    static let stepSize: Float32 = 0.03

    static var device: AudioObjectID? {
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id) == noErr,
              id != kAudioObjectUnknown else { return nil }
        return id
    }

    static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }

    static func get<T>(_ selector: AudioObjectPropertySelector, _ zero: T) -> T? {
        guard let dev = device else { return nil }
        var addr = address(selector)
        var value = zero
        var size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &value) == noErr ? value : nil
    }

    static func set<T>(_ selector: AudioObjectPropertySelector, _ value: T) {
        guard let dev = device else { return }
        var addr = address(selector)
        var v = value
        AudioObjectSetPropertyData(dev, &addr, 0, nil, UInt32(MemoryLayout<T>.size), &v)
    }

    /// The volume in percent, or nil when the output has no volume control.
    static func level() -> Int? {
        get(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, Float32(0)).map { Int(($0 * 100).rounded()) }
    }

    /// Up or down a step; unmutes. Returns the new level.
    static func step(_ d: Int) -> Int? {
        guard let v = get(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, Float32(0)) else { return nil }
        set(kAudioDevicePropertyMute, UInt32(0))
        set(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, min(1, max(0, v + Float32(d) * stepSize)))
        return level()
    }

    /// Mute or unmute. Returns the level, or 0 while muted.
    static func toggleMute() -> Int? {
        let muted = (get(kAudioDevicePropertyMute, UInt32(0)) ?? 0) != 0
        set(kAudioDevicePropertyMute, UInt32(muted ? 0 : 1))
        return muted ? level() : 0
    }
}
