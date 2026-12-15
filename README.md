<h1 align="center">OpenDictation</h1>

<p align="center">
  Speak a prompt. Paste it into your editor or AI chat.<br>
  <strong>Hold <kbd>⌥ Option</kbd> + <kbd>Space</kbd> to talk. Release to paste.</strong>
</p>

<p align="center">
  <a href="https://github.com/PankajKumar1947/open-dictation/releases/latest/download/OpenDictation.dmg"><strong>Download for Mac ↓</strong></a>
  &nbsp; · &nbsp; macOS 14+ &nbsp; · &nbsp; Apple silicon &amp; Intel
</p>

<p align="center">
  <img src="assets/dictation.png" width="460" alt="OpenDictation with a sample coding prompt ready to copy">
</p>

## Highlights

- **Offline dictation** — Apple Speech transcribes on your Mac. No API key, account or saved recordings.
- **Automatic paste** — Preview your words in a floating panel. Release to paste into the focused field without pressing Send.
- **Voice chat with Codex** — Ask a question and hear the reply. Requires internet and a signed-in Codex CLI.
- **Menu bar mode** — Dictate with the window closed. On macOS 15+, you can start directly in the menu bar.

## Get started

1. Open the [DMG](https://github.com/PankajKumar1947/open-dictation/releases/latest/download/OpenDictation.dmg) and drag **OpenDictation** into **Applications**.
2. Launch the app, click the mic and allow **Microphone** and **Speech Recognition**.
3. Enable **Accessibility** for automatic paste, or paste manually with <kbd>⌘ V</kbd>.

> **First launch** — The app is ad hoc signed and has no Apple notarization. macOS may block it. [Apple’s guidance](https://support.apple.com/en-us/102445) · [Release notes and checksum](https://github.com/PankajKumar1947/open-dictation/releases/latest)

<details>
<summary><strong>Shortcuts, privacy and Codex setup</strong></summary>

| Action | Shortcut |
| --- | --- |
| Dictate into the focused field | Hold ⌥ Space |
| Start or stop recording in the app | ⌘ R |
| Cancel in-app recording | Esc |

Recordings stop after 55 seconds. Choose a microphone and an installed speech language in Voice settings. Turn off **Paste into previous app** to keep a local note.

Dictation replaces the system clipboard. Clipboard managers and Universal Clipboard may retain or share the text. Keep the intended field focused.

For AI chat, install the Codex CLI and run `codex login`. Stopping the mic manually sends your prompt and up to six recent exchanges to Codex. The app keeps chat history in memory and uses temporary files for Codex input and output.

</details>

<details>
<summary><strong>Troubleshooting</strong></summary>

- **No transcription?** Check Microphone and Speech Recognition in System Settings → Privacy & Security. Enable Dictation under Keyboard and check your selected language.
- **Copied but didn’t paste?** Press ⌘V. If you rebuilt the app, quit it, remove its old Accessibility entry, reopen it and grant access again.

</details>

<details>
<summary><strong>Build, test and package</strong></summary>

OpenDictation uses SwiftUI, AppKit, AVFoundation and Apple Speech. No third-party Swift packages are required.

With recent Apple Command Line Tools installed, run from the project directory.

```sh
./build.sh
open OpenDictation.app
```

- `Tests/run.sh` runs local desktop checks with a Codex stand-in.
- `swift Tests/PasteField.swift` opens a blank field for manual dictation testing.
- `scripts/package.sh` creates a Universal DMG and SHA-256 file in `.build/`. Upload both to the latest GitHub release.
- Set `CODE_SIGN_IDENTITY` for local signing or `FORCE_REBUILD=1` to rebuild unchanged source. Packaging uses ad hoc signing.
- Publish [the landing page](docs/index.html) with GitHub Pages using the `main` branch and `/docs` folder.

</details>
