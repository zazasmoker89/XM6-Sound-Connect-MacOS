import Foundation

/// A piece of information decoded from a message sent by the headphones.
public enum Update: Equatable, Sendable {
    case initialized(protocolVersion: Int)
    case firmwareVersion(String)
    case battery(Battery)
    case codec(AudioCodec)
    /// `extended` tells whether the device uses the 8-byte (0x17) form.
    case ambientSound(AmbientSoundControl, extended: Bool)
    case equalizer(Equalizer)
    /// The preset changed but the message carried no band values.
    case equalizerPreset(EqualizerPreset)
    case speakToChatEnabled(Bool)
    case speakToChatConfig(SpeakToChatConfig)
    case pauseWhenTakenOff(Bool)
    case automaticPowerOff(AutomaticPowerOff)
    case voiceGuidance(Bool)
}

public enum Decoder {
    /// Decodes a data message payload. Returns nil for messages we don't understand.
    public static func decode(type: MessageType, payload p: [UInt8]) -> Update? {
        guard let code = p.first else { return nil }

        if type == .command2 {
            switch code {
            case Code.voiceGuidanceRet, Code.voiceGuidanceNotify:
                guard p.count >= 3, p[1] == 0x01 else { return nil }
                return .voiceGuidance(p[2] == 0x00)
            default:
                return nil
            }
        }

        guard type == .command1 else { return nil }

        switch code {
        case Code.initReply:
            // 4-byte reply = protocol v1 (XM3 era); 8-byte reply = protocol v2 (XM4 buds, XM5, XM6...).
            return .initialized(protocolVersion: p.count >= 8 ? 2 : 1)

        case Code.firmwareRet:
            guard p.count >= 3, p[1] == 0x02 else { return nil }
            let length = Int(p[2])
            let bytes = p.dropFirst(3).prefix(length)
            guard let version = String(bytes: bytes, encoding: .utf8), !version.isEmpty else { return nil }
            return .firmwareVersion(version)

        case Code.codecRet, Code.codecNotify:
            guard p.count >= 3, p[1] == 0x02 else { return nil }
            return .codec(AudioCodec(code: p[2]))

        case Code.batteryRet, Code.batteryNotify:
            // [code, type(0x00 = single), level, charging]
            guard p.count >= 4, p[1] == 0x00 else { return nil }
            return .battery(Battery(level: Int(p[2]), charging: p[3] == 0x01))

        case Code.ambientRet, Code.ambientNotify:
            return decodeAmbient(p)

        case Code.equalizerRet, Code.equalizerNotify:
            // [code, 0x00, preset, count, values...]
            guard p.count >= 4, p[1] == 0x00 else { return nil }
            let preset = EqualizerPreset(rawValue: p[2])
            let count = Int(p[3])
            guard p.count >= 4 + count else { return nil }
            let values = p[4..<(4 + count)].map(Int.init)
            switch count {
            case 0:
                return .equalizerPreset(preset)
            case 6: // Clear Bass + 5 bands, offset 10 (WH-1000XM5)
                return .equalizer(Equalizer(preset: preset, layout: .fiveBandClearBass,
                                            clearBass: values[0] - 10, bands: values[1...].map { $0 - 10 }))
            case 10: // 10 bands, offset 6 (WH-1000XM6)
                return .equalizer(Equalizer(preset: preset, layout: .tenBand, bands: values.map { $0 - 6 }))
            default:
                return nil
            }

        case Code.systemRet, Code.systemNotify:
            guard p.count >= 3 else { return nil }
            switch p[1] {
            case Inquiry.speakToChat: return .speakToChatEnabled(p[2] == 0x00)
            case Inquiry.pauseWhenTakenOff: return .pauseWhenTakenOff(p[2] == 0x00)
            default: return nil
            }

        case Code.systemExtRet, Code.systemExtNotify:
            guard p.count == 4, p[1] == Inquiry.speakToChat,
                  let sensitivity = SpeakToChatSensitivity(rawValue: p[2]),
                  let timeout = SpeakToChatTimeout(rawValue: p[3]) else { return nil }
            return .speakToChatConfig(SpeakToChatConfig(sensitivity: sensitivity, timeout: timeout))

        case Code.powerOptionRet, Code.powerOptionNotify:
            guard p.count >= 3 else { return nil }
            switch p[1] {
            case Inquiry.automaticPowerOff:
                guard p.count >= 4, let value = AutomaticPowerOff(code: p[2], p[3]) else { return nil }
                return .automaticPowerOff(value)
            case Inquiry.pauseWhenTakenOff:
                return .pauseWhenTakenOff(p[2] == 0x00)
            default:
                return nil
            }

        default:
            return nil
        }
    }

    private static func decodeAmbient(_ p: [UInt8]) -> Update? {
        // basic:    [code, 0x15, committed, on, ambient, focus, level]
        // extended: [code, 0x17, committed, on, ambient, ncMode, focus, level]
        guard p.count >= 7, p[1] == Inquiry.ambientBasic || p[1] == Inquiry.ambientExtended else { return nil }
        let extended = p[1] == Inquiry.ambientExtended && p.count >= 8
        let focusIndex = extended ? 6 : 5

        let mode: NoiseMode
        if p[3] == 0x00 {
            mode = .off
        } else if p[4] == 0x01 {
            mode = .ambientSound
        } else {
            mode = .noiseCancelling
        }

        let level = Int(p[focusIndex + 1])
        guard (0...20).contains(level) else { return nil }
        return .ambientSound(
            AmbientSoundControl(mode: mode, focusOnVoice: p[focusIndex] == 0x01, level: max(level, 1)),
            extended: extended
        )
    }
}

extension HeadphoneState {
    public mutating func apply(_ update: Update) {
        switch update {
        case .initialized(let version): protocolVersion = version
        case .firmwareVersion(let v): firmwareVersion = v
        case .battery(let b): battery = b
        case .codec(let c): codec = c
        case .ambientSound(let a, _): ambientSound = a
        case .equalizer(let e): equalizer = e
        case .equalizerPreset(let preset): equalizer?.preset = preset
        case .speakToChatEnabled(let v): speakToChatEnabled = v
        case .speakToChatConfig(let c): speakToChatConfig = c
        case .pauseWhenTakenOff(let v): pauseWhenTakenOff = v
        case .automaticPowerOff(let v): automaticPowerOff = v
        case .voiceGuidance(let v): voiceGuidance = v
        }
    }
}
