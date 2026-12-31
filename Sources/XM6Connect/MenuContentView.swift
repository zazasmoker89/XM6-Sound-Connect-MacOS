#if os(macOS)
import SwiftUI
import SonyProtocol

struct MenuContentView: View {
    @EnvironmentObject var controller: HeadphoneController

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HeaderView()

            switch controller.connection {
            case .connected:
                SourcePicker()
                Divider()
                NoiseControlSection()
                if controller.state.listeningMode != nil {
                    Divider()
                    ListeningModeSection()
                }
                Divider()
                EqualizerSection()
                if controller.state.isPlaying != nil || controller.state.volume != nil {
                    Divider()
                    PlaybackSection()
                }
            case .connecting:
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Connecting…").foregroundStyle(.secondary)
                }
            case .noDevice:
                Text("No paired Sony headphones found. Pair them in System Settings › Bluetooth first.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            case .disconnected:
                Text("Headphones aren't connected to this Mac.")
                    .foregroundStyle(.secondary)
                Button("Connect") { controller.connect(force: true) }
            case .released:
                Text("You can use Sound Connect on your phone now. Close it there before you take control back.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Control from This Mac") { controller.connect(force: true) }
            case .failed(let message):
                Text(message)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Try Again") { controller.connect(force: true) }
            }

            Divider()
            FooterView()
        }
        .padding(16)
        .frame(width: 380)
    }
}

private struct HeaderView: View {
    @EnvironmentObject var controller: HeadphoneController

    var body: some View {
        let state = controller.state
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(state.modelName ?? controller.deviceName).font(.headline)
                Spacer()
                if let codec = state.codec { Text(codec.title) }
                if state.dseeExtreme == true { Text("DSEE Extreme") }
            }
            .font(.caption.weight(.semibold))
            if controller.connection == .connected {
                HStack(spacing: 16) {
                    if let color = state.modelColor {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(color.swatch)
                                .overlay(Circle().strokeBorder(.secondary, lineWidth: 0.5))
                                .frame(width: 14, height: 14)
                            Text(color.title(for: state.modelName ?? controller.deviceName))
                        }
                    }
                    if state.measuresSoundPressure {
                        Label(state.soundPressure.map { "\($0) dB" } ?? "– dB", systemImage: "ear")
                            .monospacedDigit()
                            .help("Sound level at your ears, measured by the headphones while something plays")
                    }
                    if let battery = state.battery {
                        Label("\(battery.level)%", systemImage: batterySymbol(battery))
                    }
                }
                .font(.title3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task {
            while !Task.isCancelled {
                controller.pollSoundPressure()
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    private func batterySymbol(_ battery: Battery) -> String {
        if battery.charging { return "battery.100.bolt" }
        switch battery.level {
        case ..<13: return "battery.0"
        case ..<38: return "battery.25"
        case ..<63: return "battery.50"
        case ..<88: return "battery.75"
        default: return "battery.100"
        }
    }
}

/// Chooses which device plays, when the headphones are connected to two at once.
private struct SourcePicker: View {
    @EnvironmentObject var controller: HeadphoneController

    var body: some View {
        let devices = (controller.state.sourceDevices ?? []).filter(\.isConnected)
        if devices.count > 1 {
            Picker("Play from", selection: Binding(
                get: { controller.state.playbackDeviceID ?? 0 },
                set: { id in
                    guard let device = devices.first(where: { $0.connectionID == id }) else { return }
                    controller.apply { $0.switchPlayback(to: device) }
                }
            )) {
                if !devices.contains(where: { $0.connectionID == controller.state.playbackDeviceID }) {
                    Text("–").tag(controller.state.playbackDeviceID ?? 0)
                }
                ForEach(devices) { Text($0.name).tag($0.connectionID) }
            }
        }
    }
}

private struct NoiseControlSection: View {
    @EnvironmentObject var controller: HeadphoneController
    @State private var draggingLevel: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Noise Control").font(.subheadline.weight(.semibold))

            HStack(alignment: .top) {
                ForEach(NoiseMode.allCases) { mode in
                    NoiseModeButton(mode: mode, selected: controller.state.ambientSound?.mode == mode) {
                        controller.setNoiseMode(mode)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .disabled(controller.state.ambientSound == nil)

            if let ambient = controller.state.ambientSound, ambient.mode == .ambientSound {
                HStack {
                    Image(systemName: "speaker.wave.1").foregroundStyle(.secondary)
                    Slider(
                        value: Binding(
                            get: { draggingLevel ?? Double(ambient.level) },
                            set: { draggingLevel = $0 }
                        ),
                        in: 1...20,
                        step: 1,
                        onEditingChanged: { editing in
                            if !editing, let level = draggingLevel {
                                controller.setAmbientLevel(Int(level), committed: true)
                                draggingLevel = nil
                            }
                        }
                    )
                    Image(systemName: "speaker.wave.3").foregroundStyle(.secondary)
                    Text("\(Int(draggingLevel ?? Double(ambient.level)))")
                        .monospacedDigit()
                        .frame(width: 22, alignment: .trailing)
                }
                Toggle("Focus on Voice", isOn: Binding(
                    get: { ambient.focusOnVoice },
                    set: { controller.setFocusOnVoice($0) }
                ))
                if let auto = ambient.autoAmbient {
                    Toggle("Auto Ambient Sound", isOn: Binding(
                        get: { auto },
                        set: { on in var v = ambient; v.autoAmbient = on; controller.apply { $0.setAmbientSound(v) } }
                    ))
                }
            }
        }
    }
}

/// A round mode button with its name underneath.
private struct NoiseModeButton: View {
    let mode: NoiseMode
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 20))
                    .frame(width: 44, height: 44)
                    .foregroundStyle(selected ? Color.black : Color.primary)
                    .background(Circle().fill(selected ? Color.orange.opacity(0.85) : Color.clear))
                    .overlay(Circle().strokeBorder(selected ? Color.clear : Color.secondary, lineWidth: 1.5))
                Text(mode.title)
                    .font(.caption)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(mode.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var symbol: String {
        switch mode {
        case .noiseCancelling: return "person.crop.circle"
        case .ambientSound: return "person.wave.2"
        case .off: return "circle"
        }
    }
}

private struct EqualizerSection: View {
    @EnvironmentObject var controller: HeadphoneController
    /// Band values while a slider is being dragged; sent on release.
    @State private var editing: Equalizer?

    var body: some View {
        let current = controller.state.equalizer
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Equalizer").font(.subheadline.weight(.semibold))
                Spacer()
                Picker("Preset", selection: Binding(
                    get: { current?.preset ?? .off },
                    set: { controller.setEqualizerPreset($0) }
                )) {
                    ForEach(presets(for: current)) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
                .labelsHidden()
                .frame(width: 140)
            }
            .disabled(current == nil)

            if controller.state.equalizerAvailable == false {
                Text("The equalizer is unavailable right now (e.g. while DSEE or a listening mode is active).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if current == nil {
                Text("The headphones haven't reported their equalizer yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let current {
                let eq = editing ?? current
                let layout = eq.layout
                HStack(alignment: .bottom, spacing: 2) {
                    if layout.hasClearBass {
                        BandSlider(label: "Clear\nBass", value: eq.clearBass, range: layout.range) { value, done in
                            var e = eq; e.clearBass = value; update(e, done: done)
                        }
                        Divider().frame(height: 120)
                    }
                    ForEach(0..<layout.bandCount, id: \.self) { i in
                        BandSlider(label: layout.bandLabels[i], value: eq.bands[safe: i] ?? 0, range: layout.range) { value, done in
                            var e = eq
                            if e.bands.indices.contains(i) { e.bands[i] = value }
                            update(e, done: done)
                        }
                    }
                }
                .frame(maxWidth: .infinity)

                let correction = AutoEq.correction(for: controller.state.modelName ?? controller.deviceName, current: current)
                HStack {
                    if !current.preset.isCustomizable {
                        Text("Moving a slider switches to Custom.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let correction {
                        Button("Auto") { controller.setEqualizerBands(correction) }
                            .controlSize(.small)
                    }
                    Button("Reset to Flat") { controller.setEqualizerBands(current.flattened) }
                        .controlSize(.small)
                }
                if correction != nil {
                    Text("Auto brings this model close to the Harman target, a sound most listeners prefer. It replaces your custom bands.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// The model's presets, plus the active one if it isn't in the list.
    private func presets(for eq: Equalizer?) -> [EqualizerPreset] {
        guard let eq else { return [] }
        var list = eq.layout.presets
        if !list.contains(eq.preset) { list.insert(eq.preset, at: 0) }
        return list
    }

    private func update(_ eq: Equalizer, done: Bool) {
        if done {
            editing = nil
            controller.setEqualizerBands(eq)
        } else {
            editing = eq
        }
    }
}

private struct ListeningModeSection: View {
    @EnvironmentObject var controller: HeadphoneController

    var body: some View {
        let mode = controller.state.listeningMode ?? .standard
        VStack(alignment: .leading, spacing: 10) {
            Text("Listening Mode").font(.subheadline.weight(.semibold))
            Picker("Listening Mode", selection: Binding(
                get: { mode },
                set: { m in controller.apply { $0.setListeningMode(m) } }
            )) {
                ForEach(ListeningMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if mode == .backgroundMusic, let room = controller.state.roomSize {
                Picker("Room", selection: Binding(
                    get: { room },
                    set: { r in controller.apply { $0.setRoomSize(r) } }
                )) {
                    ForEach(RoomSize.allCases) { Text($0.title).tag($0) }
                }
            }
        }
    }
}

private struct PlaybackSection: View {
    @EnvironmentObject var controller: HeadphoneController
    @State private var draggingVolume: Double?

    var body: some View {
        let state = controller.state
        VStack(alignment: .leading, spacing: 8) {
            if let song = state.nowPlaying, !song.title.isEmpty {
                Text(song.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text([song.artist, song.album].filter { !$0.isEmpty }.joined(separator: " — "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            if let playing = state.isPlaying {
                HStack(spacing: 20) {
                    Spacer()
                    Button { controller.apply { $0.playback(.previous) } } label: { Image(systemName: "backward.fill") }
                        .accessibilityLabel("Previous")
                    Button { controller.apply { $0.playback(playing ? .pause : .play) } } label: {
                        Image(systemName: playing ? "pause.fill" : "play.fill")
                    }
                    .accessibilityLabel(playing ? "Pause" : "Play")
                    Button { controller.apply { $0.playback(.next) } } label: { Image(systemName: "forward.fill") }
                        .accessibilityLabel("Next")
                    Spacer()
                }
                .buttonStyle(.borderless)
                .font(.title3)
            }
            if let volume = state.volume {
                HStack {
                    Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                    Slider(
                        value: Binding(get: { draggingVolume ?? Double(volume) }, set: { draggingVolume = $0 }),
                        in: 0...30,
                        step: 1,
                        onEditingChanged: { editing in
                            if !editing, let v = draggingVolume {
                                controller.apply { $0.setVolume(Int(v)) }
                                draggingVolume = nil
                            }
                        }
                    )
                    .accessibilityLabel("Headphone volume")
                    Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// A vertical slider for one EQ band. Drawn by hand: a rotated `Slider` doesn't render in the menu bar window.
private struct BandSlider: View {
    let label: String
    let value: Int
    let range: ClosedRange<Int>
    let onChange: (Int, Bool) -> Void

    var body: some View {
        VStack(spacing: 4) {
            Text(value > 0 ? "+\(value)" : "\(value)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
            GeometryReader { geo in
                let height = geo.size.height
                ZStack(alignment: .top) {
                    Capsule().fill(.quaternary).frame(width: 4)
                    Rectangle().fill(.tertiary).frame(width: 12, height: 1).offset(y: height / 2) // 0 dB
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 14, height: 14)
                        .shadow(radius: 1)
                        .offset(y: height * (1 - fraction) - 7)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { onChange(level(at: $0.location.y, height: height), false) }
                        .onEnded { onChange(level(at: $0.location.y, height: height), true) }
                )
            }
            .frame(width: 26, height: 100)
            .padding(.vertical, 7)
            .accessibilityElement()
            .accessibilityLabel(label.replacingOccurrences(of: "\n", with: " "))
            .accessibilityValue("\(value)")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: onChange(min(value + 1, range.upperBound), true)
                case .decrement: onChange(max(value - 1, range.lowerBound), true)
                @unknown default: break
                }
            }
            Text(label)
                .font(.caption2)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .multilineTextAlignment(.center)
                .frame(height: 26)
        }
        .frame(maxWidth: .infinity)
    }

    private var span: Int { range.upperBound - range.lowerBound }
    private var fraction: CGFloat { CGFloat(min(max(value, range.lowerBound), range.upperBound) - range.lowerBound) / CGFloat(span) }

    private func level(at y: CGFloat, height: CGFloat) -> Int {
        let fraction = 1 - min(max(y / height, 0), 1)
        return range.lowerBound + Int((fraction * CGFloat(span)).rounded())
    }
}

private struct FooterView: View {
    @EnvironmentObject var controller: HeadphoneController

    var body: some View {
        HStack {
            if #available(macOS 14.0, *) {
                SettingsLink { Text("Settings…") }
            } else {
                Button("Settings…") {
                    NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
                }
            }
            Spacer()
            if controller.connection == .connected {
                Button("Use Phone App") { controller.releaseForPhone() }
                    .help("Lets Sound Connect on your phone control the headphones. Sound keeps playing.")
                Button { controller.refresh() } label: { Image(systemName: "arrow.clockwise") }
                    .help("Refresh")
            }
            Button("Quit") { NSApp.terminate(nil) }
        }
        .buttonStyle(.borderless)
        .onAppear { NSApp.activate(ignoringOtherApps: true) }
    }
}

extension ModelColor {
    /// Approximate shade for the color dot.
    var swatch: Color {
        switch self {
        case .default, .black: return Color(white: 0.12)
        case .white: return .white
        case .silver: return Color(red: 0.80, green: 0.80, blue: 0.78)
        case .red: return .red
        case .blue: return Color(red: 0.15, green: 0.20, blue: 0.35)
        case .pink: return Color(red: 0.87, green: 0.73, blue: 0.70)
        case .yellow: return .yellow
        case .green: return Color(red: 0.54, green: 0.59, blue: 0.49)
        case .gray: return .gray
        case .gold: return Color(red: 0.83, green: 0.69, blue: 0.40)
        case .cream: return Color(red: 0.95, green: 0.91, blue: 0.80)
        case .orange: return .orange
        case .brown: return Color(red: 0.72, green: 0.63, blue: 0.57)
        case .violet: return .purple
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
#endif
