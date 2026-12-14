import Foundation

/// Protocol "v1": WH-1000XM3, WH-1000XM4, WF-1000XM3 and similar.
///
/// Same framing as v2, but other codes and booleans are not inverted (0x01 = on).
/// Source: Gadgetbridge's Sony v1 implementation (protocol facts only).
public enum V1 {
    /// Band edits are stored as Sony's "Manual" preset.
    public static let customPreset = EqualizerPreset.custom

    static let battery = Command([0x10, 0x00])
    static let equalizer = Command([0x56, 0x01])
    static let powerOff = Command([0x22, 0x00, 0x01])

    static let refreshCommands: [Command] = [
        .firmwareVersion,
        Command([0x18, 0x00]),           // codec
        battery,
        Command([0x66, 0x02]),           // noise cancelling / ambient
        equalizer,
        Command([0xf6, 0x05]),           // speak-to-chat
        Command([0xfa, 0x05]),           // speak-to-chat config
        Command([0xf6, 0x03]),           // pause when taken off
        Command([0xf6, 0x04]),           // automatic power off
        Command([0xd6, 0xd2]),           // touch panel
        Command([0xe6, 0x02]),           // DSEE
        Command(.command2, [0x46, 0x01, 0x01]), // voice guidance
    ]

    private static func bit(_ on: Bool) -> UInt8 { on ? 0x01 : 0x00 }

    static func setAmbientSound(_ v: AmbientSoundControl) -> Command {
        let nc = v.mode == .noiseCancelling
        return Command([0x68, 0x02, v.mode == .off ? 0x00 : 0x11, 0x00, bit(nc), 0x01,
                        bit(v.focusOnVoice), nc ? 0x00 : UInt8(v.level.clamped(to: AmbientSoundControl.levelRange))])
    }

    static func setEqualizerPreset(_ preset: EqualizerPreset) -> Command {
        Command([0x58, 0x01, preset.rawValue, 0x00])
    }

    static func setEqualizerBands(_ eq: Equalizer) -> Command {
        let values = ([eq.clearBass] + eq.bands.prefix(5)).map { UInt8(($0 + 10).clamped(to: 0...20)) }
        return Command([0x58, 0x01, 0xff, 0x06] + values)
    }

    static func setSpeakToChat(_ on: Bool) -> Command { Command([0xf8, 0x05, 0x01, bit(on)]) }

    static func setSpeakToChatConfig(_ c: SpeakToChatConfig) -> Command {
        // [.., sensitivity, voice focus (unused), timeout]
        Command([0xfc, 0x05, 0x00, c.sensitivity.rawValue, 0x00, c.timeout.rawValue])
    }

    static func setPauseWhenTakenOff(_ on: Bool) -> Command { Command([0xf8, 0x03, 0x00, bit(on)]) }

    static func setAutomaticPowerOff(_ v: AutomaticPowerOff) -> Command {
        Command([0xf8, 0x04, 0x01, v.code.0, v.code.1])
    }

    static func setTouchPanel(_ on: Bool) -> Command { Command([0xd8, 0xd2, 0x01, bit(on)]) }
    static func setDSEE(_ on: Bool) -> Command { Command([0xe8, 0x02, 0x00, bit(on)]) }
    static func setVoiceGuidance(_ on: Bool) -> Command { Command(.command2, [0x48, 0x01, 0x01, bit(on)]) }

    public static func decode(type: MessageType, payload p: [UInt8]) -> Update? {
        guard p.count >= 2 else { return nil }
        if type == .command2 {
            guard p[0] == 0x47 || p[0] == 0x49, p[1] == 0x01, p.count >= 4 else { return nil }
            return .voiceGuidance(p[3] == 0x01)
        }
        switch p[0] {
        case Code.initReply, Code.firmwareRet:
            return Decoder.decode(type: type, payload: p)
        case 0x11, 0x13:
            guard p.count >= 4 else { return nil }
            return .battery(Battery(level: Int(p[2]), charging: p[3] == 0x01))
        case 0x19, 0x1b:
            guard p.count >= 3 else { return nil }
            return .codec(AudioCodec(code: p[2]))
        case 0x67, 0x69:
            // [code, 0x02, on, dual(0/2), mode, 0x01, voice, level]
            guard p.count >= 8, p[1] == 0x02 else { return nil }
            let ambient = p[4] == 0x00
            let mode: NoiseMode = p[2] == 0x00 ? .off : (ambient ? .ambientSound : .noiseCancelling)
            let value = AmbientSoundControl(mode: mode, focusOnVoice: p[6] == 0x01,
                                            level: Int(p[7]).clamped(to: AmbientSoundControl.levelRange))
            return .ambientSound(value, inquiry: 0x02, length: p.count)
        case 0x57, 0x59:
            // [code, 0x01, preset, 0x06, clearBass+10, 5 bands+10]
            guard p.count >= 3, p[1] == 0x01 else { return nil }
            let preset = EqualizerPreset(rawValue: p[2] == 0xff ? customPreset.rawValue : p[2])
            guard p.count >= 10, p[3] == 0x06 else { return .equalizerPreset(preset) }
            let v = p[4..<10].map { Int($0) - 10 }
            return .equalizer(Equalizer(preset: preset, layout: .fiveBandClearBass, clearBass: v[0], bands: Array(v[1...])))
        case 0xf7, 0xf9:
            guard p.count >= 4 else { return nil }
            switch p[1] {
            case 0x05: return .speakToChatEnabled(p[3] == 0x01)
            case 0x03: return .pauseWhenTakenOff(p[3] == 0x01)
            case 0x04:
                guard let v = AutomaticPowerOff(code: p[3]) else { return nil }
                return .automaticPowerOff(v, inquiry: 0x04)
            default: return nil
            }
        case 0xfb, 0xfd:
            guard p.count >= 6, p[1] == 0x05,
                  let s = SpeakToChatSensitivity(rawValue: p[3]),
                  let t = SpeakToChatTimeout(rawValue: p[5]) else { return nil }
            return .speakToChatConfig(SpeakToChatConfig(sensitivity: s, timeout: t))
        case 0xd7, 0xd9:
            guard p.count >= 4, p[1] == 0xd2 else { return nil }
            return .generalSetting(inquiry: Inquiry.touchPanel, p[3] == 0x01)
        case 0xe7, 0xe9:
            guard p.count >= 4, p[1] == 0x02 else { return nil }
            return .dseeExtreme(p[3] == 0x01)
        default:
            return nil
        }
    }
}
