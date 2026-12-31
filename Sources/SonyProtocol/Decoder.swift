import Foundation

/// A piece of information decoded from a message sent by the headphones.
public enum Update: Equatable, Sendable {
    case initialized(protocolVersion: Int)
    case supportedFunctions(table: Int, Set<UInt8>)
    case firmwareVersion(String)
    case modelName(String)
    case modelColor(ModelColor)
    case battery(Battery)
    case codec(AudioCodec)
    /// `inquiry` and `length` describe the layout the device uses, so writes can match it.
    case ambientSound(AmbientSoundControl, inquiry: UInt8, length: Int)
    case noiseButton(NoiseButtonFunction)
    case equalizer(Equalizer)
    /// The preset changed but the message carried no band values.
    case equalizerPreset(EqualizerPreset)
    case equalizerAvailable(Bool)
    case speakToChatEnabled(Bool)
    case speakToChatConfig(SpeakToChatConfig)
    case pauseWhenTakenOff(Bool)
    case automaticPowerOff(AutomaticPowerOff, inquiry: UInt8)
    case voiceGuidance(Bool)
    case voiceGuidanceVolume(Int)
    case backgroundMusic(Bool, RoomSize)
    case cinema(Bool)
    case dseeExtreme(Bool)
    case connectionPriority(ConnectionPriority)
    case generalSetting(inquiry: UInt8, Bool)
    case volume(Int)
    case playing(Bool)
    case nowPlaying(NowPlaying)
    case soundPressure(Int?)
    case sourceDevices([SourceDevice], playbackID: UInt8)
    /// The list of connected devices changed; ask for it again.
    case sourceDevicesChanged
    case pairingMode(Bool)
}

public enum Decoder {
    /// Decodes a data message payload. Returns nil for messages we don't understand.
    public static func decode(type: MessageType, payload p: [UInt8]) -> Update? {
        guard p.count >= 2 else {
            if type == .command1, p.first == Code.initReply { return .initialized(protocolVersion: 1) }
            return nil
        }
        switch type {
        case .command1: return decodeMain(p)
        case .command2: return decodeSecondary(p)
        case .ack: return nil
        }
    }

    private static func decodeMain(_ p: [UInt8]) -> Update? {
        switch p[0] {
        case Code.initReply:
            // 4-byte reply = protocol v1 (XM3 era); 8-byte reply = protocol v2 (XM4 buds, XM5, XM6...).
            return .initialized(protocolVersion: p.count >= 8 ? 2 : 1)

        case Code.supportRet:
            return .supportedFunctions(table: 1, supportList(p))

        case Code.firmwareRet:
            // [code, 0x01 model name | 0x02 firmware, length, text] or [code, 0x03, series, color]
            guard p.count >= 3 else { return nil }
            if p[1] == 0x03 {
                guard p.count >= 4, let color = ModelColor(rawValue: p[3]) else { return nil }
                return .modelColor(color)
            }
            let bytes = p.dropFirst(3).prefix(Int(p[2]))
            guard let text = String(bytes: bytes, encoding: .utf8), !text.isEmpty else { return nil }
            switch p[1] {
            case 0x01: return .modelName(text)
            case 0x02: return .firmwareVersion(text)
            default: return nil
            }

        case Code.codecRet, Code.codecNotify:
            guard p.count >= 3, p[1] == 0x02 else { return nil }
            return .codec(AudioCodec(code: p[2]))

        case Code.batteryRet, Code.batteryNotify:
            // [code, type(0x00 = single), level, charging]
            guard p.count >= 4, p[1] == 0x00 else { return nil }
            return .battery(Battery(level: Int(p[2]), charging: p[3] == 0x01))

        case Code.ambientRet, Code.ambientNotify:
            if p[1] == Inquiry.noiseButton {
                guard p.count >= 3, let f = NoiseButtonFunction(rawValue: p[2]) else { return nil }
                return .noiseButton(f)
            }
            return decodeAmbient(p)

        case Code.equalizerStatusRet, Code.equalizerStatusNotify:
            guard p.count >= 3, p[1] == 0x00 else { return nil }
            return .equalizerAvailable(p[2] == 0x00)

        case Code.equalizerRet, Code.equalizerNotify:
            return decodeEqualizer(p)

        case Code.systemRet, Code.systemNotify:
            guard p.count >= 3 else { return nil }
            switch p[1] {
            case Inquiry.speakToChat: return .speakToChatEnabled(p[2] == 0x00)
            case Inquiry.pauseWhenTakenOff: return .pauseWhenTakenOff(p[2] == 0x00)
            default: return nil
            }

        case Code.systemExtRet, Code.systemExtNotify:
            guard p.count >= 4, p[1] == Inquiry.speakToChat,
                  let sensitivity = SpeakToChatSensitivity(rawValue: p[2]),
                  let timeout = SpeakToChatTimeout(rawValue: p[3]) else { return nil }
            return .speakToChatConfig(SpeakToChatConfig(sensitivity: sensitivity, timeout: timeout))

        case Code.powerOptionRet, Code.powerOptionNotify:
            guard p.count >= 3, p[1] == Inquiry.autoPowerOff || p[1] == Inquiry.autoPowerOffWithWearing,
                  let value = AutomaticPowerOff(code: p[2]) else { return nil }
            return .automaticPowerOff(value, inquiry: p[1])

        case Code.audioRet, Code.audioNotify:
            guard p.count >= 3 else { return nil }
            switch p[1] {
            case Inquiry.connectionMode:
                return ConnectionPriority(rawValue: p[2]).map { .connectionPriority($0) }
            case Inquiry.dsee:
                return .dseeExtreme(p[2] == 0x01)
            case Inquiry.cinema:
                return .cinema(p[2] == 0x00)
            case Inquiry.backgroundMusic, 0x03:
                return .backgroundMusic(p[2] == 0x00, p.count >= 4 ? RoomSize(rawValue: p[3]) ?? .small : .small)
            default:
                return nil
            }

        case Code.generalRet, Code.generalNotify:
            // [code, type, settingType(0x00 = boolean), value(0x00 = on)]
            guard p.count >= 4, (Inquiry.captureVoice...Inquiry.touchPanel).contains(p[1]), p[2] == 0x00 else { return nil }
            return .generalSetting(inquiry: p[1], p[3] == 0x00)

        case Code.playStatusRet, Code.playStatusNotify:
            // [code, 0x01, enabled, status(1 play, 2 pause, 3 stop), music/call]
            guard p.count >= 4, p[1] == Inquiry.playback else { return nil }
            return .playing(p[3] == 0x01)

        case Code.playParamRet, Code.playParamNotify:
            if p[1] == Inquiry.musicVolume, p.count >= 3 { return .volume(Int(p[2])) }
            if p[1] == Inquiry.playback { return decodeNowPlaying(p) }
            return nil

        default:
            return nil
        }
    }

    private static func decodeSecondary(_ p: [UInt8]) -> Update? {
        switch p[0] {
        case Code.supportRet:
            return .supportedFunctions(table: 2, supportList(p))

        case Code.voiceGuidanceRet, Code.voiceGuidanceNotify:
            guard p.count >= 3 else { return nil }
            switch p[1] {
            case Inquiry.voiceGuidanceVolume: return .voiceGuidanceVolume(Int(Int8(bitPattern: p[2])))
            case 0x00...0x03: return .voiceGuidance(p[2] == 0x00)
            default: return nil
            }

        case Code.peripheralStatusRet, Code.peripheralStatusNotify:
            // [code, type, btMode(1 = pairing), enabled(0)]
            guard p.count >= 4 else { return nil }
            return .pairingMode(p[2] == 0x01 && p[3] == 0x00)

        case Code.peripheralRet, Code.peripheralNotify:
            return decodeDevices(p)

        case Code.peripheralExtNotify:
            return .sourceDevicesChanged

        case Code.safeListeningRet:
            // [code, type, level, errorCause]; level 0xff = no sound to measure
            guard p.count >= 3 else { return nil }
            return .soundPressure(p[2] == 0 || p[2] == 0xff ? nil : Int(p[2]))

        default:
            return nil
        }
    }

    /// [code, 0x00, count, (function, priority) × count]
    private static func supportList(_ p: [UInt8]) -> Set<UInt8> {
        guard p.count >= 3 else { return [] }
        let count = Int(p[2])
        var set = Set<UInt8>()
        for i in 0..<count where 3 + i * 2 < p.count {
            set.insert(p[3 + i * 2])
        }
        return set
    }

    private static func decodeAmbient(_ p: [UInt8]) -> Update? {
        // 0x19:     [code, 19, committed, on, mode(0 NC/1 ambient), voice, level, auto, sensitivity]
        // 7 bytes:  [code, inq, committed, on, ambient, voice, level]
        // 8 bytes:  [code, inq, committed, on, ambient, ncMode, voice, level]
        guard p.count >= 7, [Inquiry.ambientBasic, Inquiry.ambientDual, Inquiry.ambientAuto].contains(p[1]) else { return nil }
        let auto = p[1] == Inquiry.ambientAuto && p.count >= 9
        let focusIndex = !auto && p.count >= 8 ? 6 : 5

        let mode: NoiseMode = p[3] == 0x00 ? .off : (p[4] == 0x01 ? .ambientSound : .noiseCancelling)
        let level = Int(p[focusIndex + 1])
        guard (0...20).contains(level) else { return nil }
        let value = AmbientSoundControl(
            mode: mode,
            focusOnVoice: p[focusIndex] == 0x01,
            level: max(level, 1),
            autoAmbient: auto ? p[7] == 0x01 : nil,
            autoAmbientSensitivity: auto ? p[8] : 0
        )
        return .ambientSound(value, inquiry: p[1], length: p.count)
    }

    private static func decodeEqualizer(_ p: [UInt8]) -> Update? {
        // [code, type, preset, count, values...]; type 0x00, 0x02 (fixed) or 0x04 (with error code)
        guard p.count >= 3, [0x00, 0x02, 0x04].contains(p[1]) else { return nil }
        let preset = EqualizerPreset(rawValue: p[2])
        let count = p.count >= 4 ? Int(p[3]) : 0
        guard p.count >= 4 + count else { return .equalizerPreset(preset) }
        let values = p[4..<(4 + count)].map(Int.init)
        switch count {
        case 6: // Clear Bass + 5 bands, offset 10 (WH-1000XM5 and older)
            return .equalizer(Equalizer(preset: preset, layout: .fiveBandClearBass,
                                        clearBass: values[0] - 10, bands: values[1...].map { $0 - 10 }))
        case 10: // 10 bands, offset 6 (WH-1000XM6)
            return .equalizer(Equalizer(preset: preset, layout: .tenBand, bands: values.map { $0 - 6 }))
        default:
            return .equalizerPreset(preset)
        }
    }

    /// [code, 0x01, (status, length, text) × 4]: title, album, artist, ...
    private static func decodeNowPlaying(_ p: [UInt8]) -> Update? {
        var names: [String] = []
        var i = 2
        while names.count < 3, i + 1 < p.count {
            let length = Int(p[i + 1])
            let end = min(i + 2 + length, p.count)
            names.append(String(decoding: p[(i + 2)..<end], as: UTF8.self))
            i = end
        }
        guard names.count == 3 else { return nil }
        return .nowPlaying(NowPlaying(title: names[0], album: names[1], artist: names[2]))
    }

    /// [code, type, count, device × count, playbackID]
    /// device: address(17) connected(1) [classOfDevice(3) if type 0x02] nameLength(1) name
    private static func decodeDevices(_ p: [UInt8]) -> Update? {
        guard p.count >= 3, p[1] == Inquiry.devicesClassic || p[1] == Inquiry.devicesWithClass else { return nil }
        let hasClass = p[1] == Inquiry.devicesWithClass
        var devices: [SourceDevice] = []
        var i = 3
        for _ in 0..<Int(p[2]) {
            let header = 17 + 1 + (hasClass ? 3 : 0)
            guard i + header < p.count else { return nil }
            let address = String(decoding: p[i..<(i + 17)], as: UTF8.self)
            let connection = p[i + 17]
            let nameLength = Int(p[i + header])
            let nameStart = i + header + 1
            guard nameStart + nameLength <= p.count else { return nil }
            let name = String(decoding: p[nameStart..<(nameStart + nameLength)], as: UTF8.self)
            devices.append(SourceDevice(address: address, name: name.isEmpty ? address : name, connectionID: connection))
            i = nameStart + nameLength
        }
        return .sourceDevices(devices, playbackID: i < p.count ? p[i] : 0)
    }
}

extension HeadphoneState {
    public mutating func apply(_ update: Update) {
        switch update {
        case .initialized(let version): protocolVersion = version
        case .supportedFunctions(let table, let set):
            if table == 1 { features1 = set } else { features2 = set }
        case .firmwareVersion(let v): firmwareVersion = v
        case .modelName(let v): modelName = v
        case .modelColor(let v): modelColor = v
        case .battery(let b): battery = b
        case .codec(let c): codec = c
        case .ambientSound(let a, _, _): ambientSound = a
        case .noiseButton(let f): noiseButton = f
        case .equalizer(let e): equalizer = e
        case .equalizerPreset(let preset): equalizer?.preset = preset
        case .equalizerAvailable(let v): equalizerAvailable = v
        case .speakToChatEnabled(let v): speakToChatEnabled = v
        case .speakToChatConfig(let c): speakToChatConfig = c
        case .pauseWhenTakenOff(let v): pauseWhenTakenOff = v
        case .automaticPowerOff(let v, _): automaticPowerOff = v
        case .voiceGuidance(let v): voiceGuidance = v
        case .voiceGuidanceVolume(let v): voiceGuidanceVolume = v
        case .backgroundMusic(let on, let room): backgroundMusic = on; roomSize = room
        case .cinema(let v): cinema = v
        case .dseeExtreme(let v): dseeExtreme = v
        case .connectionPriority(let v): connectionPriority = v
        case .generalSetting(let inquiry, let v):
            switch inquiry {
            case Inquiry.captureVoice: captureVoiceDuringCall = v
            case Inquiry.multipoint: multipoint = v
            default: touchPanel = v
            }
        case .volume(let v): volume = v
        case .playing(let v): isPlaying = v
        case .nowPlaying(let n): nowPlaying = n
        case .soundPressure(let v): soundPressure = v
        case .sourceDevices(let d, let id): sourceDevices = d; playbackDeviceID = id
        case .sourceDevicesChanged: break
        case .pairingMode(let v): pairingMode = v
        }
    }
}
