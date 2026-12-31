#if os(macOS)
import ServiceManagement
import SwiftUI
import SonyProtocol

struct SettingsView: View {
    var body: some View {
        TabView {
            HeadphoneSettingsTab()
                .tabItem { Label("Headphones", systemImage: "headphones") }
            AboutTab()
                .tabItem { Label("About", systemImage: "info.circle") }
            LogTab()
                .tabItem { Label("Log", systemImage: "text.alignleft") }
        }
        .frame(width: 480, height: 560)
    }
}

private struct HeadphoneSettingsTab: View {
    @EnvironmentObject var controller: HeadphoneController
    @State private var confirmPowerOff = false
    @AppStorage(HeadphoneController.greetingKey) private var greeting = true
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section {
                Picker("Device", selection: Binding(
                    get: { controller.selectedDeviceID ?? "" },
                    set: { controller.select($0) }
                )) {
                    if controller.pairedDevices.isEmpty {
                        Text("No paired Sony headphones").tag("")
                    }
                    ForEach(controller.pairedDevices) { device in
                        Text(device.name).tag(device.id)
                    }
                }
            }

            Section("On this Mac") {
                Toggle("Open at login", isOn: Binding(get: { opensAtLogin }, set: setOpensAtLogin))
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
                Toggle("Say the time of day and date when connecting", isOn: $greeting)
                Toggle("Switch noise control with ⌃⌥⌘N", isOn: $controller.noiseShortcut)
                Toggle("Keep using the Mac's microphone", isOn: $controller.keepMacMicrophone)
                    .disabled(MacAudio.builtInMicrophone() == nil)
                Text("Calls sound better when the headphones don't have to be the microphone too.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            let state = controller.state
            let connected = controller.connection == .connected

            Section("Sound") {
                OptionalToggle("DSEE Extreme (upscaling)", state.dseeExtreme) { v in controller.apply { $0.setDSEE(v) } }
                if let priority = state.connectionPriority {
                    Picker("Bluetooth connection", selection: Binding(
                        get: { priority },
                        set: { p in controller.apply { $0.setConnectionPriority(p) } }
                    )) {
                        ForEach(ConnectionPriority.allCases) { Text($0.title).tag($0) }
                    }
                }
            }
            .disabled(!connected)

            Section("Controls") {
                if let button = state.noiseButton {
                    Picker("NC/AMB button", selection: Binding(
                        get: { button },
                        set: { f in controller.apply { $0.setNoiseButton(f) } }
                    )) {
                        ForEach(NoiseButtonFunction.allCases) { Text($0.title).tag($0) }
                    }
                }
                OptionalToggle("Touch sensor control panel", state.touchPanel) { v in controller.apply { $0.setTouchPanel(v) } }
                OptionalToggle("Capture voice during a phone call", state.captureVoiceDuringCall) { v in
                    controller.apply { $0.setCaptureVoiceDuringCall(v) }
                }
            }
            .disabled(!connected)

            Section("Devices") {
                OptionalToggle("Connect to 2 devices simultaneously", state.multipoint) { v in controller.apply { $0.setMultipoint(v) } }
                ForEach(state.sourceDevices ?? []) { device in
                    HStack {
                        Image(systemName: device.isConnected ? "link" : "link.badge.plus")
                            .foregroundStyle(device.isConnected ? Color.accentColor : .secondary)
                        Text(device.name)
                        if device.isConnected, device.connectionID == state.playbackDeviceID {
                            Text("Playing").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if device.isConnected, device.connectionID != state.playbackDeviceID {
                            Button("Play Here") { controller.apply { $0.switchPlayback(to: device) } }
                        }
                        Button(device.isConnected ? "Disconnect" : "Connect") {
                            controller.apply { $0.setSourceConnected(device, connect: !device.isConnected) }
                        }
                    }
                }
                if state.pairingMode != nil {
                    Button(state.pairingMode == true ? "Pairing mode is on…" : "Pair a New Device") {
                        controller.apply { $0.startPairing() }
                    }
                    .disabled(state.pairingMode == true)
                }
            }
            .disabled(!connected)

            Section("Speak-to-Chat") {
                Toggle("Speak-to-Chat", isOn: Binding(
                    get: { state.speakToChatEnabled ?? false },
                    set: { controller.setSpeakToChat($0) }
                ))
                .disabled(state.speakToChatEnabled == nil)

                if let config = state.speakToChatConfig {
                    Picker("Voice detection sensitivity", selection: Binding(
                        get: { config.sensitivity },
                        set: { controller.setSpeakToChatConfig(SpeakToChatConfig(sensitivity: $0, timeout: config.timeout)) }
                    )) {
                        ForEach(SpeakToChatSensitivity.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("End Speak-to-Chat", selection: Binding(
                        get: { config.timeout },
                        set: { controller.setSpeakToChatConfig(SpeakToChatConfig(sensitivity: config.sensitivity, timeout: $0)) }
                    )) {
                        ForEach(SpeakToChatTimeout.allCases) { Text($0.title).tag($0) }
                    }
                }
            }
            .disabled(!connected)

            Section("System") {
                Toggle("Pause when headphones are taken off", isOn: Binding(
                    get: { state.pauseWhenTakenOff ?? false },
                    set: { controller.setPauseWhenTakenOff($0) }
                ))
                .disabled(state.pauseWhenTakenOff == nil)

                Toggle("Voice guidance", isOn: Binding(
                    get: { state.voiceGuidance ?? false },
                    set: { controller.setVoiceGuidance($0) }
                ))
                .disabled(state.voiceGuidance == nil)

                if let volume = state.voiceGuidanceVolume {
                    Stepper("Voice guidance volume: \(volume)", value: Binding(
                        get: { volume },
                        set: { v in controller.apply { $0.setVoiceGuidanceVolume(v) } }
                    ), in: -2...2)
                }

                Picker("Automatic power off", selection: Binding(
                    get: { state.automaticPowerOff ?? .off },
                    set: { controller.setAutomaticPowerOff($0) }
                )) {
                    ForEach(AutomaticPowerOff.allCases) { Text($0.title).tag($0) }
                }
                .disabled(state.automaticPowerOff == nil)

                Button("Turn Off Headphones…", role: .destructive) { confirmPowerOff = true }
                    .confirmationDialog("Turn off the headphones?", isPresented: $confirmPowerOff) {
                        Button("Turn Off", role: .destructive) { controller.powerOff() }
                    }
            }
            .disabled(!connected)
        }
        .formStyle(.grouped)
    }

    private func setOpensAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = SMAppService.mainApp.status == .requiresApproval
                ? "Allow XM6 Connect in System Settings › General › Login Items." : nil
        } catch {
            loginError = error.localizedDescription
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}

/// A toggle that is only shown when the headphones reported the setting.
private struct OptionalToggle: View {
    let title: String
    let value: Bool?
    let set: (Bool) -> Void

    init(_ title: String, _ value: Bool?, set: @escaping (Bool) -> Void) {
        self.title = title
        self.value = value
        self.set = set
    }

    var body: some View {
        if let value {
            Toggle(title, isOn: Binding(get: { value }, set: set))
        }
    }
}

private struct AboutTab: View {
    @EnvironmentObject var controller: HeadphoneController

    var body: some View {
        Form {
            LabeledContent("Model", value: controller.state.modelName ?? controller.deviceName)
            LabeledContent("Color", value: controller.state.modelColor?.title(for: controller.state.modelName ?? controller.deviceName) ?? "—")
            LabeledContent("Firmware", value: controller.state.firmwareVersion ?? "—")
            LabeledContent("Audio codec", value: controller.state.codec?.title ?? "—")
            LabeledContent("Protocol version", value: controller.state.protocolVersion.map { "v\($0)" } ?? "—")
            Section {
                Text("XM6 Connect is an unofficial, community-made app. It isn't affiliated with or endorsed by Sony. Sony, WH-1000XM6 and Sound Connect are trademarks of Sony Group Corporation.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct LogTab: View {
    @EnvironmentObject var controller: HeadphoneController

    var body: some View {
        VStack(alignment: .leading) {
            ScrollView {
                Text(controller.log.joined(separator: "\n"))
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Spacer()
                Button("Copy Log") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(controller.log.joined(separator: "\n"), forType: .string)
                }
            }
        }
        .padding()
    }
}
#endif
