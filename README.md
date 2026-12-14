<p align="center">
  <img src="docs/assets/icon.png" width="128" alt="Luka">
</p>

<h1 align="center">Luka</h1>

<p align="center">
  <strong>Live captions for everything your Mac hears.</strong><br>
  Transcribes and translates calls, videos and meetings as they happen, and tells you who is talking.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-15%2B-black?style=flat-square" alt="macOS 15+">
  <img src="https://img.shields.io/badge/Swift-6.2-F05138?style=flat-square" alt="Swift 6.2">
  <img src="https://img.shields.io/badge/speech-Soniox%20stt--rt--v6-FF6A3D?style=flat-square" alt="Soniox">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue?style=flat-square" alt="MIT"></a>
</p>

<p align="center">
  <b>English</b> | <a href="docs/README.ko.md">한국어</a> | <a href="docs/README.zh.md">中文</a> | <a href="docs/README.ja.md">日本語</a>
</p>

<p align="center">
  <img src="docs/assets/hero.png" width="820" alt="Luka transcript window and captions">
</p>

---

## Install

Paste this into Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/StableFluffy/luka/main/install.sh | sh
```

It installs the latest release into Applications (or updates it there), checks that the app is signed and notarized, and opens it. The same command updates Luka later. Prefer a disk image? Download `Luka-<version>.dmg` from [Releases](../../releases) and drag **Luka** into **Applications**.

Then:

1. Paste a [Soniox API key](https://console.soniox.com) into the first window.
2. Press <kbd>⌃</kbd><kbd>⌥</kbd><kbd>N</kbd> and allow **System Audio Recording** when asked.

Requires macOS 15 or newer; Liquid Glass on macOS 26 and later. Soniox bills per audio hour ([pricing](https://soniox.com/pricing)).

## Captions

<p align="center">
  <img src="docs/assets/captions.png" width="720" alt="Caption strip">
</p>

A glass strip that floats over any app, full-screen video included, and never takes focus.
It appears when Luka starts listening and fades out when you finish; <kbd>⌃</kbd><kbd>⌥</kbd><kbd>C</kbd> hides it anytime.

| Do | Result |
| --- | --- |
| Drag the top or bottom edge | Add or remove lines (1–6) |
| Drag a side | Resize width |
| Drop near screen center | Snaps to center |
| Hover | Controls for language, source, size and lock |
| Click a speaker name | Rename them, everywhere, live |
| Lock <kbd>⌃</kbd><kbd>⌥</kbd><kbd>L</kbd> | Click-through; hover shows **Unlock** |

## Sessions

Every transcription is a session in the sidebar, saved as you go.
Click the title to rename it. Finish with <kbd>⌘</kbd><kbd>.</kbd>, then **Continue** later, edit lines, or copy everything with <kbd>⇧</kbd><kbd>⌘</kbd><kbd>C</kbd>.

Speakers split by mistake? Open a name and choose **Same person as…**.

## Shortcuts

Work from any app:

| Keys | Action |
| --- | --- |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>N</kbd> | New transcription |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>R</kbd> | Start / pause |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>C</kbd> | Show / hide captions |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>T</kbd> | Show / hide transcript |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>L</kbd> | Lock / unlock captions |

Inside Luka: <kbd>⌘</kbd><kbd>E</kbd> names whoever is speaking, <kbd>⌘</kbd><kbd>1</kbd> / <kbd>⌘</kbd><kbd>2</kbd> toggle windows, <kbd>⌘</kbd><kbd>+</kbd> <kbd>⌘</kbd><kbd>−</kbd> text size, <kbd>⌘</kbd><kbd>↑</kbd> <kbd>⌘</kbd><kbd>↓</kbd> caption lines.

## Modes

| Mode | For |
| --- | --- |
| Translate | Any spoken language → one language |
| Two-way | Conversations: each side translated to the other |
| Transcribe | Write it down, no translation |

Listen to Mac audio, the microphone, or both. The interface speaks English, 한국어, 中文 and 日本語.

## Privacy

Audio goes straight from your Mac, iPhone, or iPad to Soniox over an encrypted connection (WSS/HTTPS) using your own API key; there is no Luka server and no tracking or analytics.
On macOS, the API key is AES-GCM encrypted in `~/Library/Application Support/Luka/`; on iPhone and iPad, it is stored in the device Keychain. Sessions stay on your device as JSON files and can be deleted at any time. See [PRIVACY.md](PRIVACY.md) for the full privacy policy.

## Build from source

```sh
./scripts/build-app.sh --install   # ~/Applications/Luka.app
./scripts/build-app.sh --dmg       # build/Luka-<version>.dmg
./scripts/build-app.sh --release   # signed + notarized DMG and zip (Developer ID)
swift test                         # replays recorded Soniox streams
```

Builds with Xcode 26 / Swift 6.2 and runs on macOS 15+. Debug flags: `--feed file.pcm` streams a 16 kHz mono file instead of live audio.

## License

MIT
