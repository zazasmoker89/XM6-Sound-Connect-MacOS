using XM6Connect;
using Xunit;

public class ProtocolTests
{
    static byte[] B(params byte[] b) => b;

    [Fact]
    public void EncodesInitRequest() =>
        Assert.Equal(B(0x3e, 0x0c, 0x00, 0, 0, 0, 2, 0x00, 0x00, 0x0e, 0x3c),
                     new Frame(MessageType.Command1, 0, B(0x00, 0x00)).Encode());

    [Fact]
    public void RoundTripsEscapedBytesAcrossChunks()
    {
        var bytes = new Frame(MessageType.Command1, 1, B(0x3c, 0x3d, 0x3e, 0x01)).Encode();
        var parser = new FrameParser();
        Assert.Empty(parser.Feed(bytes.Take(4)));
        var frame = Assert.Single(parser.Feed(bytes.Skip(4)));
        Assert.Equal(B(0x3c, 0x3d, 0x3e, 0x01), frame.Payload);
    }

    [Fact]
    public void RejectsBadChecksum()
    {
        var bytes = new Frame(MessageType.Command1, 0, B(0x01)).Encode();
        bytes[^2] ^= 0xff;
        Assert.Empty(new FrameParser().Feed(bytes));
    }

    [Fact]
    public void AmbientCommandsFollowDeviceLayout()
    {
        var a = new AmbientSound(NoiseMode.Ambient, true, 15);
        Assert.Equal(B(0x68, 0x15, 0x01, 0x01, 0x01, 0x01, 0x0f), Protocol.SetAmbient(2, a).Payload);
        Assert.Equal(B(0x68, 0x17, 0x01, 0x01, 0x01, 0x02, 0x01, 0x0f),
                     Protocol.SetAmbient(2, a with { Inquiry = 0x17, Length = 8 }).Payload);
        Assert.Equal(B(0x68, 0x02, 0x11, 0x00, 0x00, 0x01, 0x01, 0x0f), Protocol.SetAmbient(1, a).Payload);
    }

    [Fact]
    public void EqualizerBands()
    {
        var ten = new Equalizer(0xa2, true, 0, new[] { -6, -3, 0, 1, 2, 3, 4, 5, 6, 9 });
        Assert.Equal(B(0x58, 0x00, 0xa2, 0x0a, 0, 3, 6, 7, 8, 9, 10, 11, 12, 12), Protocol.SetBands(2, ten).Payload);
        var five = new Equalizer(0xa0, false, 5, new[] { -10, -2, 0, 3, 10 });
        Assert.Equal(B(0x58, 0x00, 0xa0, 0x06, 15, 0, 8, 10, 13, 20), Protocol.SetBands(2, five).Payload);
        Assert.Equal(B(0x58, 0x01, 0xff, 0x06, 15, 0, 8, 10, 13, 20), Protocol.SetBands(1, five).Payload);
    }

    [Fact]
    public void DecodesV2Replies()
    {
        var s = new HeadphoneState();
        Assert.True(Protocol.Apply(s, MessageType.Command1, B(0x01, 0x00, 0x03, 0, 0, 0, 0, 0)));
        Assert.Equal(2, s.ProtocolVersion);
        Protocol.Apply(s, MessageType.Command1, B(0x25, 0x00, 0x46, 0x01));
        Assert.Equal(70, s.BatteryLevel);
        Assert.True(s.BatteryCharging);
        Protocol.Apply(s, MessageType.Command1, B(0x13, 0x02, 0x10));
        Assert.Equal("LDAC", s.Codec);
        Protocol.Apply(s, MessageType.Command1, B(0x67, 0x17, 0x01, 0x01, 0x01, 0x02, 0x01, 0x05));
        Assert.Equal(new AmbientSound(NoiseMode.Ambient, true, 5) { Inquiry = 0x17, Length = 8 }, s.Ambient);
        Protocol.Apply(s, MessageType.Command1, B(0x57, 0x00, 0x30, 0x0a, 12, 10, 8, 6, 6, 6, 5, 4, 6, 0));
        Assert.Equal(new[] { 6, 4, 2, 0, 0, 0, -1, -2, 0, -6 }, s.Equalizer!.Bands);
        Assert.True(s.Equalizer.TenBand);
    }

    [Fact]
    public void PresetOnlyReplyStillShowsEqualizer()
    {
        var s = new HeadphoneState { ProtocolVersion = 2 };
        Protocol.Apply(s, MessageType.Command1, B(0x57, 0x00, 0x30, 0x00));
        Assert.Equal(0x30, s.Equalizer!.Preset);
        Assert.Equal(10, s.Equalizer.Bands.Length);
    }

    [Fact]
    public void DecodesV1Replies()
    {
        var s = new HeadphoneState { ProtocolVersion = 1 };
        Protocol.Apply(s, MessageType.Command1, B(0x13, 0x00, 0x32, 0x00));
        Assert.Equal(50, s.BatteryLevel);
        Assert.Null(s.Codec);
        Protocol.Apply(s, MessageType.Command1, B(0x67, 0x02, 0x01, 0x02, 0x02, 0x01, 0x00, 0x00));
        Assert.Equal(NoiseMode.NoiseCancelling, s.Ambient!.Mode);
        Protocol.Apply(s, MessageType.Command1, B(0x57, 0x01, 0x10, 0x06, 10, 12, 10, 10, 10, 8));
        Assert.Equal(new[] { 2, 0, 0, 0, -2 }, s.Equalizer!.Bands);
        Assert.False(s.Equalizer.TenBand);
    }

    [Fact]
    public void SessionHandshakeAndAcks()
    {
        var sent = new List<byte[]>();
        var session = new Session(sent.Add);
        session.Start();
        Assert.Single(sent);

        session.Receive(new Frame(MessageType.Ack, 1, Array.Empty<byte>()).Encode());
        session.Receive(new Frame(MessageType.Command1, 0, B(0x01, 0x00, 0x03, 0, 0, 0, 0, 0)).Encode());
        Assert.Equal(new Frame(MessageType.Ack, 1, Array.Empty<byte>()).Encode(), sent[1]);
        Assert.Equal(new Frame(MessageType.Command1, 1, B(0x04, 0x02)).Encode(), sent[2]);
        Assert.Equal(3, sent.Count); // the next command waits for an ACK
    }

    [Fact]
    public void SliderDragsCollapse()
    {
        var sent = new List<byte[]>();
        var session = new Session(sent.Add);
        session.Start(); // in flight
        for (int level = 1; level <= 10; level++)
            session.SetAmbient(new AmbientSound(NoiseMode.Ambient, false, level));
        session.Receive(new Frame(MessageType.Ack, 1, Array.Empty<byte>()).Encode());
        Assert.Equal(2, sent.Count);
        Assert.Equal(10, sent[1][^3]); // level, before checksum and end marker
        session.Receive(new Frame(MessageType.Ack, 0, Array.Empty<byte>()).Encode());
        Assert.True(session.IsIdle);
    }
}
