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
                Button("Connect") { controller.connect() }
            case .failed(let message):
                Text(message)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Try Again") { controller.connect() }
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
        let shade = state.modelColor?.swatch ?? Color.gray
        VStack(spacing: 6) {
            FloatingHeadphones(color: shade)
            Text(state.modelName ?? controller.deviceName)
                .font(.title2.weight(.bold))
            HStack(spacing: 10) {
                if let battery = state.battery {
                    Label("\(battery.level)%", systemImage: batterySymbol(battery))
                }
                if let color = state.modelColor {
                    Text(color.title)
                }
                if let db = state.soundPressure {
                    Label("\(db) dB", systemImage: "ear")
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                if let codec = state.codec { Text(codec.title) }
                if state.dseeExtreme == true { Text("DSEE Extreme") }
            }
            .font(.caption.weight(.heavy))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(shade.opacity(0.3), in: RoundedRectangle(cornerRadius: 14))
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

/// The headphones gently bobbing over their shadow.
private struct FloatingHeadphones: View {
    let color: Color
    @AppStorage(HeaderPhoto.key) private var photoPath = ""
    @State private var up = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 6) {
            Group {
                if let photo = NSImage(contentsOfFile: photoPath) {
                    Image(nsImage: photo)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .frame(maxWidth: 220, maxHeight: 130)
                } else {
                    HeadphonesDrawing(color: color)
                        .frame(width: 120, height: 100)
                }
            }
            .offset(y: up ? -5 : 3)
            Ellipse()
                .fill(.black.opacity(up ? 0.15 : 0.3))
                .frame(width: up ? 50 : 62, height: 7)
                .blur(radius: 3)
        }
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true)) { up = true }
        }
    }
}

/// Over-ear headphones seen from the front, drawn in the headphones' color.
/// An original drawing: Sony's product photos can't be shipped in this app.
private struct HeadphonesDrawing: View {
    let color: Color

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let shine = Gradient(colors: [.white.opacity(0.45), .white.opacity(0)])
            let outline = GraphicsContext.Shading.color(.gray.opacity(0.6)) // keeps dark colors visible on a dark card

            // Headband
            var band = Path()
            band.move(to: CGPoint(x: w * 0.2, y: h * 0.45))
            band.addCurve(to: CGPoint(x: w * 0.8, y: h * 0.45),
                          control1: CGPoint(x: w * 0.18, y: -h * 0.08),
                          control2: CGPoint(x: w * 0.82, y: -h * 0.08))
            let bandShape = band.strokedPath(StrokeStyle(lineWidth: w * 0.065, lineCap: .round))
            ctx.fill(bandShape, with: .color(color))
            ctx.fill(bandShape, with: .linearGradient(shine, startPoint: CGPoint(x: w / 2, y: 0), endPoint: CGPoint(x: w / 2, y: h * 0.5)))
            ctx.stroke(bandShape, with: outline, lineWidth: 0.5)

            for x in [w * 0.2, w * 0.8] {
                // Metal slider
                let slider = Path(roundedRect: CGRect(x: x - w * 0.015, y: h * 0.44, width: w * 0.03, height: h * 0.2), cornerRadius: 1.5)
                ctx.fill(slider, with: .color(Color(white: 0.78)))

                // Ear cup with the cushion on the inner side
                let cup = CGRect(x: x - w * 0.135, y: h * 0.58, width: w * 0.27, height: h * 0.42)
                let cupShape = Path(roundedRect: cup, cornerRadius: w * 0.13, style: .continuous)
                ctx.fill(cupShape, with: .color(color))
                ctx.fill(cupShape, with: .linearGradient(shine, startPoint: CGPoint(x: cup.minX, y: cup.minY),
                                                         endPoint: CGPoint(x: cup.maxX, y: cup.maxY)))
                let cushionX = x < w / 2 ? cup.maxX - w * 0.06 : cup.minX + w * 0.01
                let cushion = CGRect(x: cushionX, y: cup.minY + h * 0.05, width: w * 0.05, height: cup.height - h * 0.1)
                ctx.fill(Path(roundedRect: cushion, cornerRadius: w * 0.025), with: .color(.black.opacity(0.3)))
                ctx.stroke(cupShape, with: outline, lineWidth: 0.5)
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

                HStack {
                    if !current.preset.isCustomizable {
                        Text("Moving a slider switches to Custom.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Reset to Flat") { controller.setEqualizerBands(current.flattened) }
                        .controlSize(.small)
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
        case .pink: return .pink
        case .yellow: return .yellow
        case .green: return .green
        case .gray: return .gray
        case .gold: return Color(red: 0.83, green: 0.69, blue: 0.40)
        case .cream: return Color(red: 0.95, green: 0.91, blue: 0.80)
        case .orange: return .orange
        case .brown: return .brown
        case .violet: return .purple
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
#endif
