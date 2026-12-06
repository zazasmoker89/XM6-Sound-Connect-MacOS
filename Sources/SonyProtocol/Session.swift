import Foundation

/// Drives a conversation with the headphones over any byte transport.
///
/// The headphones accept one command at a time: every command must be
/// acknowledged (an ACK frame) before the next is sent, and the sequence number
/// alternates between 0 and 1 based on the ACKs. Every data message the
/// headphones send must be acknowledged in turn.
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
    /// Whether the device answers ambient sound queries with the 8-byte (0x17) form.
    public private(set) var usesExtendedAmbientSound = false

    /// How long to wait for an ACK before resending, and how many times to try.
    public var ackTimeout: TimeInterval = 1.0
    public var maxAttempts = 3

    private var parser = FrameParser()
    private var sequence: UInt8 = 0
    private var queue: [Command] = []
    private var inFlight: (command: Command, sentAt: Date, attempts: Int)?

    public init(send: @escaping ([UInt8]) -> Void) {
        self.send = send
    }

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
        usesExtendedAmbientSound = false
    }

    /// Requests every setting the app shows.
    public func refreshAll() {
        enqueue(.firmwareVersion)
        enqueue(.audioCodec)
        enqueue(.battery)
        // Ask for both ambient variants; the device answers the one it supports.
        enqueue(.ambientSound(extended: false))
        enqueue(.ambientSound(extended: true))
        enqueue(.equalizer)
        enqueue(.speakToChatEnabled)
        enqueue(.speakToChatConfig)
        enqueue(.pauseWhenTakenOff)
        enqueue(.automaticPowerOff)
        enqueue(.voiceGuidance)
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

    // MARK: - Convenience setters (optimistically update local state)

    public func setAmbientSound(_ value: AmbientSoundControl, committed: Bool = true) {
        state.ambientSound = value
        enqueue(.setAmbientSound(value, extended: usesExtendedAmbientSound, committed: committed))
    }

    public func setEqualizerPreset(_ preset: EqualizerPreset) {
        state.equalizer?.preset = preset
        enqueue(.setEqualizerPreset(preset))
        // Each preset has its own band values; read them back.
        enqueue(.equalizer)
    }

    /// Sends new band levels. Built-in presets can't be edited, so edits made
    /// while one is selected are saved to the Custom preset (as Sony's app does).
    public func setEqualizerBands(_ equalizer: Equalizer) {
        var value = equalizer
        if !value.preset.isCustomizable { value.preset = .custom }
        state.equalizer = value
        enqueue(.setEqualizerBands(value))
    }

    public func setSpeakToChat(_ enabled: Bool) {
        state.speakToChatEnabled = enabled
        enqueue(.setSpeakToChat(enabled: enabled))
    }

    public func setSpeakToChatConfig(_ config: SpeakToChatConfig) {
        state.speakToChatConfig = config
        enqueue(.setSpeakToChatConfig(config))
    }

    public func setPauseWhenTakenOff(_ enabled: Bool) {
        state.pauseWhenTakenOff = enabled
        enqueue(.setPauseWhenTakenOff(enabled))
    }

    public func setAutomaticPowerOff(_ value: AutomaticPowerOff) {
        state.automaticPowerOff = value
        enqueue(.setAutomaticPowerOff(value))
    }

    public func setVoiceGuidance(_ enabled: Bool) {
        state.voiceGuidance = enabled
        enqueue(.setVoiceGuidance(enabled))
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
            log?("← \(frame.type) \(frame.payload.hex)")
            acknowledge(frame.sequence)
            guard let update = Decoder.decode(type: frame.type, payload: frame.payload) else {
                log?("Unhandled \(frame.type) payload \(frame.payload.hex)")
                return
            }
            if case .ambientSound(_, let extended) = update {
                usesExtendedAmbientSound = extended
            }
            state.apply(update)
            if case .initialized = update {
                refreshAll()
            }
            onUpdate?(update)
        }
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
        log?("→ \(command)")
        send(Frame(type: command.type, sequence: sequence, payload: command.payload).encoded())
    }

    private func isSetCommand(_ command: Command) -> Bool {
        guard let code = command.payload.first else { return false }
        if command.type == .command2 { return code == Code.voiceGuidanceSet }
        return [Code.ambientSet, Code.equalizerSet, Code.systemSet, Code.systemExtSet, Code.powerOptionSet].contains(code)
    }
}
