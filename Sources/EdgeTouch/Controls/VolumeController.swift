import AudioToolbox
import CoreAudio

protocol SystemControl: AnyObject {
    var isAvailable: Bool { get }
    /// 0...1, or nil when unavailable.
    var level: Double? { get }
    func setLevel(_ value: Double)
}

final class VolumeController: SystemControl {
    private var cachedDevice: AudioDeviceID?
    private var lastMuteState: UInt32?
    private var listenerInstalled = false
    private let listenerQueue = DispatchQueue(label: "com.edgetouch.volume.device", qos: .utility)

    private lazy var defaultDeviceListenerBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        guard let self else { return }
        self.cachedDevice = Self.queryDefaultOutputDevice()
        self.lastMuteState = nil
    }

    init() {
        cachedDevice = Self.queryDefaultOutputDevice()
        installDeviceListener()
    }

    deinit {
        removeDeviceListener()
    }

    private static func queryDefaultOutputDevice() -> AudioDeviceID? {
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

    private func installDeviceListener() {
        guard !listenerInstalled else { return }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            listenerQueue,
            defaultDeviceListenerBlock)
        listenerInstalled = (status == noErr)
    }

    private func removeDeviceListener() {
        guard listenerInstalled else { return }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        AudioObjectRemovePropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            listenerQueue,
            defaultDeviceListenerBlock)
        listenerInstalled = false
    }

    private func currentDevice() -> AudioDeviceID? {
        if let cachedDevice { return cachedDevice }
        let resolved = Self.queryDefaultOutputDevice()
        cachedDevice = resolved
        return resolved
    }

    private func outputAddress(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    var isAvailable: Bool { currentDevice() != nil }

    var level: Double? {
        guard let device = currentDevice() else { return nil }
        var address = outputAddress(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        var volume = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &volume) == noErr
        else { return nil }
        return Double(volume)
    }

    func setLevel(_ value: Double) {
        guard let device = currentDevice() else { return }
        let clamped = min(max(value, 0), 1)
        var address = outputAddress(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        var volume = Float32(clamped)
        AudioObjectSetPropertyData(device, &address, 0, nil,
                                   UInt32(MemoryLayout<Float32>.size), &volume)

        let desiredMute: UInt32 = clamped <= 0.001 ? 1 : 0
        guard desiredMute != lastMuteState else { return }
        var muteAddress = outputAddress(kAudioDevicePropertyMute)
        if AudioObjectHasProperty(device, &muteAddress) {
            var mute = desiredMute
            if AudioObjectSetPropertyData(device, &muteAddress, 0, nil,
                                          UInt32(MemoryLayout<UInt32>.size), &mute) == noErr {
                lastMuteState = desiredMute
            }
        }
    }

    var isMuted: Bool {
        guard let device = currentDevice() else { return false }
        var muteAddress = outputAddress(kAudioDevicePropertyMute)
        guard AudioObjectHasProperty(device, &muteAddress) else {
            return (level ?? 1) <= 0.001
        }
        var mute = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &muteAddress, 0, nil, &size, &mute) == noErr
        else { return false }
        lastMuteState = mute
        return mute != 0
    }

    @discardableResult
    func toggleMute() -> Bool {
        guard let device = currentDevice() else { return false }
        let nextMute = !isMuted
        var muteAddress = outputAddress(kAudioDevicePropertyMute)
        if AudioObjectHasProperty(device, &muteAddress) {
            var mute = UInt32(nextMute ? 1 : 0)
            AudioObjectSetPropertyData(device, &muteAddress, 0, nil,
                                       UInt32(MemoryLayout<UInt32>.size), &mute)
            lastMuteState = mute
            return nextMute
        }
        setLevel(nextMute ? 0 : 0.5)
        return nextMute
    }
}