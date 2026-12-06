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

/// Command codes for protocol "v2" devices (WH-1000XM5, WH-1000XM6, WF-1000XM5, LinkBuds...).
///
/// Most features follow the pattern GET = n, RET = n+1, SET = n+2, NOTIFY = n+3.
/// The second payload byte selects which setting the command refers to.
enum Code {
    static let initRequest: UInt8 = 0x00
    static let initReply: UInt8 = 0x01
    static let firmwareGet: UInt8 = 0x04
    static let firmwareRet: UInt8 = 0x05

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

    static let equalizerGet: UInt8 = 0x56
    static let equalizerRet: UInt8 = 0x57
    static let equalizerSet: UInt8 = 0x58
    static let equalizerNotify: UInt8 = 0x59

    static let ambientGet: UInt8 = 0x66
    static let ambientRet: UInt8 = 0x67
    static let ambientSet: UInt8 = 0x68
    static let ambientNotify: UInt8 = 0x69

    static let systemGet: UInt8 = 0xf6
    static let systemRet: UInt8 = 0xf7
    static let systemSet: UInt8 = 0xf8
    static let systemNotify: UInt8 = 0xf9

    static let systemExtGet: UInt8 = 0xfa
    static let systemExtRet: UInt8 = 0xfb
    static let systemExtSet: UInt8 = 0xfc
    static let systemExtNotify: UInt8 = 0xfd

    // On the command2 channel
    static let voiceGuidanceGet: UInt8 = 0x46
    static let voiceGuidanceRet: UInt8 = 0x47
    static let voiceGuidanceSet: UInt8 = 0x48
    static let voiceGuidanceNotify: UInt8 = 0x49
}

/// Sub-selectors (second payload byte).
enum Inquiry {
    /// Noise cancelling + ambient sound, without wind-noise mode.
    static let ambientBasic: UInt8 = 0x15
    /// Noise cancelling + ambient sound, newer variant with an extra NC-mode byte.
    static let ambientExtended: UInt8 = 0x17

    static let pauseWhenTakenOff: UInt8 = 0x01
    static let automaticPowerOff: UInt8 = 0x05
    static let speakToChat: UInt8 = 0x0c
}

extension Command {
    public static let initialize = Command([Code.initRequest, 0x00])
    public static let firmwareVersion = Command([Code.firmwareGet, 0x02])
    public static let audioCodec = Command([Code.codecGet, 0x02])
    public static let battery = Command([Code.batteryGet, 0x00])
    public static let equalizer = Command([Code.equalizerGet, 0x00])
    public static let speakToChatEnabled = Command([Code.systemGet, Inquiry.speakToChat])
    public static let speakToChatConfig = Command([Code.systemExtGet, Inquiry.speakToChat])
    public static let pauseWhenTakenOff = Command([Code.powerOptionGet, Inquiry.pauseWhenTakenOff])
    public static let automaticPowerOff = Command([Code.powerOptionGet, Inquiry.automaticPowerOff])
    public static let voiceGuidance = Command(.command2, [Code.voiceGuidanceGet, 0x01])
    public static let powerOff = Command([Code.powerSet, 0x03, 0x01])

    public static func ambientSound(extended: Bool) -> Command {
        Command([Code.ambientGet, extended ? Inquiry.ambientExtended : Inquiry.ambientBasic])
    }

    /// Sets noise cancelling / ambient sound.
    ///
    /// - Parameter extended: use the 8-byte variant (inquiry 0x17) the device reported.
    /// - Parameter committed: false while a slider is being dragged.
    public static func setAmbientSound(_ value: AmbientSoundControl, extended: Bool, committed: Bool = true) -> Command {
        var p: [UInt8] = [
            Code.ambientSet,
            extended ? Inquiry.ambientExtended : Inquiry.ambientBasic,
            committed ? 0x01 : 0x00,
            value.mode == .off ? 0x00 : 0x01,
            value.mode == .ambientSound ? 0x01 : 0x00,
        ]
        if extended {
            p.append(0x02) // regular NC (0x03 would be wind-noise reduction on devices that have it)
        }
        p.append(value.focusOnVoice ? 0x01 : 0x00)
        p.append(UInt8(clamping: value.level.clamped(to: AmbientSoundControl.levelRange)))
        return Command(p)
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

    // Several boolean settings on v2 devices use 0x00 = enabled, 0x01 = disabled.

    public static func setSpeakToChat(enabled: Bool) -> Command {
        Command([Code.systemSet, Inquiry.speakToChat, enabled ? 0x00 : 0x01, 0x01])
    }

    public static func setSpeakToChatConfig(_ config: SpeakToChatConfig) -> Command {
        Command([Code.systemExtSet, Inquiry.speakToChat, config.sensitivity.rawValue, config.timeout.rawValue])
    }

    public static func setPauseWhenTakenOff(_ enabled: Bool) -> Command {
        Command([Code.systemSet, Inquiry.pauseWhenTakenOff, enabled ? 0x00 : 0x01])
    }

    public static func setAutomaticPowerOff(_ value: AutomaticPowerOff) -> Command {
        Command([Code.powerOptionSet, Inquiry.automaticPowerOff, value.code.0, value.code.1])
    }

    public static func setVoiceGuidance(_ enabled: Bool) -> Command {
        Command(.command2, [Code.voiceGuidanceSet, 0x01, enabled ? 0x00 : 0x01])
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}
