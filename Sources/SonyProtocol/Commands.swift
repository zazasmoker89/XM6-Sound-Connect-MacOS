import Foundation

/// A request to send to the headphones: a message type plus its payload.
/// The first payload byte is the command code.
public struct Command: Equatable, Sendable, CustomStringConvertible {
    public var type: MessageType
    public var payload: [UInt8]

    public init(_ type: MessageType, _ payload: [UInt8]) {
        self.type = type
        self.payload = payload
    }

    /// A command on the main (`command1`) channel.
    public init(_ payload: [UInt8]) {
        self.init(.command1, payload)
    }

    public var description: String { "Command(\(type), \(payload.hex))" }
}

/// Command codes for protocol "v2" devices (WH-1000XM5/XM6, WF-1000XM4/XM5, LinkBuds...).
///
/// Most features follow the pattern GET = n, RET = n+1, SET = n+2, NOTIFY = n+3.
/// The second payload byte selects which setting the command refers to.
enum Code {
    // Main channel (command1)
    static let initRequest: UInt8 = 0x00
    static let initReply: UInt8 = 0x01
    static let firmwareGet: UInt8 = 0x04
    static let firmwareRet: UInt8 = 0x05
    static let supportGet: UInt8 = 0x06
    static let supportRet: UInt8 = 0x07

    static let codecGet: UInt8 = 0x12
    static let codecRet: UInt8 = 0x13
    static let codecNotify: UInt8 = 0x15

    static let batteryGet: UInt8 = 0x22
    static let batteryRet: UInt8 = 0x23
    static let powerSet: UInt8 = 0x24
    static let batteryNotify: UInt8 = 0x25

    static let powerOptionGet: UInt8 = 0x26
    static let powerOptionRet: UInt8 = 0x27
    static let powerOptionSet: UInt8 = 0x28
    static let powerOptionNotify: UInt8 = 0x29

    static let equalizerStatusGet: UInt8 = 0x52
    static let equalizerStatusRet: UInt8 = 0x53
    static let equalizerStatusNotify: UInt8 = 0x55
    static let equalizerGet: UInt8 = 0x56
    static let equalizerRet: UInt8 = 0x57
    static let equalizerSet: UInt8 = 0x58
    static let equalizerNotify: UInt8 = 0x59

    static let ambientGet: UInt8 = 0x66
    static let ambientRet: UInt8 = 0x67
    static let ambientSet: UInt8 = 0x68
    static let ambientNotify: UInt8 = 0x69

    static let playStatusGet: UInt8 = 0xa2
    static let playStatusRet: UInt8 = 0xa3
    static let playStatusSet: UInt8 = 0xa4
    static let playStatusNotify: UInt8 = 0xa5
    static let playParamGet: UInt8 = 0xa6
    static let playParamRet: UInt8 = 0xa7
    static let playParamSet: UInt8 = 0xa8
    static let playParamNotify: UInt8 = 0xa9

    static let generalGet: UInt8 = 0xd6
    static let generalRet: UInt8 = 0xd7
    static let generalSet: UInt8 = 0xd8
    static let generalNotify: UInt8 = 0xd9

    static let audioGet: UInt8 = 0xe6
    static let audioRet: UInt8 = 0xe7
    static let audioSet: UInt8 = 0xe8
    static let audioNotify: UInt8 = 0xe9

    static let systemGet: UInt8 = 0xf6
    static let systemRet: UInt8 = 0xf7
    static let systemSet: UInt8 = 0xf8
    static let systemNotify: UInt8 = 0xf9

    static let systemExtGet: UInt8 = 0xfa
    static let systemExtRet: UInt8 = 0xfb
    static let systemExtSet: UInt8 = 0xfc
    static let systemExtNotify: UInt8 = 0xfd

    // Secondary channel (command2)
    static let peripheralStatusGet: UInt8 = 0x32
    static let peripheralStatusRet: UInt8 = 0x33
    static let peripheralStatusSet: UInt8 = 0x34
    static let peripheralStatusNotify: UInt8 = 0x35
    static let peripheralGet: UInt8 = 0x36
    static let peripheralRet: UInt8 = 0x37
    static let peripheralNotify: UInt8 = 0x39
    static let peripheralExtSet: UInt8 = 0x3c
    static let peripheralExtNotify: UInt8 = 0x3d

    static let voiceGuidanceGet: UInt8 = 0x46
    static let voiceGuidanceRet: UInt8 = 0x47
    static let voiceGuidanceSet: UInt8 = 0x48
    static let voiceGuidanceNotify: UInt8 = 0x49

    static let safeListeningGet: UInt8 = 0x5a
    static let safeListeningRet: UInt8 = 0x5b
}

/// Sub-selectors (second payload byte).
enum Inquiry {
    // Noise cancelling / ambient sound variants
    /// NC + ambient (7 bytes; an 8-byte form adds a wind-noise byte).
    static let ambientBasic: UInt8 = 0x15
    /// Dual NC + ambient (WH-1000XM5).
    static let ambientDual: UInt8 = 0x17
    /// Dual NC + ambient + auto ambient sound (WH-1000XM6).
    static let ambientAuto: UInt8 = 0x19
    static let noiseButton: UInt8 = 0x30

    static let pauseWhenTakenOff: UInt8 = 0x01
    static let speakToChat: UInt8 = 0x0c

    static let autoPowerOff: UInt8 = 0x04
    static let autoPowerOffWithWearing: UInt8 = 0x05

    static let playback: UInt8 = 0x01
    static let musicVolume: UInt8 = 0x20

    static let connectionMode: UInt8 = 0x00
    static let dsee: UInt8 = 0x01
    static let cinema: UInt8 = 0x04
    static let backgroundMusic: UInt8 = 0x09

    static let captureVoice: UInt8 = 0xd1
    static let multipoint: UInt8 = 0xd2
    static let touchPanel: UInt8 = 0xd3

    static let voiceGuidance: UInt8 = 0x01
    static let voiceGuidanceVolume: UInt8 = 0x20

    static let devicesClassic: UInt8 = 0x00
    static let sourceSwitch: UInt8 = 0x01
    static let devicesWithClass: UInt8 = 0x02
}

/// Booleans on v2 devices: 0x00 = enabled/on, 0x01 = disabled/off.
func flag(_ enabled: Bool) -> UInt8 { enabled ? 0x00 : 0x01 }

extension Command {
    public static let initialize = Command([Code.initRequest, 0x00])
    public static let supportedFunctions1 = Command([Code.supportGet, 0x00])
    public static let supportedFunctions2 = Command(.command2, [Code.supportGet, 0x00])
    public static let firmwareVersion = Command([Code.firmwareGet, 0x02])
    public static let modelName = Command([Code.firmwareGet, 0x01])
    public static let modelColor = Command([Code.firmwareGet, 0x03])
    public static let audioCodec = Command([Code.codecGet, 0x02])
    public static let battery = Command([Code.batteryGet, 0x00])
    public static let equalizerStatus = Command([Code.equalizerStatusGet, 0x00])
    public static let equalizer = Command([Code.equalizerGet, 0x00])
    public static let noiseButton = Command([Code.ambientGet, Inquiry.noiseButton])
    public static let speakToChatEnabled = Command([Code.systemGet, Inquiry.speakToChat])
    public static let speakToChatConfig = Command([Code.systemExtGet, Inquiry.speakToChat])
    public static let pauseWhenTakenOff = Command([Code.systemGet, Inquiry.pauseWhenTakenOff])
    public static let voiceGuidance = Command(.command2, [Code.voiceGuidanceGet, Inquiry.voiceGuidance])
    public static let voiceGuidanceVolume = Command(.command2, [Code.voiceGuidanceGet, Inquiry.voiceGuidanceVolume])
    public static let playbackStatus = Command([Code.playStatusGet, Inquiry.playback])
    public static let nowPlaying = Command([Code.playParamGet, Inquiry.playback])
    public static let volume = Command([Code.playParamGet, Inquiry.musicVolume])
    public static let backgroundMusic = Command([Code.audioGet, Inquiry.backgroundMusic])
    public static let cinema = Command([Code.audioGet, Inquiry.cinema])
    public static let dsee = Command([Code.audioGet, Inquiry.dsee])
    public static let connectionPriority = Command([Code.audioGet, Inquiry.connectionMode])
    public static let powerOff = Command([Code.powerSet, 0x03, 0x01])

    public static func ambientSound(inquiry: UInt8) -> Command {
        Command([Code.ambientGet, inquiry])
    }

    public static func automaticPowerOff(inquiry: UInt8) -> Command {
        Command([Code.powerOptionGet, inquiry])
    }

    /// - Parameter inquiry: 0x00-0x03, the model's safe-listening variant.
    public static func soundPressure(inquiry: UInt8) -> Command {
        Command(.command2, [Code.safeListeningGet, inquiry])
    }

    public static func generalSetting(_ inquiry: UInt8) -> Command {
        Command([Code.generalGet, inquiry])
    }

    public static func sourceDevices(inquiry: UInt8) -> Command {
        Command(.command2, [Code.peripheralGet, inquiry])
    }

    public static func pairingMode(inquiry: UInt8) -> Command {
        Command(.command2, [Code.peripheralStatusGet, inquiry])
    }

    /// Sets noise cancelling / ambient sound in the layout the device reported.
    ///
    /// - 0x19 (9 bytes): [68, 19, committed, on, mode(0 NC/1 ambient), voice, level, auto, sensitivity]
    /// - 8-byte form:   [68, inq, committed, on, ambient, ncMode(0x02), voice, level]
    /// - 7-byte form:   [68, inq, committed, on, ambient, voice, level]
    /// - Parameter committed: false while a slider is being dragged.
    public static func setAmbientSound(_ value: AmbientSoundControl, inquiry: UInt8, length: Int = 7, committed: Bool = true) -> Command {
        var p: [UInt8] = [
            Code.ambientSet,
            inquiry,
            committed ? 0x01 : 0x00,
            value.mode == .off ? 0x00 : 0x01,
            value.mode == .ambientSound ? 0x01 : 0x00,
        ]
        if inquiry != Inquiry.ambientAuto && length >= 8 {
            p.append(0x02) // regular NC (0x03 would be wind-noise reduction)
        }
        p.append(value.focusOnVoice ? 0x01 : 0x00)
        p.append(UInt8(clamping: value.level.clamped(to: AmbientSoundControl.levelRange)))
        if inquiry == Inquiry.ambientAuto {
            p.append(value.autoAmbient == true ? 0x01 : 0x00)
            p.append(value.autoAmbientSensitivity)
        }
        return Command(p)
    }

    public static func setNoiseButton(_ function: NoiseButtonFunction) -> Command {
        Command([Code.ambientSet, Inquiry.noiseButton, function.rawValue])
    }

    public static func setEqualizerPreset(_ preset: EqualizerPreset) -> Command {
        Command([Code.equalizerSet, 0x00, preset.rawValue, 0x00])
    }

    /// Sets the band levels, stored under `equalizer.preset`.
    ///
    /// 5-band layout: [0x58, 0x00, preset, 6, clearBass+10, b1+10 ... b5+10]
    /// 10-band layout: [0x58, 0x00, preset, 10, b1+6 ... b10+6]
    public static func setEqualizerBands(_ equalizer: Equalizer) -> Command {
        let layout = equalizer.layout
        var values: [Int] = []
        if layout.hasClearBass { values.append(equalizer.clearBass) }
        for i in 0..<layout.bandCount {
            values.append(i < equalizer.bands.count ? equalizer.bands[i] : 0)
        }
        var p: [UInt8] = [Code.equalizerSet, 0x00, equalizer.preset.rawValue, UInt8(values.count)]
        p += values.map { UInt8($0.clamped(to: layout.range) + layout.offset) }
        return Command(p)
    }

    public static func setSpeakToChat(enabled: Bool) -> Command {
        Command([Code.systemSet, Inquiry.speakToChat, flag(enabled), 0x01])
    }

    public static func setSpeakToChatConfig(_ config: SpeakToChatConfig) -> Command {
        Command([Code.systemExtSet, Inquiry.speakToChat, config.sensitivity.rawValue, config.timeout.rawValue])
    }

    public static func setPauseWhenTakenOff(_ enabled: Bool) -> Command {
        Command([Code.systemSet, Inquiry.pauseWhenTakenOff, flag(enabled)])
    }

    public static func setAutomaticPowerOff(_ value: AutomaticPowerOff, inquiry: UInt8 = 0x05 /* Inquiry.autoPowerOffWithWearing */) -> Command {
        Command([Code.powerOptionSet, inquiry, value.code.0, value.code.1])
    }

    public static func setVoiceGuidance(_ enabled: Bool) -> Command {
        Command(.command2, [Code.voiceGuidanceSet, Inquiry.voiceGuidance, flag(enabled)])
    }

    /// - Parameter volume: -2...+2. A short beep plays at the new volume.
    public static func setVoiceGuidanceVolume(_ volume: Int) -> Command {
        Command(.command2, [Code.voiceGuidanceSet, Inquiry.voiceGuidanceVolume,
                            UInt8(bitPattern: Int8(volume.clamped(to: -2...2))), 0x00])
    }

    public static func setBackgroundMusic(_ enabled: Bool, room: RoomSize) -> Command {
        Command([Code.audioSet, Inquiry.backgroundMusic, flag(enabled), room.rawValue])
    }

    public static func setCinema(_ enabled: Bool) -> Command {
        Command([Code.audioSet, Inquiry.cinema, flag(enabled)])
    }

    public static func setDSEE(_ enabled: Bool) -> Command {
        // 0x01 = auto, 0x00 = off (not the usual inverted flag)
        Command([Code.audioSet, Inquiry.dsee, enabled ? 0x01 : 0x00])
    }

    public static func setConnectionPriority(_ value: ConnectionPriority) -> Command {
        Command([Code.audioSet, Inquiry.connectionMode, value.rawValue])
    }

    /// Capture voice during calls (0xd1), multipoint (0xd2) or the touch panel (0xd3).
    public static func setGeneralSetting(_ inquiry: UInt8, _ enabled: Bool) -> Command {
        Command([Code.generalSet, inquiry, 0x00, flag(enabled)])
    }

    /// - Parameter volume: 0...30
    public static func setVolume(_ volume: Int) -> Command {
        Command([Code.playParamSet, Inquiry.musicVolume, UInt8(volume.clamped(to: 0...30))])
    }

    public static func playback(_ command: PlaybackCommand) -> Command {
        Command([Code.playStatusSet, Inquiry.playback, 0x00, command.rawValue])
    }

    /// Puts the headphones in pairing mode so a new phone or computer can pair.
    public static func startPairing(inquiry: UInt8) -> Command {
        Command(.command2, [Code.peripheralStatusSet, inquiry, 0x01, 0x00])
    }

    /// Connects (`connect: true`) or disconnects a paired source device.
    public static func setSourceConnected(_ address: String, connect: Bool, inquiry: UInt8) -> Command {
        Command(.command2, [Code.peripheralExtSet, inquiry, connect ? 0x01 : 0x00] + Array(address.utf8.prefix(17)))
    }

    /// Moves playback to another connected device (multipoint).
    public static func switchPlayback(to address: String) -> Command {
        Command(.command2, [Code.peripheralExtSet, Inquiry.sourceSwitch] + Array(address.utf8.prefix(17)))
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}
