# XM6 Connect for macOS

An unofficial menu bar app for controlling **Sony WH-1000XM6** headphones from a Mac, because Sony's Sound Connect app only exists for iOS and Android.

> Not affiliated with or endorsed by Sony. Sony, WH-1000XM6 and Sound Connect are trademarks of Sony Group Corporation.

## Features

From the menu bar:

- Battery level (also shown next to the menu bar icon) and the audio codec in use
- Noise Cancelling / Ambient Sound / Off
- Ambient sound level (1–20) and Focus on Voice
- Equalizer: the XM6's 10-band EQ (31 Hz–16 kHz, ±6) and its presets (Heavy, Clear, Hard, Soft, Custom, User 1–5). Older models get Clear Bass plus 5 bands.

In Settings (⌘,):

- Speak-to-Chat on/off, sensitivity and timeout
- Pause when the headphones are taken off
- Voice guidance on/off
- Automatic power off
- Turn the headphones off
- Firmware version and a protocol log, useful for debugging

The app connects on its own whenever the headphones connect to the Mac. Changes you make with the buttons on the headphones show up live. Other Sony headphones that use the same protocol (WH-1000XM5, WF-1000XM5, LinkBuds…) may also work.

## Requirements

- macOS 13 Ventura or later
- Xcode 15+ or the Xcode Command Line Tools (Swift 5.9+) to build
- The headphones paired with the Mac in **System Settings › Bluetooth**

## Build and run

```bash
./scripts/build-app.sh
```

```bash
open "build/XM6 Connect.app"
```

The first time it runs, macOS asks for permission to use Bluetooth. Allow it. Then click the headphones icon in the menu bar.

The build is signed ad hoc, so if you copy it to another Mac, Gatekeeper will block it. Right-click the app, choose **Open**, and confirm.

Every push also builds the app on GitHub Actions. The zipped app is attached to each run under **Artifacts**.

To work on it in Xcode, open `Package.swift`.

## How it works

Sony headphones expose a proprietary control service over Bluetooth Classic (RFCOMM). The WH-1000XM5 and XM6 use the service UUID `956C7B26-D49A-4BA8-B03F-B17D393CB6E2`. Each message is framed like this:

```
3E | type | seq | length (4 bytes, big endian) | payload | checksum | 3C
```

- `type` is `0x01` for an ACK, `0x0C` for the main command channel and `0x0E` for the secondary one.
- `checksum` is the 8-bit sum of every byte from `type` to the end of the payload.
- `0x3C`, `0x3D` and `0x3E` inside a frame are escaped as `0x3D` followed by the byte with bit 4 cleared.
- Every message must be ACKed. Only one command can be outstanding at a time, and the sequence number flips between 0 and 1 with each ACK.

The code is split into two parts:

| Path | What it is |
| --- | --- |
| `Sources/SonyProtocol` | Platform-independent protocol code: framing, commands, response decoding and the ACK/sequence state machine. Covered by `swift test`. |
| `Sources/XM6Connect` | The macOS app: IOBluetooth RFCOMM transport, `HeadphoneController`, and the SwiftUI menu bar and settings UI. |

The protocol knowledge comes from community reverse-engineering, especially the Sony headphones support in [Gadgetbridge](https://codeberg.org/Freeyourgadget/Gadgetbridge) and the XM6 notes in [mos9527/SonyHeadphonesClient](https://github.com/mos9527/SonyHeadphonesClient). This is an independent Swift implementation.

## Status and known gaps

This is an early version. It hasn't been tested against real WH-1000XM6 hardware yet.

The commands are the ones documented for the WH-1000XM5, which uses the same "v2" protocol. Some XM6 features may use different codes:

- **Noise control:** the app asks for both known noise-control formats and uses whichever one the headphones answer.
- **Not yet supported:** Adaptive NC / auto NC, multipoint, DSEE Extreme, listening-mode presets, touch control customization and spatial sound.

If something doesn't work, open **Settings › Log**, copy the log, and open an issue with it. The raw bytes are usually enough to fix the command.

## License

MIT. See [LICENSE](LICENSE).
