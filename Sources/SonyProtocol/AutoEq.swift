/// Equalizer settings that bring a model close to AutoEq's target sound.
///
/// Fitted to the measured error curves in https://github.com/jaakkopasanen/AutoEq (MIT): Kuulokenurkka's
/// for the WH-1000XM6, oratory1990's for the others. Large boosts are held back to avoid distortion.
public enum AutoEq {
    // shortcut: Sony doesn't publish its filters. This assumes 1 dB per step, one-octave (10 band) or
    // 1.3-octave (5 band) peaks and a 100 Hz shelf for Clear Bass; refit once someone measures them.
    private static let curves: [(model: String, layout: EqualizerLayout, clearBass: Int, bands: [Int])] = [
        ("WH-1000XM6", .tenBand, 0, [-5, -3, -3, -2, -1, 3, -2, -1, 4, -6]),
        ("WH-1000XM5", .fiveBandClearBass, -1, [1, 5, 5, 2, 4]),
        ("WH-1000XM4", .fiveBandClearBass, -1, [2, 3, 7, 3, 2]),
        ("WH-1000XM3", .fiveBandClearBass, -2, [0, 5, 6, 5, 2]),
        ("WF-1000XM5", .fiveBandClearBass, 2, [1, 2, 1, 3, 2]),
        ("WF-1000XM4", .fiveBandClearBass, 0, [-3, 2, 1, 8, 5]),
        ("WF-1000XM3", .fiveBandClearBass, 4, [0, 2, 2, 3, -2]),
    ]

    /// `current` with the bands for `model`, or nil when there is no measurement for it.
    public static func correction(for model: String, current: Equalizer) -> Equalizer? {
        guard let curve = curves.first(where: { model.contains($0.model) && $0.layout == current.layout }) else { return nil }
        return Equalizer(preset: current.preset, layout: curve.layout, clearBass: curve.clearBass, bands: curve.bands)
    }
}
