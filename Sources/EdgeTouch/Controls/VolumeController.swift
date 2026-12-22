import AudioToolbox
import CoreAudio

protocol SystemControl: AnyObject {
    var isAvailable: Bool { get }
    /// 0...1, or nil when unavailable.
    var level: Double? { get }
    func setLevel(_ value: Double)
}

final class VolumeController: SystemControl {
    private var device: AudioDeviceID? {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
        return status == noErr && id != 0 ? id : nil
    }

    private func outputAddress(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    var isAvailable: Bool { level != nil }

    var level: Double? {
        guard let device else { return nil }
        var address = outputAddress(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        var volume = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &volume) == noErr
        else { return nil }
        return Double(volume)
    }

    func setLevel(_ value: Double) {
        guard let device else { return }
        var address = outputAddress(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        var volume = Float32(value)
        AudioObjectSetPropertyData(device, &address, 0, nil,
                                   UInt32(MemoryLayout<Float32>.size), &volume)
        var muteAddress = outputAddress(kAudioDevicePropertyMute)
        var mute = UInt32(value <= 0.001 ? 1 : 0)
        if AudioObjectHasProperty(device, &muteAddress) {
            AudioObjectSetPropertyData(device, &muteAddress, 0, nil,
                                       UInt32(MemoryLayout<UInt32>.size), &mute)
        }
    }

    var isMuted: Bool {
        guard let device else { return false }
        var muteAddress = outputAddress(kAudioDevicePropertyMute)
        guard AudioObjectHasProperty(device, &muteAddress) else {
            return (level ?? 1) <= 0.001
        }
        var mute = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &muteAddress, 0, nil, &size, &mute) == noErr
        else { return false }
        return mute != 0
    }

    @discardableResult
    func toggleMute() -> Bool {
        guard let device else { return false }
        let nextMute = !isMuted
        var muteAddress = outputAddress(kAudioDevicePropertyMute)
        if AudioObjectHasProperty(device, &muteAddress) {
            var mute = UInt32(nextMute ? 1 : 0)
            AudioObjectSetPropertyData(device, &muteAddress, 0, nil,
                                       UInt32(MemoryLayout<UInt32>.size), &mute)
            return nextMute
        }
        setLevel(nextMute ? 0 : 0.5)
        return nextMute
    }
}
