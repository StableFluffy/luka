<p align="center">
  <img src="assets/icon.png" width="128" alt="Luka">
</p>

<h1 align="center">Luka</h1>

<p align="center">
  <strong>Mac から聞こえるすべての音に、リアルタイム字幕を。</strong><br>
  通話、動画、会議を聞きながらそのまま文字起こし・翻訳し、誰が話しているかも表示します。
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-15%2B-black?style=flat-square" alt="macOS 15+">
  <img src="https://img.shields.io/badge/Swift-6.2-F05138?style=flat-square" alt="Swift 6.2">
  <img src="https://img.shields.io/badge/speech-Soniox%20stt--rt--v6-FF6A3D?style=flat-square" alt="Soniox">
  <a href="../LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue?style=flat-square" alt="MIT"></a>
</p>

<p align="center">
  <a href="../README.md">English</a> | <a href="README.ko.md">한국어</a> | <a href="README.zh.md">中文</a> | <b>日本語</b>
</p>

<p align="center">
  <img src="assets/hero.png" width="820" alt="Luka の文字起こしウィンドウと字幕">
</p>

---

## インストール

ターミナルに貼り付けて実行します。

```sh
curl -fsSL https://raw.githubusercontent.com/StableFluffy/luka/main/install.sh | sh
```

最新リリースをアプリケーションフォルダにインストール（すでにインストール済みならアップデート）し、Apple の署名と公証を確認してから起動します。今後のアップデートも同じコマンドで行えます。ディスクイメージを使いたい場合は、[Releases](../../../releases) から `Luka-<version>.dmg` をダウンロードして **Luka** を **アプリケーション** にドラッグしてください。

次に：

1. 最初のウィンドウに [Soniox API キー](https://console.soniox.com) をペーストします。
2. <kbd>⌃</kbd><kbd>⌥</kbd><kbd>N</kbd> を押し、求められたら **システムオーディオ録音** を許可します。

macOS 15 以降に対応しており、macOS 26 以降では Liquid Glass で表示されます。Soniox は音声時間に応じて課金されます（[料金](https://soniox.com/pricing)）。

## 字幕

<p align="center">
  <img src="assets/captions.png" width="720" alt="字幕ストリップ">
</p>

あらゆるアプリの上、フルスクリーン動画の上にも浮かび、フォーカスを奪わないグラス字幕です。
聞き取りを始めると表示され、終了するとフェードアウトします。<kbd>⌃</kbd><kbd>⌥</kbd><kbd>C</kbd> でいつでも表示・非表示を切り替えられます。

| 操作 | 結果 |
| --- | --- |
| 上下の端をドラッグ | 行数を変更（1〜6 行） |
| 左右の端をドラッグ | 幅を調整 |
| 画面中央付近にドロップ | 中央にスナップ |
| カーソルを合わせる | 言語・入力・文字サイズ・ロックの操作 |
| 話者名をクリック | 名前を変更し、全体に即時反映 |
| ロック <kbd>⌃</kbd><kbd>⌥</kbd><kbd>L</kbd> | クリック透過、カーソルを合わせると **ロック解除** を表示 |

## セッション

文字起こしごとにサイドバーへセッションとして自動保存されます。
タイトルをクリックするとすぐ編集できます。<kbd>⌘</kbd><kbd>.</kbd> で終了したあと、**続けて聞き取る**、行の編集、<kbd>⇧</kbd><kbd>⌘</kbd><kbd>C</kbd> で全文コピーが可能です。

同じ人が 2 人の話者に分かれてしまった場合は、話者名をクリックして **同じ話者として統合…** を選んでください。

## ショートカット

どのアプリからでも利用可能：

| キー | 操作 |
| --- | --- |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>N</kbd> | 新規文字起こし |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>R</kbd> | 開始 / 一時停止 |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>C</kbd> | 字幕を表示 / 非表示 |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>T</kbd> | 文字起こしを表示 / 非表示 |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>L</kbd> | 字幕をロック / ロック解除 |

Luka 内：<kbd>⌘</kbd><kbd>E</kbd> 現在の話者に名前を付ける、<kbd>⌘</kbd><kbd>1</kbd> / <kbd>⌘</kbd><kbd>2</kbd> ウィンドウ切り替え、<kbd>⌘</kbd><kbd>+</kbd> <kbd>⌘</kbd><kbd>−</kbd> 文字サイズ、<kbd>⌘</kbd><kbd>↑</kbd> <kbd>⌘</kbd><kbd>↓</kbd> 字幕の行数。

## モード

| モード | 用途 |
| --- | --- |
| 翻訳 | どの言語の発言も指定した 1 言語に翻訳 |
| 双方向 | 会話向け：お互いの言語に翻訳 |
| 文字起こし | 翻訳せずそのまま記録 |

Mac オーディオ、マイク、またはその両方に対応。インターフェースは English、한국어、中文、日本語 をサポートしています。

## プライバシー

音声はご自身の API キーを使い、Mac・iPhone・iPad から暗号化接続（WSS/HTTPS）で Soniox へ直接送信されます。Luka のサーバーはなく、トラッキングや分析もありません。
macOS では API キーを `~/Library/Application Support/Luka/` に AES-GCM 暗号化して保存し、iPhone・iPad ではデバイスのキーチェーンに保存します。セッションはデバイス内に JSON ファイルとして保存され、いつでも削除できます。詳しくは [PRIVACY.md](../PRIVACY.md) をご覧ください。

## ソースからビルド

```sh
./scripts/build-app.sh --install   # ~/Applications/Luka.app
./scripts/build-app.sh --dmg       # build/Luka-<version>.dmg
./scripts/build-app.sh --release   # 署名・公証済み DMG と zip（Developer ID）
swift test                         # 録音済み Soniox ストリームの再生テスト
```

Xcode 26 / Swift 6.2 でビルドし、macOS 15 以降で動作します。

## ライセンス

MIT
