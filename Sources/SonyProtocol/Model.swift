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

public enum EqualizerPreset: UInt8, CaseIterable, Sendable, Identifiable {
    case off = 0x00
    case bright = 0x10
    case excited = 0x11
    case mellow = 0x12
    case relaxed = 0x13
    case vocal = 0x14
    case trebleBoost = 0x15
    case bassBoost = 0x16
    case speech = 0x17
    case manual = 0xa0
    case custom1 = 0xa1
    case custom2 = 0xa2

    public var id: UInt8 { rawValue }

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
        case .manual: return "Manual"
        case .custom1: return "Custom 1"
        case .custom2: return "Custom 2"
        }
    }
}

/// Clear Bass plus a 5-band graphic EQ. Every value is in -10...+10.
public struct EqualizerBands: Equatable, Sendable {
    public var clearBass: Int
    /// 400 Hz, 1 kHz, 2.5 kHz, 6.3 kHz, 16 kHz.
    public var bands: [Int]

    public static let range = -10...10
    public static let bandLabels = ["400", "1k", "2.5k", "6.3k", "16k"]
    public static let flat = EqualizerBands(clearBass: 0, bands: [0, 0, 0, 0, 0])

    public init(clearBass: Int, bands: [Int]) {
        self.clearBass = clearBass
        self.bands = bands
    }
}

public struct Equalizer: Equatable, Sendable {
    public var preset: EqualizerPreset
    public var bands: EqualizerBands

    public init(preset: EqualizerPreset, bands: EqualizerBands) {
        self.preset = preset
        self.bands = bands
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
