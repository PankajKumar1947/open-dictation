<h1 align="center">OpenDictation</h1>

<p align="center">
  Dictate into any text field on your Mac.<br>
  <strong>Hold <kbd>⌥ Option</kbd> + <kbd>Space</kbd> to talk. Release to paste.</strong>
</p>

<p align="center">
  <a href="https://github.com/PankajKumar1947/open-dictation/releases/latest/download/OpenDictation.dmg"><strong>Download for Mac ↓</strong></a>
  &nbsp; · &nbsp; macOS 14+ &nbsp; · &nbsp; Apple silicon &amp; Intel
</p>

<p align="center">
  <img src="assets/dictation.png" width="360" alt="Floating dictation preview reading Add tests for expired tokens.">
</p>

## Highlights

- **Offline dictation** — TinyASR models download on demand, then transcribe on your Mac with no recording time limit. No API key, account or saved recordings.
- **Automatic paste** — Preview your words in a floating panel. Release to paste into the focused field without pressing Send.
- **Menu bar mode** — Dictate with the window closed. On macOS 15+, you can start directly in the menu bar.

## Get started

1. Open the [DMG](https://github.com/PankajKumar1947/open-dictation/releases/latest/download/OpenDictation.dmg) and drag **OpenDictation** into **Applications**.
2. Launch the app, click the mic and allow **Microphone**.
3. In Voice settings, download your language model once (about 33 MB). After that, dictation works offline.
4. Enable **Accessibility** for automatic paste, or paste manually with <kbd>⌘ V</kbd>.

> **First launch** — The app is ad hoc signed and has no Apple notarization. macOS may block it. [Apple’s guidance](https://support.apple.com/en-us/102445) · [Release notes and checksum](https://github.com/PankajKumar1947/open-dictation/releases/latest)

## Versions

| Version | Speech engine | Permissions | Recording limit | Languages |
| --- | --- | --- | --- | --- |
| **3.0** (latest) | TinyASR models downloaded on demand | Microphone; Accessibility optional for automatic paste | None | English, Spanish, Italian, Portuguese, Hindi, Marathi, Urdu |
| [2.0](https://github.com/PankajKumar1947/open-dictation/releases/tag/v2.0.0) | TinyASR bundled offline (~67 MB DMG) | Microphone; Accessibility optional | None | English, Spanish, Italian, Portuguese, Hindi, Marathi, Urdu |
| [1.0](https://github.com/PankajKumar1947/open-dictation/releases/tag/v1.0.0) | Apple Speech on-device | Microphone and Speech Recognition; Accessibility optional | 55 seconds | Languages installed in macOS |

Version 3.0 keeps the app download small (~2.7 MB) by downloading TinyASR models on first use and storing them in Application Support. Version 2.0 remains available with all models bundled for a fully offline install, and Version 1.0 remains available with Apple Speech.

<details>
<summary><strong>Shortcuts and privacy</strong></summary>

| Action | Shortcut |
| --- | --- |
| Dictate into the focused field | Hold ⌥ Space |
| Start or stop recording in the app | ⌘ R |
| Cancel in-app recording | Esc |

TinyASR has no recording time limit and includes English, Spanish, Italian, Portuguese, Hindi, Marathi and Urdu models. Choose a microphone and language in Voice settings, and download the model once for that language. After download, dictation works without a network connection. Turn off **Paste into previous app** to keep a local note.

Dictation replaces the system clipboard. Clipboard managers and Universal Clipboard may retain or share the text. Keep the intended field focused.

</details>

<details>
<summary><strong>Troubleshooting</strong></summary>

- **No transcription?** Check Microphone in System Settings → Privacy & Security, choose an available microphone and make sure the language model is downloaded in Voice settings.
- **Model download failed?** Check your internet connection and try again. Models are downloaded from HuggingFace and verified with SHA-256.
- **Copied but didn’t paste?** Press ⌘V. If you rebuilt the app, quit it, remove its old Accessibility entry, reopen it and grant access again.

</details>

<details>
<summary><strong>Build, test and package</strong></summary>

OpenDictation uses SwiftUI, AppKit, AVFoundation and the [tinyasr](https://github.com/dkaraush/tinyasr) static library (Apache-2.0). No third-party Swift packages are required. Building needs recent Apple Command Line Tools and a [Rust toolchain](https://rustup.rs); `scripts/tinyasr.sh` builds the native library into `.build/vendor/tinyasr`. The app downloads TinyASR models on demand at runtime.

Run from the project directory.

```sh
./build.sh
open OpenDictation.app
```

- `Tests/run.sh` runs local desktop checks.
- `swift Tests/PasteField.swift` opens a blank field for manual dictation testing.
- `scripts/package.sh` creates a Universal DMG and SHA-256 file in `.build/`. Upload both to the latest GitHub release.
- Set `CODE_SIGN_IDENTITY` for local signing or `FORCE_REBUILD=1` to rebuild unchanged source. Packaging uses ad hoc signing.
- Publish [the landing page](docs/index.html) with GitHub Pages using the `main` branch and `/docs` folder.

</details>
