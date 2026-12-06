import Foundation

/// Noise cancelling / ambient sound mode.
public enum NoiseMode: String, CaseIterable, Sendable, Identifiable {
    case noiseCancelling
    case ambientSound
    case off

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .noiseCancelling: return "Noise Cancelling"
        case .ambientSound: return "Ambient Sound"
        case .off: return "Off"
        }
    }
}

public struct AmbientSoundControl: Equatable, Sendable {
    public var mode: NoiseMode
    public var focusOnVoice: Bool
    /// Ambient sound level, 1...20.
    public var level: Int

    public init(mode: NoiseMode, focusOnVoice: Bool, level: Int) {
        self.mode = mode
        self.focusOnVoice = focusOnVoice
        self.level = level
    }

    public static let levelRange = 1...20
}

/// How a model's equalizer is laid out on the wire.
public enum EqualizerLayout: Equatable, Sendable {
    /// WH-1000XM5 and similar: Clear Bass + 5 bands, each -10...+10.
    case fiveBandClearBass
    /// WH-1000XM6 and similar: 10 bands, each -6...+6, no Clear Bass.
    case tenBand

    public var bandCount: Int { self == .tenBand ? 10 : 5 }
    public var hasClearBass: Bool { self == .fiveBandClearBass }
    public var range: ClosedRange<Int> { self == .tenBand ? -6...6 : -10...10 }
    /// Added to each value before it is sent.
    var offset: Int { self == .tenBand ? 6 : 10 }

    public var bandLabels: [String] {
        switch self {
        case .fiveBandClearBass: return ["400", "1k", "2.5k", "6.3k", "16k"]
        case .tenBand: return ["31", "63", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
        }
    }

    /// The presets the model accepts.
    public var presets: [EqualizerPreset] {
        switch self {
        case .fiveBandClearBass:
            return [.off, .bright, .excited, .mellow, .relaxed, .vocal, .trebleBoost, .bassBoost, .speech,
                    .custom, .user1, .user2]
        case .tenBand:
            // Firmware 3.x rejects the older preset codes.
            return [.heavy, .clear, .hard, .soft, .custom, .user1, .user2, .user3, .user4, .user5]
        }
    }
}

/// An equalizer preset id. Unknown ids are kept so new firmware doesn't break decoding.
public struct EqualizerPreset: Hashable, Sendable, Identifiable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public var id: UInt8 { rawValue }

    public static let off = EqualizerPreset(rawValue: 0x00)
    public static let bright = EqualizerPreset(rawValue: 0x10)
    public static let excited = EqualizerPreset(rawValue: 0x11)
    public static let mellow = EqualizerPreset(rawValue: 0x12)
    public static let relaxed = EqualizerPreset(rawValue: 0x13)
    public static let vocal = EqualizerPreset(rawValue: 0x14)
    public static let trebleBoost = EqualizerPreset(rawValue: 0x15)
    public static let bassBoost = EqualizerPreset(rawValue: 0x16)
    public static let speech = EqualizerPreset(rawValue: 0x17)
    public static let heavy = EqualizerPreset(rawValue: 0x30)
    public static let clear = EqualizerPreset(rawValue: 0x31)
    public static let hard = EqualizerPreset(rawValue: 0x32)
    public static let soft = EqualizerPreset(rawValue: 0x33)
    /// "Custom" on the XM6, "Manual" on the XM5.
    public static let custom = EqualizerPreset(rawValue: 0xa0)
    public static let user1 = EqualizerPreset(rawValue: 0xa1)
    public static let user2 = EqualizerPreset(rawValue: 0xa2)
    public static let user3 = EqualizerPreset(rawValue: 0xa3)
    public static let user4 = EqualizerPreset(rawValue: 0xa4)
    public static let user5 = EqualizerPreset(rawValue: 0xa5)

    /// Whether band edits can be saved into this preset.
    public var isCustomizable: Bool { (0xa0...0xa5).contains(rawValue) }

    public var title: String {
        switch self {
        case .off: return "Off"
        case .bright: return "Bright"
        case .excited: return "Excited"
        case .mellow: return "Mellow"
        case .relaxed: return "Relaxed"
        case .vocal: return "Vocal"
        case .trebleBoost: return "Treble Boost"
        case .bassBoost: return "Bass Boost"
        case .speech: return "Speech"
        case .heavy: return "Heavy"
        case .clear: return "Clear"
        case .hard: return "Hard"
        case .soft: return "Soft"
        case .custom: return "Custom"
        default:
            if (0xa1...0xa5).contains(rawValue) { return "User \(rawValue - 0xa0)" }
            return String(format: "Preset 0x%02x", rawValue)
        }
    }
}

public struct Equalizer: Equatable, Sendable {
    public var preset: EqualizerPreset
    public var layout: EqualizerLayout
    /// Only used by `.fiveBandClearBass`.
    public var clearBass: Int
    public var bands: [Int]

    public init(preset: EqualizerPreset, layout: EqualizerLayout, clearBass: Int = 0, bands: [Int]) {
        self.preset = preset
        self.layout = layout
        self.clearBass = clearBass
        self.bands = bands
    }

    /// The same layout and preset with every band at 0.
    public var flattened: Equalizer {
        Equalizer(preset: preset, layout: layout, clearBass: 0, bands: Array(repeating: 0, count: layout.bandCount))
    }
}

public struct Battery: Equatable, Sendable {
    public var level: Int
    public var charging: Bool

    public init(level: Int, charging: Bool) {
        self.level = level
        self.charging = charging
    }
}

public enum AudioCodec: Equatable, Sendable {
    case sbc, aac, ldac, aptX, aptXHD, lc3
    case unknown(UInt8)

    init(code: UInt8) {
        switch code {
        case 0x01: self = .sbc
        case 0x02: self = .aac
        case 0x10: self = .ldac
        case 0x20: self = .aptX
        case 0x21: self = .aptXHD
        case 0x30: self = .lc3
        default: self = .unknown(code)
        }
    }

    public var title: String {
        switch self {
        case .sbc: return "SBC"
        case .aac: return "AAC"
        case .ldac: return "LDAC"
        case .aptX: return "aptX"
        case .aptXHD: return "aptX HD"
        case .lc3: return "LC3"
        case .unknown(let code): return code == 0 ? "—" : String(format: "Unknown (0x%02x)", code)
        }
    }
}

public enum SpeakToChatSensitivity: UInt8, CaseIterable, Sendable, Identifiable {
    case auto = 0x00, high = 0x01, low = 0x02
    public var id: UInt8 { rawValue }
    public var title: String {
        switch self {
        case .auto: return "Auto"
        case .high: return "High"
        case .low: return "Low"
        }
    }
}

public enum SpeakToChatTimeout: UInt8, CaseIterable, Sendable, Identifiable {
    case short = 0x00, standard = 0x01, long = 0x02, off = 0x03
    public var id: UInt8 { rawValue }
    public var title: String {
        switch self {
        case .short: return "Short (~5 s)"
        case .standard: return "Standard (~15 s)"
        case .long: return "Long (~30 s)"
        case .off: return "Don't end automatically"
        }
    }
}

public struct SpeakToChatConfig: Equatable, Sendable {
    public var sensitivity: SpeakToChatSensitivity
    public var timeout: SpeakToChatTimeout

    public init(sensitivity: SpeakToChatSensitivity, timeout: SpeakToChatTimeout) {
        self.sensitivity = sensitivity
        self.timeout = timeout
    }
}

public enum AutomaticPowerOff: CaseIterable, Sendable, Identifiable {
    case off, after5Minutes, after30Minutes, after1Hour, after3Hours, whenTakenOff

    public var id: Self { self }

    var code: (UInt8, UInt8) {
        switch self {
        case .off: return (0x11, 0x00)
        case .after5Minutes: return (0x00, 0x00)
        case .after30Minutes: return (0x01, 0x01)
        case .after1Hour: return (0x02, 0x02)
        case .after3Hours: return (0x03, 0x03)
        case .whenTakenOff: return (0x10, 0x00)
        }
    }

    init?(code a: UInt8, _ b: UInt8) {
        guard let match = AutomaticPowerOff.allCases.first(where: { $0.code == (a, b) }) else { return nil }
        self = match
    }

    public var title: String {
        switch self {
        case .off: return "Never"
        case .after5Minutes: return "After 5 minutes"
        case .after30Minutes: return "After 30 minutes"
        case .after1Hour: return "After 1 hour"
        case .after3Hours: return "After 3 hours"
        case .whenTakenOff: return "When taken off"
        }
    }
}

/// Everything the headphones can tell us. Fields are nil until reported.
public struct HeadphoneState: Equatable, Sendable {
    public var protocolVersion: Int?
    public var firmwareVersion: String?
    public var battery: Battery?
    public var codec: AudioCodec?
    public var ambientSound: AmbientSoundControl?
    public var equalizer: Equalizer?
    public var speakToChatEnabled: Bool?
    public var speakToChatConfig: SpeakToChatConfig?
    public var pauseWhenTakenOff: Bool?
    public var automaticPowerOff: AutomaticPowerOff?
    public var voiceGuidance: Bool?

    public init() {}
}
