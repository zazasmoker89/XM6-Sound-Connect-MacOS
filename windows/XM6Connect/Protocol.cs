// Sony headphones control protocol (v1: WH-1000XM3/XM4, v2: WH-1000XM5/XM6, WF-1000XM4/XM5, LinkBuds).
// Port of Sources/SonyProtocol (the macOS app); see the README for the wire format.
namespace XM6Connect;

public enum MessageType : byte { Ack = 0x01, Command1 = 0x0c, Command2 = 0x0e }

public sealed record Frame(MessageType Type, byte Sequence, byte[] Payload)
{
    public const byte Start = 0x3e, End = 0x3c, Escape = 0x3d;

    public byte[] Encode()
    {
        var body = new List<byte> { (byte)Type, Sequence };
        int n = Payload.Length;
        body.AddRange(new[] { (byte)(n >> 24), (byte)(n >> 16), (byte)(n >> 8), (byte)n });
        body.AddRange(Payload);
        body.Add(Checksum(body));
        var output = new List<byte> { Start };
        foreach (var b in body)
        {
            if (b is Start or End or Escape) { output.Add(Escape); output.Add((byte)(b & 0xef)); }
            else output.Add(b);
        }
        output.Add(End);
        return output.ToArray();
    }

    static byte Checksum(IEnumerable<byte> bytes) => (byte)bytes.Sum(b => b);

    /// Decodes the escaped bytes between the start and end markers; null if invalid.
    public static Frame? Decode(IReadOnlyList<byte> escaped)
    {
        var body = new List<byte>(escaped.Count);
        for (int i = 0; i < escaped.Count; i++)
        {
            if (escaped[i] == Escape)
            {
                if (++i >= escaped.Count) return null;
                body.Add((byte)(escaped[i] | 0x10));
            }
            else body.Add(escaped[i]);
        }
        if (body.Count < 7) return null;
        int length = (body[2] << 24) | (body[3] << 16) | (body[4] << 8) | body[5];
        if (body.Count != 7 + length) return null;
        if (Checksum(body.Take(body.Count - 1)) != body[^1]) return null;
        if (!Enum.IsDefined(typeof(MessageType), body[0])) return null;
        return new Frame((MessageType)body[0], body[1], body.GetRange(6, length).ToArray());
    }
}

/// Splits a byte stream into frames; handles split and concatenated chunks.
public sealed class FrameParser
{
    readonly List<byte> buffer = new();
    bool inFrame;

    public List<Frame> Feed(IEnumerable<byte> bytes)
    {
        var frames = new List<Frame>();
        foreach (var b in bytes)
        {
            if (b == Frame.Start) { buffer.Clear(); inFrame = true; }
            else if (b == Frame.End && inFrame)
            {
                inFrame = false;
                if (Frame.Decode(buffer) is { } f) frames.Add(f);
            }
            else if (inFrame) buffer.Add(b);
        }
        return frames;
    }
}

public sealed record Command(MessageType Type, byte[] Payload)
{
    public Command(params byte[] payload) : this(MessageType.Command1, payload) { }
    public override string ToString() => $"{Type} {Convert.ToHexString(Payload)}";
}

public enum NoiseMode { NoiseCancelling, Ambient, Off }

public sealed record AmbientSound(NoiseMode Mode, bool FocusOnVoice, int Level)
{
    // Layout learned from the device's reply, sent back unchanged.
    public byte Inquiry { get; init; } = 0x15;
    public int Length { get; init; } = 7;
    public byte AutoAmbient { get; init; }
    public byte AutoSensitivity { get; init; }
}

public sealed record Equalizer(byte Preset, bool TenBand, int ClearBass, int[] Bands)
{
    public int Range => TenBand ? 6 : 10;
    public string[] BandLabels => TenBand
        ? new[] { "31", "63", "125", "250", "500", "1k", "2k", "4k", "8k", "16k" }
        : new[] { "400", "1k", "2.5k", "6.3k", "16k" };
    public bool IsCustomizable => Preset is >= 0xa0 and <= 0xa5;

    public byte[] Presets => TenBand
        ? new byte[] { 0x30, 0x31, 0x32, 0x33, 0xa0, 0xa1, 0xa2, 0xa3, 0xa4, 0xa5 }
        : new byte[] { 0x00, 0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0xa0, 0xa1, 0xa2 };

    public static string PresetName(byte p) => p switch
    {
        0x00 => "Off", 0x10 => "Bright", 0x11 => "Excited", 0x12 => "Mellow", 0x13 => "Relaxed",
        0x14 => "Vocal", 0x15 => "Treble Boost", 0x16 => "Bass Boost", 0x17 => "Speech",
        0x30 => "Heavy", 0x31 => "Clear", 0x32 => "Hard", 0x33 => "Soft", 0xa0 => "Custom",
        >= 0xa1 and <= 0xa5 => $"User {p - 0xa0}",
        _ => $"Preset 0x{p:x2}",
    };
}

public sealed class HeadphoneState
{
    public int? ProtocolVersion;
    public string? Firmware;
    public int? BatteryLevel;
    public bool BatteryCharging;
    public string? Codec;
    public AmbientSound? Ambient;
    public Equalizer? Equalizer;
}

/// Commands and reply decoding for both protocol versions.
public static class Protocol
{
    public static readonly Command Initialize = new(0x00, 0x00);

    public static Command[] RefreshCommands(int version) => version == 1
        ? new Command[] { new(0x04, 0x02), new(0x10, 0x00), new(0x18, 0x00), new(0x66, 0x02), new(0x56, 0x01) }
        : new Command[] { new(0x04, 0x02), new(0x22, 0x00), new(0x12, 0x02),
                          // The model answers the ambient layout it has.
                          new(0x66, 0x15), new(0x66, 0x17), new(0x66, 0x19), new(0x56, 0x00) };

    public static Command Battery(int version) => version == 1 ? new(0x10, 0x00) : new(0x22, 0x00);

    public static Command SetAmbient(int version, AmbientSound a)
    {
        byte level = (byte)Math.Clamp(a.Level, 1, 20);
        if (version == 1)
        {
            bool nc = a.Mode == NoiseMode.NoiseCancelling;
            return new(0x68, 0x02, (byte)(a.Mode == NoiseMode.Off ? 0x00 : 0x11), 0x00, (byte)(nc ? 1 : 0), 0x01,
                       (byte)(a.FocusOnVoice ? 1 : 0), nc ? (byte)0 : level);
        }
        var p = new List<byte> { 0x68, a.Inquiry, 0x01, (byte)(a.Mode == NoiseMode.Off ? 0 : 1), (byte)(a.Mode == NoiseMode.Ambient ? 1 : 0) };
        if (a.Inquiry != 0x19 && a.Length >= 8) p.Add(0x02);
        p.Add((byte)(a.FocusOnVoice ? 1 : 0));
        p.Add(level);
        if (a.Inquiry == 0x19) { p.Add(a.AutoAmbient); p.Add(a.AutoSensitivity); }
        return new(p.ToArray());
    }

    public static Command GetEqualizer(int version) => new(0x56, (byte)(version == 1 ? 0x01 : 0x00));

    public static Command SetPreset(int version, byte preset) => new(0x58, (byte)(version == 1 ? 0x01 : 0x00), preset, 0x00);

    public static Command SetBands(int version, Equalizer eq)
    {
        int offset = eq.Range;
        byte V(int x) => (byte)(Math.Clamp(x, -offset, offset) + offset);
        if (version == 1)
            return new(new byte[] { 0x58, 0x01, 0xff, 0x06, V(eq.ClearBass) }.Concat(eq.Bands.Take(5).Select(V)).ToArray());
        var values = eq.TenBand ? eq.Bands.Select(V) : new[] { V(eq.ClearBass) }.Concat(eq.Bands.Select(V));
        var list = values.ToList();
        return new(new byte[] { 0x58, 0x00, eq.Preset, (byte)list.Count }.Concat(list).ToArray());
    }

    static string CodecName(byte c) => c switch
    {
        0x01 => "SBC", 0x02 => "AAC", 0x10 => "LDAC", 0x20 => "aptX", 0x21 => "aptX HD", 0x30 => "LC3", _ => "",
    };

    /// Applies a device message to the state. Returns false if it wasn't understood.
    public static bool Apply(HeadphoneState s, MessageType type, byte[] p)
    {
        if (p.Length < 2 || type != MessageType.Command1) return false;
        bool v1 = s.ProtocolVersion == 1;
        switch (p[0])
        {
            case 0x01:
                s.ProtocolVersion = p.Length >= 8 ? 2 : 1;
                return true;
            case 0x05 when p.Length >= 3 && p[1] == 0x02:
                s.Firmware = System.Text.Encoding.UTF8.GetString(p, 3, Math.Min(p[2], p.Length - 3));
                return true;
            case 0x11 or 0x13 when v1 && p.Length >= 4:
            case 0x23 or 0x25 when !v1 && p.Length >= 4 && p[1] == 0x00:
                s.BatteryLevel = p[2];
                s.BatteryCharging = p[3] == 0x01;
                return true;
            case 0x19 or 0x1b when v1 && p.Length >= 3:
            case 0x13 or 0x15 when !v1 && p.Length >= 3 && p[1] == 0x02:
                s.Codec = CodecName(p[2]);
                return true;
            case 0x67 or 0x69:
                return DecodeAmbient(s, p, v1);
            case 0x57 or 0x59:
                return DecodeEqualizer(s, p, v1);
            default:
                return false;
        }
    }

    static bool DecodeAmbient(HeadphoneState s, byte[] p, bool v1)
    {
        if (v1)
        {
            // [code, 0x02, on, dual, mode(0 = ambient), 0x01, voice, level]
            if (p.Length < 8 || p[1] != 0x02) return false;
            var mode = p[2] == 0 ? NoiseMode.Off : p[4] == 0 ? NoiseMode.Ambient : NoiseMode.NoiseCancelling;
            s.Ambient = new AmbientSound(mode, p[6] == 1, Math.Clamp((int)p[7], 1, 20)) { Inquiry = 0x02, Length = p.Length };
            return true;
        }
        // 0x19: [code, 19, committed, on, ambient, voice, level, auto, sensitivity]
        // 7 bytes: [code, inq, committed, on, ambient, voice, level]; 8 bytes: [.., ambient, ncMode, voice, level]
        if (p.Length < 7 || p[1] is not (0x15 or 0x17 or 0x19)) return false;
        bool auto = p[1] == 0x19 && p.Length >= 9;
        int focus = !auto && p.Length >= 8 ? 6 : 5;
        if (p[focus + 1] > 20) return false;
        var m = p[3] == 0 ? NoiseMode.Off : p[4] == 1 ? NoiseMode.Ambient : NoiseMode.NoiseCancelling;
        s.Ambient = new AmbientSound(m, p[focus] == 1, Math.Max(1, (int)p[focus + 1]))
        {
            Inquiry = p[1], Length = p.Length,
            AutoAmbient = auto ? p[7] : (byte)0, AutoSensitivity = auto ? p[8] : (byte)0,
        };
        return true;
    }

    static bool DecodeEqualizer(HeadphoneState s, byte[] p, bool v1)
    {
        // [code, type, preset, count, values...]
        if (p.Length < 3 || !(v1 ? p[1] == 0x01 : p[1] is 0x00 or 0x02 or 0x04)) return false;
        byte preset = v1 && p[2] == 0xff ? (byte)0xa0 : p[2];
        int count = p.Length >= 4 ? p[3] : 0;
        if (p.Length >= 4 + count && count is 6 or 10)
        {
            var values = p.Skip(4).Take(count).Select(b => (int)b).ToArray();
            s.Equalizer = count == 10
                ? new Equalizer(preset, true, 0, values.Select(x => x - 6).ToArray())
                : new Equalizer(preset, false, values[0] - 10, values.Skip(1).Select(x => x - 10).ToArray());
        }
        else if (s.Equalizer != null) s.Equalizer = s.Equalizer with { Preset = preset };
        else
        {
            // Preset without band values: still show the EQ.
            // shortcut: guesses the layout from the preset; replace if a model proves it wrong.
            bool ten = !v1 && preset is (>= 0x30 and <= 0x33) or (>= 0xa1 and <= 0xa5);
            s.Equalizer = new Equalizer(preset, ten, 0, new int[ten ? 10 : 5]);
        }
        return true;
    }
}

/// One command in flight at a time; every device message is ACKed.
public sealed class Session
{
    readonly Action<byte[]> send;
    readonly FrameParser parser = new();
    readonly Queue<Command> queue = new();
    (Command Command, DateTime SentAt, int Attempts)? inFlight;
    byte sequence;

    public HeadphoneState State { get; } = new();
    public event Action? Updated;
    public Action<string>? Log;

    public Session(Action<byte[]> send) => this.send = send;

    int Version => State.ProtocolVersion ?? 2;

    public void Start() => Enqueue(Protocol.Initialize);
    public void Refresh() { foreach (var c in Protocol.RefreshCommands(Version)) Enqueue(c); }
    public void RefreshBattery() { if (State.ProtocolVersion != null) Enqueue(Protocol.Battery(Version)); }

    public void SetAmbient(AmbientSound value)
    {
        State.Ambient = value;
        Enqueue(Protocol.SetAmbient(Version, value));
    }

    public void SetPreset(byte preset)
    {
        if (State.Equalizer != null) State.Equalizer = State.Equalizer with { Preset = preset };
        Enqueue(Protocol.SetPreset(Version, preset));
        Enqueue(Protocol.GetEqualizer(Version)); // each preset has its own band values
    }

    /// Built-in presets can't be edited: edits go to Custom, as Sony's app does.
    public void SetBands(Equalizer eq)
    {
        if (!eq.IsCustomizable) eq = eq with { Preset = 0xa0 };
        State.Equalizer = eq;
        Enqueue(Protocol.SetBands(Version, eq));
    }

    public void Enqueue(Command command)
    {
        // Collapse repeated writes of the same setting (slider drags) into the latest one.
        if (queue.Count > 0 && command.Payload[0] is 0x68 or 0x58 &&
            queue.Last() is var last && last.Payload[0] == command.Payload[0])
        {
            var items = queue.ToArray();
            queue.Clear();
            foreach (var c in items.Take(items.Length - 1)) queue.Enqueue(c);
        }
        queue.Enqueue(command);
        Pump();
    }

    public void Receive(IEnumerable<byte> bytes)
    {
        foreach (var frame in parser.Feed(bytes))
        {
            if (frame.Type == MessageType.Ack)
            {
                if (frame.Sequence == sequence) continue; // duplicate
                sequence = frame.Sequence;
                inFlight = null;
                Pump();
                continue;
            }
            Log?.Invoke($"← {frame.Type} {Convert.ToHexString(frame.Payload)}");
            send(new Frame(MessageType.Ack, (byte)(frame.Sequence == 0 ? 1 : 0), Array.Empty<byte>()).Encode());
            bool wasInit = State.ProtocolVersion == null;
            if (!Protocol.Apply(State, frame.Type, frame.Payload)) continue;
            if (wasInit && State.ProtocolVersion != null) Refresh();
            Updated?.Invoke();
        }
    }

    /// Resends a command that wasn't ACKed in time; call a few times a second.
    public void Tick(DateTime now)
    {
        if (inFlight is not { } f || (now - f.SentAt).TotalSeconds < 1) return;
        if (f.Attempts >= 3) { Log?.Invoke($"No ACK for {f.Command}"); inFlight = null; Pump(); return; }
        Transmit(f.Command, f.Attempts + 1);
    }

    public bool IsIdle => inFlight == null && queue.Count == 0;

    void Pump()
    {
        if (inFlight == null && queue.Count > 0) Transmit(queue.Dequeue(), 1);
    }

    void Transmit(Command c, int attempts)
    {
        inFlight = (c, DateTime.Now, attempts);
        Log?.Invoke($"→ {c}");
        send(new Frame(c.Type, sequence, c.Payload).Encode());
    }
}
