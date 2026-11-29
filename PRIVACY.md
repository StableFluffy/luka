# Privacy Policy — Luka

*Last updated: November 29, 2026*

Luka is a local client for real-time captions and translation on macOS, iPhone, and iPad. Luka does not operate a backend server and does not collect, sell, or share your personal data.

## Microphone Audio & Third-Party Processing

When you tap **Start Listening**, Luka captures audio from your device microphone (and system audio on macOS) and streams it directly over an encrypted connection (WSS/HTTPS) to **Soniox** using your own Soniox API key.

- Audio is transmitted directly from your device to Soniox for real-time speech recognition and translation.
- Luka does not record or store raw audio files.
- Soniox processes audio according to your Soniox account settings and Soniox’s own privacy policy.

## On-Device Storage

- **API Key**: Stored locally in the iOS Keychain (or AES-GCM encrypted locally on macOS). Sent only to Soniox API endpoints to authenticate your requests.
- **Transcripts & Preferences**: Saved locally as JSON and app preferences inside Luka’s container on your device. You can edit or delete any session at any time, or remove all data by uninstalling the app.

## No Tracking or Analytics

Luka contains no ads, no analytics frameworks, and no third-party tracking SDKs.

## Diagnostic Logs

Luka keeps a small rolling technical log (`audio.log`) on your device recording audio session lifecycle events (such as interruptions, route changes, and connection status) to help diagnose capture issues. This log never contains audio or transcript text and is never uploaded automatically — it is shared only if you explicitly choose **Share Diagnostic Logs** in Settings.

## Contact

For privacy questions or support, please open an issue at [github.com/StableFluffy/luka](https://github.com/StableFluffy/luka/issues).
