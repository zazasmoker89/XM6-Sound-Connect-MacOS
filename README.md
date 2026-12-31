# XM6 Connect for macOS

An unofficial menu bar app for controlling **Sony WH-1000XM6** (and other Sony 1000X / LinkBuds) headphones from a Mac, because Sony's Sound Connect app only exists for iOS and Android.

> Not affiliated with or endorsed by Sony. Sony, WH-1000XM6 and Sound Connect are trademarks of Sony Group Corporation.

## Supported headphones

Built for the WH-1000XM6, but it speaks both versions of Sony's protocol, so other models work too:

- **Protocol v2:** WH-1000XM6, WH-1000XM5, WF-1000XM5, WF-1000XM4, LinkBuds and similar. The app asks the headphones which functions they support and only shows those.
- **Protocol v1:** WH-1000XM4, WH-1000XM3, WF-1000XM3. Basic settings: noise control, EQ, Speak-to-Chat, pause when taken off, auto power off, touch panel, DSEE and voice guidance.

Only the WH-1000XM6 has been tried on real hardware. Reports from other models are welcome.

## Features

From the menu bar:

- The headphones' color, battery level and audio codec, plus the live sound level at your ears (dB) on models that measure it
- Noise Cancelling / Ambient Sound / Off, ambient level (1–20), Focus on Voice, and Auto Ambient Sound
- Listening mode: Standard, Background Music (with room size) and Cinema
- Equalizer: the XM6's 10-band EQ (31 Hz–16 kHz, ±6) and its presets (Heavy, Clear, Hard, Soft, Custom, User 1–2). Older models get Clear Bass plus 5 bands.
- **Auto** button in the equalizer: brings the WH-1000XM3–XM6 and WF-1000XM3–XM5 close to the Harman target, a sound most listeners prefer, using measurements from [AutoEq](https://github.com/jaakkopasanen/AutoEq). It replaces the bands of your custom preset. Sony doesn't publish how its equalizer filters work, so the result is an approximation.
- Choose which device plays when the headphones are connected to two (for example your phone and Mac)
- Now playing, play/pause/next/previous and headphone volume

In Settings (⌘,):

- Open at login
- ⌃⌥⌘N in any app switches between Noise Cancelling and Ambient Sound (off by default)
- Keep using the Mac's microphone, so calls don't lower the headphones' sound quality (off by default)
- DSEE Extreme and Bluetooth connection priority (sound quality or stable connection)
- NC/AMB button function, touch panel on/off, capture voice during calls
- Multipoint on/off, the list of paired phones and computers (connect, disconnect, choose which one plays) and pairing a new device
- Speak-to-Chat on/off, sensitivity and timeout
- Pause when taken off, voice guidance and its volume, automatic power off, turn off
- Firmware version and a protocol log, useful for debugging

When the headphones connect, the Mac says the time of day and date through them ("Good morning. Today is …"). You can turn this off in Settings.

The app connects on its own whenever the headphones connect to the Mac. Its menu bar icon is hidden while they aren't connected; open the app again to show it, for example to reach Settings or Quit. Changes you make with the buttons on the headphones show up live.

The headphones accept one controlling app at a time. When Sound Connect on your phone connects, this app lets go; choose **Control from This Mac** to take control back.

### What Sound Connect has and this app doesn't

- Firmware updates (Sony sends them through its own servers and app)
- Adaptive Sound Control based on your location and activity (needs the phone's GPS and motion data)
- 360 Reality Audio setup and ear photo analysis
- Find Your Equalizer, Quick Access (Spotify Tap/Endel), choosing the voice assistant
- The safe listening history (only the current sound pressure is shown)

## Requirements

- macOS 13 Ventura or later
- Xcode 15+ or the Xcode Command Line Tools (Swift 5.9+) to build
- The headphones paired with the Mac in **System Settings › Bluetooth**

## Download

Get `XM6Connect.zip` from the [latest release](https://github.com/zazasmoker89/XM6-Sound-Connect-MacOS/releases/latest), unzip it and move **XM6 Connect** to Applications. The app is signed ad hoc, so the first time, right-click it, choose **Open** and confirm.

To publish a new release, raise `CFBundleShortVersionString` in `Resources/Info.plist` and push; GitHub Actions builds the app and creates the release.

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

The protocol knowledge comes from community reverse-engineering, especially the Sony headphones support in [Gadgetbridge](https://codeberg.org/Freeyourgadget/Gadgetbridge) and the XM6 notes in [mos9527/SonyHeadphonesClient](https://github.com/mos9527/SonyHeadphonesClient). This is an independent Swift implementation. Older models use protocol v1 (service UUID `96CC203E-5068-46AD-B32D-E316F5E069BA`), which has the same framing but different command codes.

## Status and known gaps

This is an early version. The basics work on a real WH-1000XM6. The equalizer, listening modes, playback controls, multipoint list, the Auto equalizer, the spoken greeting, the shortcut and the microphone setting are newer and not yet confirmed on hardware.

If something doesn't work, open **Settings › Log**, copy the log, and open an issue with it. The raw bytes are usually enough to fix the command.

## Credits

The Auto equalizer settings are fitted to error curves from [AutoEq](https://github.com/jaakkopasanen/AutoEq) by Jaakko Pasanen (MIT), based on measurements by Kuulokenurkka (WH-1000XM6) and oratory1990 (the other models).

## License

MIT. See [LICENSE](LICENSE).
