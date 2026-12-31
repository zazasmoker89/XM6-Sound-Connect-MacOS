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
    /// "Auto Ambient Sound" (adapts the level to your surroundings); nil if the model lacks it.
    public var autoAmbient: Bool?
    /// Raw sensitivity for auto ambient (0 standard, 1 high, 2 low); sent back unchanged.
    public var autoAmbientSensitivity: UInt8

    public init(mode: NoiseMode, focusOnVoice: Bool, level: Int, autoAmbient: Bool? = nil, autoAmbientSensitivity: UInt8 = 0) {
        self.mode = mode
        self.focusOnVoice = focusOnVoice
        self.level = level
        self.autoAmbient = autoAmbient
        self.autoAmbientSensitivity = autoAmbientSensitivity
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
    case off, after5Minutes, after15Minutes, after30Minutes, after1Hour, after3Hours, whenTakenOff

    public var id: Self { self }

    var code: (UInt8, UInt8) {
        switch self {
        case .off: return (0x11, 0x00)
        case .after5Minutes: return (0x00, 0x00)
        case .after15Minutes: return (0x04, 0x04)
        case .after30Minutes: return (0x01, 0x01)
        case .after1Hour: return (0x02, 0x02)
        case .after3Hours: return (0x03, 0x03)
        case .whenTakenOff: return (0x10, 0x00)
        }
    }

    /// Only the first byte (the current setting) matters; the second is the last timed choice.
    init?(code: UInt8) {
        guard let match = AutomaticPowerOff.allCases.first(where: { $0.code.0 == code }) else { return nil }
        self = match
    }

    public var title: String {
        switch self {
        case .off: return "Never"
        case .after5Minutes: return "After 5 minutes"
        case .after15Minutes: return "After 15 minutes"
        case .after30Minutes: return "After 30 minutes"
        case .after1Hour: return "After 1 hour"
        case .after3Hours: return "After 3 hours"
        case .whenTakenOff: return "When taken off"
        }
    }
}

/// The color of the headphones, as reported by the device.
public enum ModelColor: UInt8, Sendable {
    case `default` = 0, black, white, silver, red, blue, pink, yellow, green, gray, gold, cream, orange, brown, violet

    public var title: String {
        switch self {
        case .default: return "Standard"
        case .black: return "Black"
        case .white: return "White"
        case .silver: return "Silver"
        case .red: return "Red"
        case .blue: return "Blue"
        case .pink: return "Pink"
        case .yellow: return "Yellow"
        case .green: return "Green"
        case .gray: return "Gray"
        case .gold: return "Gold"
        case .cream: return "Cream"
        case .orange: return "Orange"
        case .brown: return "Brown"
        case .violet: return "Violet"
        }
    }

    /// Sony's name for the color. The headphones only report the basic color.
    public func title(for model: String) -> String {
        if model.contains("CH530") {
            switch self {
            case .black: return "Matte Black"
            case .blue: return "Cobalt"
            case .green: return "Mint"
            case .orange, .red: return "Coral"
            default: return title
            }
        }
        if model.contains("ULT") { return self == .gray || self == .green ? "Forest Gray" : title }
        guard model.contains("1000XM") else { return title }
        let isXM6 = model.contains("WH-1000XM6")
        switch self {
        case .silver: return "Platinum Silver"
        case .blue: return "Midnight Blue"
        case .violet where model.contains("WH-1000XM4"): return "Lavender"
        case .pink where isXM6: return "Sand Pink"
        case .pink where model.contains("1000XM5"): return "Smoky Pink"
        // Not known which code Sandstone and Olive Gray use; no other XM6 color comes close.
        case .cream, .gold, .brown: return isXM6 ? "Sandstone" : title
        case .green, .gray: return isXM6 ? "Olive Gray" : title
        default: return title
        }
    }
}

public enum ListeningMode: String, CaseIterable, Sendable, Identifiable {
    case standard, backgroundMusic, cinema
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .standard: return "Standard"
        case .backgroundMusic: return "Background Music"
        case .cinema: return "Cinema"
        }
    }
}

public enum RoomSize: UInt8, CaseIterable, Sendable, Identifiable {
    case small = 0x00, medium = 0x01, large = 0x02
    public var id: UInt8 { rawValue }
    public var title: String {
        switch self {
        case .small: return "My Room"
        case .medium: return "Living Room"
        case .large: return "Café"
        }
    }
}

public enum ConnectionPriority: UInt8, CaseIterable, Sendable, Identifiable {
    case soundQuality = 0x00, stableConnection = 0x01
    public var id: UInt8 { rawValue }
    public var title: String {
        self == .soundQuality ? "Prioritize Sound Quality" : "Prioritize Stable Connection"
    }
}

/// What the custom (NC/AMB) button cycles through.
public enum NoiseButtonFunction: UInt8, CaseIterable, Sendable, Identifiable {
    case ncAmbientOff = 0x01, ncAmbient = 0x02, ncOff = 0x03, ambientOff = 0x04
    public var id: UInt8 { rawValue }
    public var title: String {
        switch self {
        case .ncAmbientOff: return "Noise Cancelling → Ambient → Off"
        case .ncAmbient: return "Noise Cancelling ↔ Ambient"
        case .ncOff: return "Noise Cancelling ↔ Off"
        case .ambientOff: return "Ambient ↔ Off"
        }
    }
}

public enum PlaybackCommand: UInt8, Sendable {
    case pause = 0x01, next = 0x02, previous = 0x03, play = 0x07
}

public struct NowPlaying: Equatable, Sendable {
    public var title: String
    public var album: String
    public var artist: String
}

/// A phone or computer paired with the headphones (multipoint).
public struct SourceDevice: Equatable, Sendable, Identifiable {
    /// "XX:XX:XX:XX:XX:XX"
    public var address: String
    public var name: String
    /// Non-zero while connected; equals the playback id for the device playing audio.
    public var connectionID: UInt8
    public var id: String { address }
    public var isConnected: Bool { connectionID != 0 }
}

/// Feature codes from the headphones' "supported functions" lists.
public enum Feature {
    // Table 1 (main channel)
    static let codecIndicator: UInt8 = 0x12
    static let autoPowerOff: UInt8 = 0x24
    static let autoPowerOffWithWearing: UInt8 = 0x25
    static let presetEq: UInt8 = 0x50
    static let presetEqWithError: UInt8 = 0x57
    static let ncDual: UInt8 = 0x6b
    static let ncDualAutoAmbient: UInt8 = 0x6d
    static let ambientOnly: UInt8 = 0x67
    static let noiseButton: UInt8 = 0x69
    static let playbackControls: ClosedRange<UInt8> = 0xa1...0xa4
    static let generalSetting1: UInt8 = 0xd1
    static let generalSetting2: UInt8 = 0xd2
    static let generalSetting3: UInt8 = 0xd3
    static let connectionMode: UInt8 = 0xe1
    static let dsee: UInt8 = 0xe2
    static let listeningMode: UInt8 = 0xe6
    static let pauseWhenTakenOff: UInt8 = 0xf1
    static let speakToChat: UInt8 = 0xfc
    // Table 2 (secondary channel)
    static let pairingClassic: UInt8 = 0x30
    static let pairingWithClass: ClosedRange<UInt8> = 0x32...0x33
    static let voiceGuidance: ClosedRange<UInt8> = 0x40...0x45
    static let voiceGuidanceVolume: UInt8 = 0x42
    static let safeListening: ClosedRange<UInt8> = 0x50...0x53
}

/// Everything the headphones can tell us. Fields are nil until reported,
/// and stay nil for features the model doesn't have.
public struct HeadphoneState: Equatable, Sendable {
    public var protocolVersion: Int?
    /// Feature codes the model reported (empty = not reported, assume the basics).
    public var features1: Set<UInt8> = []
    public var features2: Set<UInt8> = []

    public var firmwareVersion: String?
    /// As the headphones report it, e.g. "WH-1000XM6".
    public var modelName: String?
    public var modelColor: ModelColor?
    public var battery: Battery?
    public var codec: AudioCodec?
    public var ambientSound: AmbientSoundControl?
    public var noiseButton: NoiseButtonFunction?
    public var equalizer: Equalizer?
    /// False while the EQ is locked (e.g. during a call or in a listening mode).
    public var equalizerAvailable: Bool?
    public var speakToChatEnabled: Bool?
    public var speakToChatConfig: SpeakToChatConfig?
    public var pauseWhenTakenOff: Bool?
    public var automaticPowerOff: AutomaticPowerOff?
    public var voiceGuidance: Bool?
    /// -2...+2
    public var voiceGuidanceVolume: Int?

    public var backgroundMusic: Bool?
    public var roomSize: RoomSize?
    public var cinema: Bool?
    public var dseeExtreme: Bool?
    public var connectionPriority: ConnectionPriority?

    public var captureVoiceDuringCall: Bool?
    public var multipoint: Bool?
    public var touchPanel: Bool?

    /// 0...30
    public var volume: Int?
    public var isPlaying: Bool?
    public var nowPlaying: NowPlaying?
    /// Sound pressure reaching your ears, in dB.
    public var soundPressure: Int?
    public var measuresSoundPressure: Bool { !features2.isDisjoint(with: Feature.safeListening) }

    public var sourceDevices: [SourceDevice]?
    public var playbackDeviceID: UInt8?
    public var pairingMode: Bool?

    public var listeningMode: ListeningMode? {
        guard backgroundMusic != nil || cinema != nil else { return nil }
        if backgroundMusic == true { return .backgroundMusic }
        if cinema == true { return .cinema }
        return .standard
    }

    public init() {}
}
