#if os(macOS)
import AppKit
import AVFoundation
import Carbon.HIToolbox
import IOBluetooth
import SonyProtocol

/// Owns the Bluetooth connection and exposes the headphone state to SwiftUI.
@MainActor
final class HeadphoneController: ObservableObject {
    enum ConnectionState: Equatable {
        case noDevice
        case disconnected
        case connecting
        case connected
        /// Let go so Sound Connect on the phone can take over, until the user or the headphones reconnect.
        case released
        case failed(String)
    }

    struct PairedDevice: Identifiable, Hashable {
        let id: String // Bluetooth address
        let name: String
    }

    @Published private(set) var connection: ConnectionState = .disconnected
    @Published private(set) var state = HeadphoneState()
    @Published private(set) var pairedDevices: [PairedDevice] = []
    @Published var selectedDeviceID: String? {
        didSet { UserDefaults.standard.set(selectedDeviceID, forKey: "selectedDeviceID") }
    }
    @Published private(set) var log: [String] = []

    /// The menu bar icon is hidden without headphones, until the user opens the app again.
    var showsIcon: Bool { iconRequested || (connection != .disconnected && connection != .noDevice) }
    @Published private var iconRequested = false
    func requestIcon() { iconRequested = true }

    var deviceName: String {
        pairedDevices.first { $0.id == selectedDeviceID }?.name ?? "Sony headphones"
    }

    private var transport: BluetoothTransport?
    private var session: Session?
    private var tickTimer: Timer?
    private var batteryTimer: Timer?
    private var retryTimer: Timer?
    private var connectObserver: IOBluetoothUserNotification?
    private var disconnectObserver: IOBluetoothUserNotification?
    private let notificationTarget = NotificationTarget()

    nonisolated static let greetingKey = "spokenGreeting"
    private let speech = AVSpeechSynthesizer()
    private var greetWhenConnected = false

    /// Stops macOS from switching to the headphones' microphone, which lowers their sound quality.
    @Published var keepMacMicrophone = UserDefaults.standard.bool(forKey: "keepMacMicrophone") {
        didSet {
            UserDefaults.standard.set(keepMacMicrophone, forKey: "keepMacMicrophone")
            restoreMacMicrophone()
        }
    }
    /// Control-Option-Command-N, in any app.
    @Published var noiseShortcut = UserDefaults.standard.bool(forKey: "noiseShortcut") {
        didSet {
            UserDefaults.standard.set(noiseShortcut, forKey: "noiseShortcut")
            updateShortcut()
        }
    }
    private var hotKey: EventHotKeyRef?

    init() {
        selectedDeviceID = UserDefaults.standard.string(forKey: "selectedDeviceID")
        notificationTarget.controller = self
        refreshPairedDevices()
        // Connect automatically whenever the headphones connect to the Mac.
        connectObserver = IOBluetoothDevice.register(
            forConnectNotifications: notificationTarget,
            selector: #selector(NotificationTarget.deviceConnected(_:device:))
        )
        MacAudio.onInputChange { [weak self] in
            Task { @MainActor in self?.restoreMacMicrophone() }
        }
        installShortcutHandler()
        updateShortcut()
        // Bluetooth notifications can be missed and the control channel can drop while the headphones stay connected.
        retryTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.connection != .connecting, self.connection != .connected,
                      self.connectedDevice() != nil else { return }
                self.connect()
            }
        }
        connect()
    }

    // MARK: Mac microphone and keyboard shortcut

    private func restoreMacMicrophone() {
        guard keepMacMicrophone, let address = selectedDeviceID,
              MacAudio.inputUID()?.localizedCaseInsensitiveContains(address) == true,
              let microphone = MacAudio.builtInMicrophone() else { return }
        appendLog(MacAudio.setInput(microphone) ? "Kept the Mac's microphone" : "Couldn't switch to the Mac's microphone")
    }

    private func installShortcutHandler() {
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return noErr }
            let controller = Unmanaged<HeadphoneController>.fromOpaque(context).takeUnretainedValue()
            Task { @MainActor in controller.toggleNoiseCancelling() }
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), nil)
    }

    private func updateShortcut() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        guard noiseShortcut else { return }
        let id = EventHotKeyID(signature: OSType(0x584D3643), id: 1) // "XM6C"
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_N), UInt32(controlKey | optionKey | cmdKey), id,
                                         GetApplicationEventTarget(), 0, &hotKey)
        if status != noErr { appendLog("Couldn't register the keyboard shortcut (\(status))") }
    }

    private func toggleNoiseCancelling() {
        guard let mode = state.ambientSound?.mode else { return }
        setNoiseMode(mode == .noiseCancelling ? .ambientSound : .noiseCancelling)
    }

    // MARK: Devices

    /// Lists paired Sony headphones, preferring the WH-1000XM6.
    func refreshPairedDevices() {
        let devices = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        pairedDevices = devices
            .compactMap { device -> PairedDevice? in
                guard let name = device.name, let address = device.addressString else { return nil }
                return PairedDevice(id: address, name: name)
            }
            .filter { Self.looksLikeSony($0.name) }
            .sorted { lhs, rhs in
                lhs.name.contains("XM6") && !rhs.name.contains("XM6")
            }

        if selectedDeviceID == nil || !pairedDevices.contains(where: { $0.id == selectedDeviceID }) {
            selectedDeviceID = pairedDevices.first?.id
        }
        if pairedDevices.isEmpty && connection != .connected {
            connection = .noDevice
        }
    }

    private static func looksLikeSony(_ name: String) -> Bool {
        let prefixes = ["WH-", "WF-", "WI-", "LinkBuds", "ULT WEAR", "INZONE"]
        return prefixes.contains { name.localizedCaseInsensitiveContains($0) }
    }

    func select(_ id: String) {
        guard id != selectedDeviceID else { return }
        disconnect()
        selectedDeviceID = id
        connect()
    }

    // MARK: Connection

    /// `force` (the user pressed Connect) tries the selected headphones even if macOS says they aren't connected.
    func connect(force: Bool = false) {
        guard connection != .connecting, connection != .connected, force || connection != .released else { return }
        refreshPairedDevices()
        guard let selected = selectedDeviceID else {
            connection = .noDevice
            return
        }
        if force { appendLog("Connect pressed; sound device present: \(MacAudio.hasDevice(bluetoothAddress: selected))") }
        // Only try when headphones are actually connected to this Mac; the
        // connect notification will call us again when they are.
        guard let device = connectedDevice() ?? (force ? IOBluetoothDevice(addressString: selected) : nil) else {
            connection = .disconnected
            return
        }
        if let address = device.addressString, address != selectedDeviceID { selectedDeviceID = address }

        connection = .connecting
        let transport = BluetoothTransport(device: device)
        let session = Session { [weak transport] bytes in transport?.write(bytes) }
        session.log = { [weak self] message in
            Task { @MainActor in self?.appendLog(message) }
        }
        session.onUpdate = { [weak self, weak session] _ in
            guard let self, let session else { return }
            self.state = session.state
            if self.connection == .connecting {
                self.connection = .connected
                self.iconRequested = false
                if self.greetWhenConnected { self.greet() }
                self.greetWhenConnected = false
            }
        }

        transport.onOpen = { [weak self, weak session] in
            self?.appendLog("Control channel open")
            session?.start()
        }
        transport.onData = { [weak session] bytes in
            session?.receive(bytes)
        }
        transport.onClose = { [weak self] error in
            guard let self else { return }
            let wasConnected = self.connection == .connected
            self.teardown()
            if let error {
                self.connection = .failed(error.localizedDescription)
                self.appendLog("Closed: \(error.localizedDescription)")
            } else {
                // The channel can close while the headphones stay connected; don't call that "not connected".
                self.connection = self.connectedDevice() == nil ? .disconnected
                    : .failed("The headphones closed the control channel. If Sound Connect is open on your phone, close it. Trying again…")
                self.appendLog("Control channel closed")
                if wasConnected { self.connectSoon() }
            }
        }

        self.transport = transport
        self.session = session

        // Kept after a failed connection, to notice when the headphones leave.
        disconnectObserver?.unregister()
        disconnectObserver = device.register(
            forDisconnectNotification: notificationTarget,
            selector: #selector(NotificationTarget.deviceDisconnected(_:device:))
        )

        tickTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.session?.tick() }
        }
        // Battery etc. are pushed by the headphones, but poll occasionally too.
        batteryTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.session?.refreshLive() }
        }

        transport.open()
    }

    /// Called every second by the menu, whose view can outlive its window: skip while nothing is on screen.
    func pollSoundPressure() {
        guard connection == .connected, NSApp.windows.contains(where: { $0.isVisible && $0.frame.width > 300 }) else { return }
        session?.refreshSoundPressure()
    }

    /// The headphones have no greeting of their own over this connection, so the Mac speaks it.
    private func greet() {
        guard UserDefaults.standard.object(forKey: Self.greetingKey) as? Bool ?? true,
              let address = selectedDeviceID else { return }
        Task {
            // Wait until macOS plays through the headphones, so it never comes out of the speakers.
            for _ in 0..<20 {
                if connection != .connected { return }
                if MacAudio.outputUID()?.localizedCaseInsensitiveContains(address) == true {
                    let utterance = AVSpeechUtterance(string: spokenGreeting(at: Date()))
                    utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
                    speech.speak(utterance)
                    return
                }
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
            appendLog("No greeting: the headphones aren't the Mac's sound output")
        }
    }

    /// The selected headphones if they are connected to this Mac, otherwise any other connected Sony pair.
    private func connectedDevice() -> IOBluetoothDevice? {
        let devices = ((IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? [])
            .filter { Self.looksLikeSony($0.name ?? "") }
            // isConnected() can wrongly say no while sound already plays through the headphones.
            .filter { $0.isConnected() || MacAudio.hasDevice(bluetoothAddress: $0.addressString ?? "-") }
        return devices.first { $0.addressString == selectedDeviceID } ?? devices.first
    }

    private func connectSoon() {
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            self?.connect()
        }
    }

    /// The headphones accept one controlling app at a time.
    func releaseForPhone() {
        teardown()
        connection = .released
        appendLog("Released for the phone")
    }

    func disconnect() {
        teardown()
        connection = .disconnected
    }

    private func teardown() {
        tickTimer?.invalidate()
        batteryTimer?.invalidate()
        tickTimer = nil
        batteryTimer = nil
        transport?.onClose = nil
        transport?.close()
        transport = nil
        session = nil
        state = HeadphoneState()
    }

    fileprivate func handleDeviceConnected(_ device: IOBluetoothDevice) {
        guard let name = device.name, Self.looksLikeSony(name) else { return }
        refreshPairedDevices()
        guard connection != .connected else { return }
        greetWhenConnected = true
        // Give the audio profiles a moment to settle before opening RFCOMM.
        connectSoon()
    }

    fileprivate func handleDeviceDisconnected(_ device: IOBluetoothDevice) {
        guard device.addressString == selectedDeviceID else { return }
        disconnect()
    }

    // MARK: Settings

    func refresh() { session?.refreshAll() }

    func setNoiseMode(_ mode: NoiseMode) {
        var value = state.ambientSound ?? AmbientSoundControl(mode: mode, focusOnVoice: false, level: 20)
        value.mode = mode
        apply { $0.setAmbientSound(value) }
    }

    func setAmbientLevel(_ level: Int, committed: Bool) {
        guard var value = state.ambientSound else { return }
        value.level = level
        apply { $0.setAmbientSound(value, committed: committed) }
    }

    func setFocusOnVoice(_ enabled: Bool) {
        guard var value = state.ambientSound else { return }
        value.focusOnVoice = enabled
        apply { $0.setAmbientSound(value) }
    }

    func setEqualizerPreset(_ preset: EqualizerPreset) { apply { $0.setEqualizerPreset(preset) } }
    func setEqualizerBands(_ equalizer: Equalizer) { apply { $0.setEqualizerBands(equalizer) } }
    func setSpeakToChat(_ enabled: Bool) { apply { $0.setSpeakToChat(enabled) } }
    func setSpeakToChatConfig(_ config: SpeakToChatConfig) { apply { $0.setSpeakToChatConfig(config) } }
    func setPauseWhenTakenOff(_ enabled: Bool) { apply { $0.setPauseWhenTakenOff(enabled) } }
    func setAutomaticPowerOff(_ value: AutomaticPowerOff) { apply { $0.setAutomaticPowerOff(value) } }
    func setVoiceGuidance(_ enabled: Bool) { apply { $0.setVoiceGuidance(enabled) } }
    func powerOff() { apply { $0.powerOff() } }

    /// Runs any session setter and publishes the new state.
    func apply(_ change: (Session) -> Void) {
        guard let session else { return }
        change(session)
        state = session.state
    }

    private func appendLog(_ message: String) {
        let stamp = Date().formatted(date: .omitted, time: .standard)
        log.append("\(stamp)  \(message)")
        if log.count > 500 { log.removeFirst(log.count - 500) }
    }
}

/// IOBluetooth delivers notifications through Objective-C selectors.
private final class NotificationTarget: NSObject {
    weak var controller: HeadphoneController?

    @objc func deviceConnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        Task { @MainActor [weak controller = self.controller] in controller?.handleDeviceConnected(device) }
    }

    @objc func deviceDisconnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        Task { @MainActor [weak controller = self.controller] in controller?.handleDeviceDisconnected(device) }
    }
}
#endif
