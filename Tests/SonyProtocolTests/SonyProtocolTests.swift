import XCTest
@testable import SonyProtocol

final class FrameTests: XCTestCase {
    func testEncodesInitRequest() {
        let frame = Frame(type: .command1, sequence: 0, payload: [0x00, 0x00])
        XCTAssertEqual(frame.encoded(), [0x3e, 0x0c, 0x00, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x0e, 0x3c])
    }

    func testEncodesAck() {
        let frame = Frame(type: .ack, sequence: 1, payload: [])
        XCTAssertEqual(frame.encoded(), [0x3e, 0x01, 0x01, 0x00, 0x00, 0x00, 0x00, 0x02, 0x3c])
    }

    func testEscapesMarkerBytes() {
        let frame = Frame(type: .command1, sequence: 0, payload: [0x3c, 0x3d, 0x3e])
        let encoded = frame.encoded()
        // checksum = 0x0c + 0x03 + 0x3c + 0x3d + 0x3e = 0xc6
        XCTAssertEqual(encoded, [0x3e, 0x0c, 0x00, 0x00, 0x00, 0x00, 0x03,
                                 0x3d, 0x2c, 0x3d, 0x2d, 0x3d, 0x2e, 0xc6, 0x3c])
    }

    func testRoundTrip() throws {
        for payload: [UInt8] in [[], [0x01], [0x3c, 0x00, 0x3e, 0x3d, 0xff], (0...255).map { UInt8($0) }] {
            for seq: UInt8 in [0, 1] {
                let frame = Frame(type: .command2, sequence: seq, payload: payload)
                let encoded = frame.encoded()
                XCTAssertEqual(encoded.first, Frame.start)
                XCTAssertEqual(encoded.last, Frame.end)
                // No unescaped markers inside.
                XCTAssertFalse(encoded.dropFirst().dropLast().contains(Frame.start))
                XCTAssertFalse(encoded.dropFirst().dropLast().contains(Frame.end))
                let decoded = try Frame.decode(body: Array(encoded.dropFirst().dropLast()))
                XCTAssertEqual(decoded, frame)
            }
        }
    }

    func testRejectsBadChecksum() {
        var body = Array(Frame(type: .command1, sequence: 0, payload: [0x22, 0x00]).encoded().dropFirst().dropLast())
        body[body.count - 1] &+= 1
        XCTAssertThrowsError(try Frame.decode(body: body))
    }

    func testParserHandlesSplitAndConcatenatedChunks() {
        let a = Frame(type: .command1, sequence: 1, payload: [0x23, 0x00, 0x50, 0x00])
        let b = Frame(type: .ack, sequence: 0, payload: [])
        let stream = [0xaa, 0xbb] + a.encoded() + b.encoded() // leading garbage

        var parser = FrameParser()
        var frames: [Frame] = []
        for chunk in stride(from: 0, to: stream.count, by: 3).map({ Array(stream[$0..<min($0 + 3, stream.count)]) }) {
            frames += parser.feed(chunk).compactMap { try? $0.get() }
        }
        XCTAssertEqual(frames, [a, b])
    }
}

final class CommandTests: XCTestCase {
    func testAmbientSoundBasic() {
        let cmd = Command.setAmbientSound(AmbientSoundControl(mode: .ambientSound, focusOnVoice: true, level: 15), inquiry: 0x15)
        XCTAssertEqual(cmd.payload, [0x68, 0x15, 0x01, 0x01, 0x01, 0x01, 0x0f])
    }

    func testNoiseCancellingExtended() {
        let cmd = Command.setAmbientSound(AmbientSoundControl(mode: .noiseCancelling, focusOnVoice: false, level: 20), inquiry: 0x17, length: 8)
        XCTAssertEqual(cmd.payload, [0x68, 0x17, 0x01, 0x01, 0x00, 0x02, 0x00, 0x14])
    }

    func testAmbientOff() {
        let cmd = Command.setAmbientSound(AmbientSoundControl(mode: .off, focusOnVoice: false, level: 10), inquiry: 0x15)
        XCTAssertEqual(cmd.payload, [0x68, 0x15, 0x01, 0x00, 0x00, 0x00, 0x0a])
    }

    func testEqualizerFiveBand() {
        let eq = Equalizer(preset: .custom, layout: .fiveBandClearBass, clearBass: 5, bands: [-10, -2, 0, 3, 10])
        XCTAssertEqual(Command.setEqualizerBands(eq).payload, [0x58, 0x00, 0xa0, 0x06, 15, 0, 8, 10, 13, 20])
    }

    func testEqualizerFiveBandClamp() {
        let eq = Equalizer(preset: .custom, layout: .fiveBandClearBass, clearBass: 99, bands: [-99])
        XCTAssertEqual(Command.setEqualizerBands(eq).payload, [0x58, 0x00, 0xa0, 0x06, 20, 0, 10, 10, 10, 10])
    }

    func testEqualizerTenBand() {
        let eq = Equalizer(preset: .user2, layout: .tenBand, bands: [-6, -3, 0, 1, 2, 3, 4, 5, 6, 9])
        XCTAssertEqual(Command.setEqualizerBands(eq).payload,
                       [0x58, 0x00, 0xa2, 0x0a, 0, 3, 6, 7, 8, 9, 10, 11, 12, 12])
    }

    func testEqualizerPreset() {
        XCTAssertEqual(Command.setEqualizerPreset(.heavy).payload, [0x58, 0x00, 0x30, 0x00])
    }

    func testInvertedBooleans() {
        XCTAssertEqual(Command.setSpeakToChat(enabled: true).payload, [0xf8, 0x0c, 0x00, 0x01])
        XCTAssertEqual(Command.setPauseWhenTakenOff(false).payload, [0xf8, 0x01, 0x01])
        XCTAssertEqual(Command.setVoiceGuidance(true).payload, [0x48, 0x01, 0x00])
        XCTAssertEqual(Command.setVoiceGuidance(true).type, .command2)
    }
}

final class DecoderTests: XCTestCase {
    func testInitReplyV2() {
        XCTAssertEqual(Decoder.decode(type: .command1, payload: [0x01, 0x00, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00]),
                       .initialized(protocolVersion: 2))
    }

    func testBattery() {
        XCTAssertEqual(Decoder.decode(type: .command1, payload: [0x25, 0x00, 0x46, 0x01]),
                       .battery(Battery(level: 70, charging: true)))
    }

    func testFirmware() {
        XCTAssertEqual(Decoder.decode(type: .command1, payload: [0x05, 0x02, 0x05] + Array("1.2.3".utf8)),
                       .firmwareVersion("1.2.3"))
        XCTAssertEqual(Decoder.decode(type: .command1, payload: [0x05, 0x01, 0x0a] + Array("WH-1000XM6".utf8)),
                       .modelName("WH-1000XM6"))
        XCTAssertEqual(Decoder.decode(type: .command1, payload: [0x05, 0x03, 0x30, 0x05]), .modelColor(.blue))
    }

    func testCodec() {
        XCTAssertEqual(Decoder.decode(type: .command1, payload: [0x13, 0x02, 0x10]), .codec(.ldac))
    }

    func testAmbientBasic() {
        XCTAssertEqual(Decoder.decode(type: .command1, payload: [0x69, 0x15, 0x01, 0x01, 0x01, 0x00, 0x0c]),
                       .ambientSound(AmbientSoundControl(mode: .ambientSound, focusOnVoice: false, level: 12), inquiry: 0x15, length: 7))
        XCTAssertEqual(Decoder.decode(type: .command1, payload: [0x67, 0x15, 0x01, 0x01, 0x00, 0x00, 0x14]),
                       .ambientSound(AmbientSoundControl(mode: .noiseCancelling, focusOnVoice: false, level: 20), inquiry: 0x15, length: 7))
    }

    func testAmbientExtended() {
        XCTAssertEqual(Decoder.decode(type: .command1, payload: [0x67, 0x17, 0x01, 0x00, 0x00, 0x02, 0x01, 0x05]),
                       .ambientSound(AmbientSoundControl(mode: .off, focusOnVoice: true, level: 5), inquiry: 0x17, length: 8))
    }

    func testEqualizerFiveBand() {
        XCTAssertEqual(Decoder.decode(type: .command1, payload: [0x57, 0x00, 0x16, 0x06, 13, 16, 12, 10, 10, 11]),
                       .equalizer(Equalizer(preset: .bassBoost, layout: .fiveBandClearBass, clearBass: 3, bands: [6, 2, 0, 0, 1])))
    }

    func testEqualizerTenBand() {
        XCTAssertEqual(Decoder.decode(type: .command1, payload: [0x57, 0x00, 0x30, 0x0a, 12, 10, 8, 6, 6, 6, 5, 4, 6, 0]),
                       .equalizer(Equalizer(preset: .heavy, layout: .tenBand, bands: [6, 4, 2, 0, 0, 0, -1, -2, 0, -6])))
    }

    func testEqualizerUnknownPresetIsKept() {
        guard case .equalizer(let eq)? = Decoder.decode(type: .command1, payload: [0x59, 0x00, 0x77, 0x0a] + Array(repeating: 6, count: 10)) else {
            return XCTFail("expected equalizer")
        }
        XCTAssertEqual(eq.preset.rawValue, 0x77)
    }

    func testEqualizerPresetOnly() {
        XCTAssertEqual(Decoder.decode(type: .command1, payload: [0x59, 0x00, 0x31, 0x00]), .equalizerPreset(.clear))
    }

    func testSystemSettings() {
        XCTAssertEqual(Decoder.decode(type: .command1, payload: [0xf7, 0x0c, 0x00, 0x01]), .speakToChatEnabled(true))
        XCTAssertEqual(Decoder.decode(type: .command1, payload: [0xf9, 0x01, 0x01]), .pauseWhenTakenOff(false))
        XCTAssertEqual(Decoder.decode(type: .command1, payload: [0xfb, 0x0c, 0x02, 0x03]),
                       .speakToChatConfig(SpeakToChatConfig(sensitivity: .low, timeout: .off)))
        XCTAssertEqual(Decoder.decode(type: .command1, payload: [0x27, 0x05, 0x10, 0x00]), .automaticPowerOff(.whenTakenOff, inquiry: 0x05))
        XCTAssertEqual(Decoder.decode(type: .command2, payload: [0x47, 0x01, 0x01, 0x00]), .voiceGuidance(false))
    }

    func testSupportedFunctions() {
        XCTAssertEqual(Decoder.decode(type: .command1, payload: [0x07, 0x00, 0x03, 0x50, 0x01, 0x6d, 0x01, 0xe6, 0x01]),
                       .supportedFunctions(table: 1, [0x50, 0x6d, 0xe6]))
        XCTAssertEqual(Decoder.decode(type: .command2, payload: [0x07, 0x00, 0x01, 0x42, 0x01]),
                       .supportedFunctions(table: 2, [0x42]))
    }

    func testAmbientAuto() {
        XCTAssertEqual(Decoder.decode(type: .command1, payload: [0x67, 0x19, 0x01, 0x01, 0x01, 0x01, 0x0a, 0x01, 0x02]),
                       .ambientSound(AmbientSoundControl(mode: .ambientSound, focusOnVoice: true, level: 10,
                                                         autoAmbient: true, autoAmbientSensitivity: 2),
                                     inquiry: 0x19, length: 9))
    }

    func testSourceDevices() {
        let address = Array("AA:BB:CC:DD:EE:FF".utf8)
        let payload: [UInt8] = [0x37, 0x00, 0x01] + address + [0x01, 0x05] + Array("Phone".utf8) + [0x01]
        XCTAssertEqual(Decoder.decode(type: .command2, payload: payload),
                       .sourceDevices([SourceDevice(address: "AA:BB:CC:DD:EE:FF", name: "Phone", connectionID: 1)], playbackID: 1))
    }

    func testUnknownPayloadIsIgnored() {
        XCTAssertNil(Decoder.decode(type: .command1, payload: [0xee, 0x01]))
        XCTAssertNil(Decoder.decode(type: .command1, payload: []))
    }
}

final class SessionTests: XCTestCase {
    private func frames(_ bytes: [[UInt8]]) -> [Frame] {
        var parser = FrameParser()
        return bytes.flatMap { parser.feed($0).compactMap { try? $0.get() } }
    }

    func testHandshakeSendsOneCommandPerAck() {
        var sent: [[UInt8]] = []
        let session = Session { sent.append($0) }
        session.start()

        XCTAssertEqual(frames(sent), [Frame(type: .command1, sequence: 0, payload: [0x00, 0x00])])

        // Device ACKs with sequence 1 and replies with an 8-byte init response.
        session.receive(Frame(type: .ack, sequence: 1, payload: []).encoded())
        session.receive(Frame(type: .command1, sequence: 0, payload: [0x01, 0x00, 0x03, 0, 0, 0, 0, 0]).encoded())

        let all = frames(sent)
        // We ACK the device's message (1 - 0 = 1), then ask which functions it
        // supports, using the sequence number from its ACK.
        XCTAssertEqual(all[1], Frame(type: .ack, sequence: 1, payload: []))
        XCTAssertEqual(all[2], Frame(type: .command1, sequence: 1, payload: [0x06, 0x00]))
        XCTAssertEqual(all.count, 3, "next command must wait for an ACK")
        XCTAssertEqual(session.state.protocolVersion, 2)

        session.receive(Frame(type: .ack, sequence: 0, payload: []).encoded())
        XCTAssertEqual(frames(sent).last, Frame(type: .command2, sequence: 0, payload: [0x06, 0x00]))
    }

    func testNotificationsUpdateState() {
        let session = Session { _ in }
        var updates: [Update] = []
        session.onUpdate = { updates.append($0) }
        session.receive(Frame(type: .command1, sequence: 1, payload: [0x69, 0x17, 0x01, 0x01, 0x01, 0x02, 0x00, 0x08]).encoded())
        XCTAssertEqual(session.state.ambientSound, AmbientSoundControl(mode: .ambientSound, focusOnVoice: false, level: 8))
        XCTAssertEqual(updates.count, 1)
    }

    func testEqualizerPresetWithoutBandsStillShowsEqualizer() {
        let session = Session { _ in }
        session.receive(Frame(type: .command1, sequence: 0, payload: [0x57, 0x00, 0x30, 0x00]).encoded())
        XCTAssertEqual(session.state.equalizer?.preset, .heavy)
        XCTAssertEqual(session.state.equalizer?.layout, .tenBand)
    }

    func testV1Session() {
        var sent: [[UInt8]] = []
        let session = Session { sent.append($0) }
        session.start()
        session.receive(Frame(type: .ack, sequence: 1, payload: []).encoded())
        session.receive(Frame(type: .command1, sequence: 0, payload: [0x01, 0x00, 0x01, 0x00]).encoded())
        XCTAssertEqual(session.state.protocolVersion, 1)
        XCTAssertEqual(frames(sent).last?.payload, [0x04, 0x02], "v1 goes straight to the settings")

        // XM4-style NC reply: on, dual, NC, voice off, level 0
        session.receive(Frame(type: .command1, sequence: 1, payload: [0x67, 0x02, 0x01, 0x02, 0x02, 0x01, 0x00, 0x00]).encoded())
        XCTAssertEqual(session.state.ambientSound?.mode, .noiseCancelling)
        session.receive(Frame(type: .command1, sequence: 0, payload: [0x57, 0x01, 0x10, 0x06, 10, 12, 10, 10, 10, 8]).encoded())
        XCTAssertEqual(session.state.equalizer, Equalizer(preset: .bright, layout: .fiveBandClearBass, clearBass: 0, bands: [2, 0, 0, 0, -2]))
        session.receive(Frame(type: .command1, sequence: 1, payload: [0x13, 0x00, 0x32, 0x00]).encoded())
        XCTAssertEqual(session.state.battery, Battery(level: 50, charging: false))
    }

    func testV1Commands() {
        XCTAssertEqual(V1.setAmbientSound(AmbientSoundControl(mode: .ambientSound, focusOnVoice: true, level: 7)).payload,
                       [0x68, 0x02, 0x11, 0x00, 0x00, 0x01, 0x01, 0x07])
        XCTAssertEqual(V1.setAmbientSound(AmbientSoundControl(mode: .noiseCancelling, focusOnVoice: false, level: 7)).payload,
                       [0x68, 0x02, 0x11, 0x00, 0x01, 0x01, 0x00, 0x00])
        XCTAssertEqual(V1.setSpeakToChat(true).payload, [0xf8, 0x05, 0x01, 0x01], "v1 booleans are not inverted")
        let eq = Equalizer(preset: .custom, layout: .fiveBandClearBass, clearBass: 1, bands: [0, 0, 0, 0, -10])
        XCTAssertEqual(V1.setEqualizerBands(eq).payload, [0x58, 0x01, 0xff, 0x06, 11, 10, 10, 10, 10, 0])
    }

    func testRetriesWithoutAck() {
        var sent: [[UInt8]] = []
        let session = Session { sent.append($0) }
        session.start()
        let t0 = Date()
        session.tick(now: t0.addingTimeInterval(0.5))
        XCTAssertEqual(sent.count, 1)
        session.tick(now: t0.addingTimeInterval(1.5))
        XCTAssertEqual(sent.count, 2)
        XCTAssertEqual(sent[0], sent[1])
    }

    func testEditingBuiltInPresetSwitchesToCustom() {
        var sent: [[UInt8]] = []
        let session = Session { sent.append($0) }
        session.setEqualizerBands(Equalizer(preset: .heavy, layout: .tenBand, bands: Array(repeating: 1, count: 10)))
        XCTAssertEqual(session.state.equalizer?.preset, .custom)
        XCTAssertEqual(frames(sent).last?.payload.prefix(4), [0x58, 0x00, 0xa0, 0x0a])
    }

    func testQueuedSetCommandsCollapse() {
        var sent: [[UInt8]] = []
        let session = Session { sent.append($0) }
        session.enqueue(.battery) // in flight
        for level in 1...10 {
            session.setAmbientSound(AmbientSoundControl(mode: .ambientSound, focusOnVoice: false, level: level))
        }
        session.receive(Frame(type: .ack, sequence: 1, payload: []).encoded())
        let all = frames(sent)
        XCTAssertEqual(all.count, 2)
        XCTAssertEqual(all[1].payload.last, 10)
        XCTAssertTrue(session.isIdle == false)
        session.receive(Frame(type: .ack, sequence: 0, payload: []).encoded())
        XCTAssertTrue(session.isIdle)
    }

    func testAutoEqMatchesModelAndLayout() {
        for (model, layout) in [("WH-1000XM6", EqualizerLayout.tenBand), ("LE_WH-1000XM4", .fiveBandClearBass)] {
            let flat = Equalizer(preset: .user1, layout: layout, bands: Array(repeating: 0, count: layout.bandCount))
            let eq = AutoEq.correction(for: model, current: flat)
            XCTAssertEqual(eq?.preset, .user1)
            XCTAssertEqual(eq?.bands.count, layout.bandCount)
            XCTAssertTrue(eq?.bands.allSatisfy(layout.range.contains) == true)
            XCTAssertNil(AutoEq.correction(for: "LinkBuds S", current: flat))
        }
    }

    func testSpokenGreeting() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        func greeting(_ hour: Int) -> String {
            spokenGreeting(at: calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: hour))!, calendar: calendar)
        }
        XCTAssertEqual(greeting(5), "Good morning. Today is Thursday, December 31.")
        XCTAssertTrue(greeting(12).hasPrefix("Good afternoon"))
        XCTAssertTrue(greeting(18).hasPrefix("Good evening"))
        XCTAssertTrue(greeting(4).hasPrefix("Good evening"))
    }

    func testColorNamesDependOnModel() {
        XCTAssertEqual(ModelColor.pink.title(for: "WH-1000XM6"), "Sand Pink")
        XCTAssertEqual(ModelColor.brown.title(for: "WH-1000XM6"), "Sandstone")
        XCTAssertEqual(ModelColor.pink.title(for: "WH-1000XM5"), "Smoky Pink")
        XCTAssertEqual(ModelColor.blue.title(for: "WH-1000XM6"), "Midnight Blue")
        XCTAssertEqual(ModelColor.blue.title(for: "LinkBuds S"), "Blue")
        XCTAssertEqual(ModelColor.blue.title(for: "WH-CH530"), "Cobalt")
        XCTAssertEqual(ModelColor.violet.title(for: "WH-1000XM4C"), "Lavender")
    }

    func testSilenceHasNoSoundPressure() {
        XCTAssertEqual(Decoder.decode(type: .command2, payload: [0x5b, 0x00, 0xff, 0x00]), .soundPressure(nil))
        XCTAssertEqual(Decoder.decode(type: .command2, payload: [0x5b, 0x00, 0x42, 0x00]), .soundPressure(66))
    }
}
