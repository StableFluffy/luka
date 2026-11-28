# Luka for iPhone and iPad

Live captions and translation of what the microphone hears, on iOS 18 and later: the transcript with speakers, full-screen captions, and captions over other apps in Picture in Picture.

**Phone calls:** iOS doesn't let apps hear phone or FaceTime calls. Neither the microphone (iOS stops other apps from recording during a call) nor screen broadcasting (call audio arrives silent) can. Take the call on a Mac instead (*Calls from iPhone* in FaceTime settings) and use Luka for Mac with **Mac Audio + Microphone**.

## Build and run

1. Copy `ios/Config/Local.example.xcconfig` to `ios/Config/Local.xcconfig` (ignored by git) and set your team ID and a bundle ID of your own. A free Apple account (Personal Team) works.
2. Open `ios/Luka.xcodeproj` in Xcode 26 or later, pick the **Luka iOS** scheme and your iPhone, and run.
   With a free account, trust the developer once on the iPhone (Settings › General › VPN & Device Management); the app then runs for 7 days before it needs reinstalling.

Command-line build check, without signing:

```sh
cd ios
xcodebuild -project Luka.xcodeproj -scheme "Luka iOS" -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

Debug builds take launch arguments for checking screens in the simulator (see `App/Debug/DebugLaunch.swift`):

```sh
# Plays recorded Soniox responses into the live session, no microphone or key needed.
xcrun simctl launch booted <bundle id> --replay "$PWD/Tests/LukaCoreTests/Fixtures/two_way.jsonl" --screen captions
```

`--screen` opens `captions`, `languages`, `settings` or `sessions`; `--listen` starts the microphone.

## How it fits together

```
Sources/LukaCore   Transcript model and Soniox messages (shared with the Mac, unchanged)
Sources/LukaKit    Shared with the Mac app: ListeningEngine (streams, quiet standby, key region
                   lookup), SonioxClient, AudioMixer, PCMConverter, SessionStore,
                   Localizer/Strings, CaptionLayout, LanguageSettings
ios/App            The iOS app (SwiftUI): AVAudioEngine microphone, sessions, captions, PiP
```

The app keeps the Soniox key in the Keychain, and settings and sessions in its own container, as the same JSON the Mac app writes.

## Check on a device

- [ ] Listening through the microphone in the foreground and with the screen locked.
- [ ] A phone call or Siri pauses listening, and listening picks up again afterwards.
- [ ] AirPods connecting or disconnecting mid-session.
- [ ] Picture in Picture captions (Captions › PiP button) keep updating over other apps while listening.

Settings › Share Diagnostic Logs exports the capture log, which has no audio or text.

## App Store notes

- Picture in Picture starts only from a tap, as App Review requires.
- `ITSAppUsesNonExemptEncryption` is `NO`: Luka only uses HTTPS.
- Render the icon with `swift scripts/make-icon.swift --ios`.
