#if os(macOS)
import CoreAudio

/// The Mac's default sound devices. Bluetooth devices have their address in the UID, e.g. "AA-BB-CC-DD-EE-FF:output".
enum MacAudio {
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    static func outputUID() -> String? { uid(of: defaultDevice(kAudioHardwarePropertyDefaultOutputDevice)) }
    static func inputUID() -> String? { uid(of: defaultDevice(kAudioHardwarePropertyDefaultInputDevice)) }

    /// Whether the Mac has a sound device for this Bluetooth address, which it only has while connected.
    static func hasDevice(bluetoothAddress: String) -> Bool {
        devices().contains { uid(of: $0)?.localizedCaseInsensitiveContains(bluetoothAddress) == true }
    }

    private static func devices() -> [AudioObjectID] {
        var address = property(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var devices = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &devices) == noErr else { return [] }
        return devices
    }

    /// The built-in microphone; nil on Macs without one, such as a Mac mini.
    static func builtInMicrophone() -> AudioObjectID? {
        devices().first { device in
            var address = property(kAudioDevicePropertyTransportType)
            var transport: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &transport) == noErr,
                  transport == kAudioDeviceTransportTypeBuiltIn else { return false }
            var streams = property(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput)
            var streamsSize: UInt32 = 0
            return AudioObjectGetPropertyDataSize(device, &streams, 0, nil, &streamsSize) == noErr && streamsSize > 0
        }
    }

    static func setInput(_ device: AudioObjectID) -> Bool {
        var address = property(kAudioHardwarePropertyDefaultInputDevice)
        var device = device
        return AudioObjectSetPropertyData(system, &address, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &device) == noErr
    }

    static func onInputChange(_ handler: @escaping () -> Void) {
        var address = property(kAudioHardwarePropertyDefaultInputDevice)
        AudioObjectAddPropertyListenerBlock(system, &address, .main) { _, _ in handler() }
    }

    private static func property(_ selector: AudioObjectPropertySelector,
                                 scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func defaultDevice(_ selector: AudioObjectPropertySelector) -> AudioObjectID {
        var address = property(selector)
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(system, &address, 0, nil, &size, &device)
        return device
    }

    private static func uid(of device: AudioObjectID) -> String? {
        var address = property(kAudioDevicePropertyDeviceUID)
        var uid: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &uid) == noErr else { return nil }
        return uid?.takeRetainedValue() as String?
    }
}
#endif
