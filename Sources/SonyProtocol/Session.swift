import Foundation

/// Drives a conversation with the headphones over any byte transport.
///
/// The headphones accept one command at a time: every command must be
/// acknowledged (an ACK frame) before the next is sent, and the sequence number
/// alternates between 0 and 1 based on the ACKs. Every data message the
/// headphones send must be acknowledged in turn.
///
/// Works with protocol v1 (WH-1000XM3/XM4 and similar) and v2 (WH-1000XM5/XM6,
/// WF-1000XM4/XM5, LinkBuds...). On v2 the session first asks which functions
/// the model supports and only requests those.
///
/// The session is not thread-safe; call it from one thread (the main thread in
/// the app, where IOBluetooth delivers its callbacks).
public final class Session {
    /// Writes raw bytes to the transport.
    public var send: ([UInt8]) -> Void
    /// Called for every decoded update, after `state` has been updated.
    public var onUpdate: ((Update) -> Void)?
    /// Optional log sink.
    public var log: ((String) -> Void)?

    public private(set) var state = HeadphoneState()

    /// How long to wait for an ACK before resending, and how many times to try.
    public var ackTimeout: TimeInterval = 1.0
    public var maxAttempts = 3

    private var parser = FrameParser()
    private var sequence: UInt8 = 0
    private var queue: [Command] = []
    private var inFlight: (command: Command, sentAt: Date, attempts: Int)?

    // Layouts the device uses, learned from its replies.
    private var ambientInquiry = Inquiry.ambientBasic
    private var ambientLength = 7
    private var autoPowerOffInquiry = Inquiry.autoPowerOffWithWearing
    /// Set after the handshake until settings have been requested.
    private var refreshDeadline: Date?

    public init(send: @escaping ([UInt8]) -> Void) {
        self.send = send
    }

    private var isV1: Bool { state.protocolVersion == 1 }

    /// Starts the handshake and asks for every setting.
    public func start() {
        reset()
        enqueue(.initialize)
    }

    /// Clears all state, e.g. after the transport was closed.
    public func reset() {
        parser = FrameParser()
        sequence = 0
        queue.removeAll()
        inFlight = nil
        state = HeadphoneState()
        ambientInquiry = Inquiry.ambientBasic
        ambientLength = 7
        autoPowerOffInquiry = Inquiry.autoPowerOffWithWearing
        refreshDeadline = nil
    }

    /// Requests every setting the model supports.
    public func refreshAll() {
        refreshDeadline = nil
        if isV1 {
            V1.refreshCommands.forEach(enqueue)
            return
        }
        let f1 = state.features1, f2 = state.features2
        let known = !f1.isEmpty
        /// Basics are tried when the model didn't report its features; extras only when listed.
        func basic(_ code: UInt8) -> Bool { !known || f1.contains(code) }

        enqueue(.firmwareVersion)
        enqueue(.modelName)
        enqueue(.modelColor)
        if basic(Feature.codecIndicator) { enqueue(.audioCodec) }
        enqueue(.battery)

        if f1.contains(Feature.ncDualAutoAmbient) {
            enqueue(.ambientSound(inquiry: Inquiry.ambientAuto))
        } else if f1.contains(Feature.ncDual) {
            enqueue(.ambientSound(inquiry: Inquiry.ambientDual))
        } else {
            // Unknown layout: ask for each; the device answers the one it has.
            [Inquiry.ambientBasic, Inquiry.ambientDual, Inquiry.ambientAuto].forEach { enqueue(.ambientSound(inquiry: $0)) }
        }
        if f1.contains(Feature.noiseButton) { enqueue(.noiseButton) }

        if basic(Feature.presetEq) || f1.contains(Feature.presetEqWithError) {
            enqueue(.equalizerStatus)
            enqueue(.equalizer)
        }
        if f1.contains(Feature.listeningMode) {
            enqueue(.backgroundMusic)
            enqueue(.cinema)
        }
        if f1.contains(Feature.dsee) { enqueue(.dsee) }
        if f1.contains(Feature.connectionMode) { enqueue(.connectionPriority) }

        if basic(Feature.speakToChat) {
            enqueue(.speakToChatEnabled)
            enqueue(.speakToChatConfig)
        }
        if basic(Feature.pauseWhenTakenOff) { enqueue(.pauseWhenTakenOff) }
        if f1.contains(Feature.autoPowerOff) { autoPowerOffInquiry = Inquiry.autoPowerOff }
        if basic(Feature.autoPowerOffWithWearing) || f1.contains(Feature.autoPowerOff) {
            enqueue(.automaticPowerOff(inquiry: autoPowerOffInquiry))
        }
        for (feature, inquiry) in [(Feature.generalSetting1, Inquiry.captureVoice),
                                   (Feature.generalSetting2, Inquiry.multipoint),
                                   (Feature.generalSetting3, Inquiry.touchPanel)] where f1.contains(feature) {
            enqueue(.generalSetting(inquiry))
        }
        if !f1.isDisjoint(with: Feature.playbackControls) {
            enqueue(.volume)
            enqueue(.playbackStatus)
            enqueue(.nowPlaying)
        }

        if f2.isEmpty || !f2.isDisjoint(with: Feature.voiceGuidance) { enqueue(.voiceGuidance) }
        if f2.contains(Feature.voiceGuidanceVolume) { enqueue(.voiceGuidanceVolume) }
        if let inquiry = devicesInquiry {
            enqueue(.sourceDevices(inquiry: inquiry))
            enqueue(.pairingMode(inquiry: inquiry))
        }
        if let inquiry = soundPressureInquiry { enqueue(.soundPressure(inquiry: inquiry)) }
    }

    /// Values that change on their own: battery, sound pressure, what's playing.
    public func refreshLive() {
        guard state.protocolVersion != nil else { return }
        if isV1 {
            enqueue(V1.battery)
            return
        }
        enqueue(.battery)
        if let inquiry = soundPressureInquiry { enqueue(.soundPressure(inquiry: inquiry)) }
        if state.isPlaying != nil {
            enqueue(.playbackStatus)
            enqueue(.nowPlaying)
        }
    }

    /// Skipped while other commands are waiting, so frequent calls can't pile up.
    public func refreshSoundPressure() {
        if isIdle, let inquiry = soundPressureInquiry { enqueue(.soundPressure(inquiry: inquiry)) }
    }

    private var devicesInquiry: UInt8? {
        let f2 = state.features2
        if !f2.isDisjoint(with: Feature.pairingWithClass) { return Inquiry.devicesWithClass }
        if f2.contains(Feature.pairingClassic) { return Inquiry.devicesClassic }
        return nil
    }

    private var soundPressureInquiry: UInt8? {
        state.features2.filter { Feature.safeListening.contains($0) }.min().map { $0 - Feature.safeListening.lowerBound }
    }

    /// Queues a command; it is sent as soon as the previous one is acknowledged.
    public func enqueue(_ command: Command) {
        // Collapse consecutive writes of the same setting (e.g. slider drags)
        // into the latest value.
        if let last = queue.last, last.type == command.type,
           last.payload.count >= 2, command.payload.count >= 2,
           last.payload[0] == command.payload[0], last.payload[1] == command.payload[1],
           isSetCommand(command) {
            queue[queue.count - 1] = command
        } else {
            queue.append(command)
        }
        pump()
    }

    // MARK: - Setters (optimistically update local state)

    public func setAmbientSound(_ value: AmbientSoundControl, committed: Bool = true) {
        state.ambientSound = value
        enqueue(isV1 ? V1.setAmbientSound(value)
                     : .setAmbientSound(value, inquiry: ambientInquiry, length: ambientLength, committed: committed))
    }

    public func setNoiseButton(_ function: NoiseButtonFunction) {
        state.noiseButton = function
        enqueue(.setNoiseButton(function))
    }

    public func setEqualizerPreset(_ preset: EqualizerPreset) {
        state.equalizer?.preset = preset
        enqueue(isV1 ? V1.setEqualizerPreset(preset) : .setEqualizerPreset(preset))
        // Each preset has its own band values; read them back.
        enqueue(isV1 ? V1.equalizer : .equalizer)
    }

    /// Sends new band levels. Built-in presets can't be edited, so edits made
    /// while one is selected are saved to the Custom preset (as Sony's app does).
    public func setEqualizerBands(_ equalizer: Equalizer) {
        var value = equalizer
        if isV1 {
            value.preset = V1.customPreset
            state.equalizer = value
            enqueue(V1.setEqualizerBands(value))
            return
        }
        if !value.preset.isCustomizable { value.preset = .custom }
        state.equalizer = value
        enqueue(.setEqualizerBands(value))
    }

    public func setSpeakToChat(_ enabled: Bool) {
        state.speakToChatEnabled = enabled
        enqueue(isV1 ? V1.setSpeakToChat(enabled) : .setSpeakToChat(enabled: enabled))
    }

    public func setSpeakToChatConfig(_ config: SpeakToChatConfig) {
        state.speakToChatConfig = config
        enqueue(isV1 ? V1.setSpeakToChatConfig(config) : .setSpeakToChatConfig(config))
    }

    public func setPauseWhenTakenOff(_ enabled: Bool) {
        state.pauseWhenTakenOff = enabled
        enqueue(isV1 ? V1.setPauseWhenTakenOff(enabled) : .setPauseWhenTakenOff(enabled))
    }

    public func setAutomaticPowerOff(_ value: AutomaticPowerOff) {
        state.automaticPowerOff = value
        enqueue(isV1 ? V1.setAutomaticPowerOff(value) : .setAutomaticPowerOff(value, inquiry: autoPowerOffInquiry))
    }

    public func setVoiceGuidance(_ enabled: Bool) {
        state.voiceGuidance = enabled
        enqueue(isV1 ? V1.setVoiceGuidance(enabled) : .setVoiceGuidance(enabled))
    }

    public func setVoiceGuidanceVolume(_ volume: Int) {
        state.voiceGuidanceVolume = volume
        enqueue(.setVoiceGuidanceVolume(volume))
    }

    public func setListeningMode(_ mode: ListeningMode) {
        state.backgroundMusic = mode == .backgroundMusic
        state.cinema = mode == .cinema
        // Turn the other mode off first; the two are exclusive.
        if mode != .cinema { enqueue(.setCinema(false)) }
        if mode != .backgroundMusic { enqueue(.setBackgroundMusic(false, room: state.roomSize ?? .small)) }
        switch mode {
        case .backgroundMusic: enqueue(.setBackgroundMusic(true, room: state.roomSize ?? .small))
        case .cinema: enqueue(.setCinema(true))
        case .standard: break
        }
        // The EQ is locked while a listening mode is on.
        enqueue(.equalizerStatus)
    }

    public func setRoomSize(_ room: RoomSize) {
        state.roomSize = room
        enqueue(.setBackgroundMusic(state.backgroundMusic ?? false, room: room))
    }

    public func setDSEE(_ enabled: Bool) {
        state.dseeExtreme = enabled
        enqueue(isV1 ? V1.setDSEE(enabled) : .setDSEE(enabled))
    }

    public func setConnectionPriority(_ value: ConnectionPriority) {
        state.connectionPriority = value
        enqueue(.setConnectionPriority(value))
    }

    public func setCaptureVoiceDuringCall(_ enabled: Bool) {
        state.captureVoiceDuringCall = enabled
        enqueue(.setGeneralSetting(Inquiry.captureVoice, enabled))
    }

    /// Changing this makes the headphones reconnect.
    public func setMultipoint(_ enabled: Bool) {
        state.multipoint = enabled
        enqueue(.setGeneralSetting(Inquiry.multipoint, enabled))
    }

    public func setTouchPanel(_ enabled: Bool) {
        state.touchPanel = enabled
        enqueue(isV1 ? V1.setTouchPanel(enabled) : .setGeneralSetting(Inquiry.touchPanel, enabled))
    }

    public func setVolume(_ volume: Int) {
        state.volume = volume
        enqueue(.setVolume(volume))
    }

    public func playback(_ command: PlaybackCommand) {
        if command == .play { state.isPlaying = true }
        if command == .pause { state.isPlaying = false }
        enqueue(.playback(command))
    }

    public func startPairing() {
        guard let inquiry = devicesInquiry else { return }
        state.pairingMode = true
        enqueue(.startPairing(inquiry: inquiry))
    }

    public func setSourceConnected(_ device: SourceDevice, connect: Bool) {
        guard let inquiry = devicesInquiry else { return }
        enqueue(.setSourceConnected(device.address, connect: connect, inquiry: inquiry))
    }

    public func switchPlayback(to device: SourceDevice) {
        state.playbackDeviceID = device.connectionID
        enqueue(.switchPlayback(to: device.address))
    }

    public func powerOff() {
        enqueue(isV1 ? V1.powerOff : .powerOff)
    }

    // MARK: - Transport events

    /// Feed bytes received from the transport.
    public func receive<S: Sequence>(_ bytes: S) where S.Element == UInt8 {
        for result in parser.feed(bytes) {
            switch result {
            case .success(let frame): handle(frame)
            case .failure(let error): log?("Dropped malformed frame: \(error)")
            }
        }
    }

    /// Call periodically (e.g. every 250 ms) to resend unacknowledged commands.
    public func tick(now: Date = Date()) {
        // The model didn't answer the feature queries in time: go on without them.
        if let deadline = refreshDeadline, now >= deadline { refreshAll() }

        guard let current = inFlight, now.timeIntervalSince(current.sentAt) >= ackTimeout else { return }
        if current.attempts >= maxAttempts {
            log?("No ACK for \(current.command), giving up")
            inFlight = nil
            pump()
        } else {
            log?("No ACK for \(current.command), retrying")
            transmit(current.command, attempts: current.attempts + 1)
        }
    }

    public var isIdle: Bool { inFlight == nil && queue.isEmpty }

    // MARK: - Internals

    private func handle(_ frame: Frame) {
        switch frame.type {
        case .ack:
            // The ACK carries the sequence number to use for our next command;
            // one that repeats the current number is a duplicate.
            guard frame.sequence != sequence else {
                log?("Ignoring duplicate ACK \(frame.sequence)")
                return
            }
            sequence = frame.sequence
            inFlight = nil
            pump()

        case .command1, .command2:
            // Live sound pressure is polled every second and would flood the log.
            if !(frame.payload.first == Code.safeListeningRet && frame.payload.dropFirst(2).first != 0) {
                log?("← \(frame.type) \(frame.payload.hex)")
            }
            acknowledge(frame.sequence)
            let decoded = isV1 ? V1.decode(type: frame.type, payload: frame.payload)
                               : Decoder.decode(type: frame.type, payload: frame.payload)
            guard let update = decoded else {
                log?("Unhandled \(frame.type) payload \(frame.payload.hex)")
                return
            }
            apply(update)
            onUpdate?(update)
        }
    }

    private func apply(_ update: Update) {
        switch update {
        case .initialized(let version):
            state.apply(update)
            if version == 1 {
                refreshAll()
            } else {
                enqueue(.supportedFunctions1)
                enqueue(.supportedFunctions2)
                refreshDeadline = Date().addingTimeInterval(4)
            }
            return
        case .supportedFunctions(let table, _):
            state.apply(update)
            if table == 2, refreshDeadline != nil { refreshAll() }
            return
        case .ambientSound(_, let inquiry, let length):
            ambientInquiry = inquiry
            ambientLength = length
        case .automaticPowerOff(_, let inquiry):
            autoPowerOffInquiry = inquiry
        case .equalizerPreset(let preset) where state.equalizer == nil:
            // Preset without band values: still show the EQ.
            // shortcut: guesses the layout from the preset; replace if a model proves it wrong.
            let older: Set<UInt8> = [0x00, 0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0xff]
            let layout: EqualizerLayout = isV1 || older.contains(preset.rawValue) ? .fiveBandClearBass : .tenBand
            state.equalizer = Equalizer(preset: preset, layout: layout,
                                        bands: Array(repeating: 0, count: layout.bandCount))
            return
        case .sourceDevicesChanged:
            if let inquiry = devicesInquiry { enqueue(.sourceDevices(inquiry: inquiry)) }
        default:
            break
        }
        state.apply(update)
    }

    private func acknowledge(_ receivedSequence: UInt8) {
        let ack = Frame(type: .ack, sequence: receivedSequence == 0 ? 1 : 0, payload: [])
        send(ack.encoded())
    }

    private func pump() {
        guard inFlight == nil, !queue.isEmpty else { return }
        transmit(queue.removeFirst(), attempts: 1)
    }

    private func transmit(_ command: Command, attempts: Int) {
        inFlight = (command, Date(), attempts)
        if command.payload.first != Code.safeListeningGet { log?("→ \(command)") }
        send(Frame(type: command.type, sequence: sequence, payload: command.payload).encoded())
    }

    /// Writes where only the latest value matters.
    private func isSetCommand(_ command: Command) -> Bool {
        guard let code = command.payload.first else { return false }
        if command.type == .command2 { return code == Code.voiceGuidanceSet }
        return [Code.ambientSet, Code.equalizerSet, Code.systemSet, Code.systemExtSet, Code.powerOptionSet,
                Code.audioSet, Code.generalSet, Code.playParamSet].contains(code)
    }
}
