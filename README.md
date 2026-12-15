# OpenDictation

A native macOS 14+ menu bar app for talking to Codex and dictating into other apps. SwiftUI and AppKit provide the interface. AVCaptureSession captures microphone audio only during recording. Apple Speech transcribes on device and AVSpeechSynthesizer reads replies aloud. No third-party Swift dependencies or bundled model.

## Download for Mac

**[Download OpenDictation.dmg](https://github.com/PankajKumar1947/open-dictation/releases/latest/download/OpenDictation.dmg)** · [Release notes and checksums](https://github.com/PankajKumar1947/open-dictation/releases/latest)

For macOS 14+ on Apple silicon or Intel. Open the disk image, drag OpenDictation to Applications, and launch it from there. Allow Microphone and Speech Recognition when prompted. Automatic paste also needs Accessibility. Only the optional AI chat requires the Codex CLI.

The disk image contains an ad hoc signed app without Apple notarization. macOS may block it on first launch. Review [Apple’s guidance](https://support.apple.com/en-us/102445) and verify the release checksum before deciding to open it.

## Build from source

With recent Apple Command Line Tools installed, run these commands in the project directory.

```sh
./build.sh
open OpenDictation.app
```

The build is ad hoc signed for local use. Unchanged builds retain the existing binary. Rebuilding changed source can invalidate prior macOS grants. Set CODE_SIGN_IDENTITY to your Apple signing identity for signed builds. FORCE_REBUILD=1 forces a rebuild. Open the app from its waveform menu bar icon after closing the window. Quit with ⌘Q.

## Lower memory startup

On macOS 15 or later, enable **Start in the menu bar** in Voice settings or the waveform menu. On the next launch, Option + Space works without opening the main window. Use **Open OpenDictation** in the waveform menu for AI chat, drafts and settings. Turn off the preference to show the window at launch again. macOS 14 retains normal window startup.

The recorder and speech synthesizer are created on demand. The floating transcript is released after dictation. The draft, previous-app target and chat history remain available while the app is open. Opening the main window or using speech can increase memory use as macOS loads frameworks and caches.

## Talk to an agent

- **AI chat** uses your signed-in Codex CLI. Click the mic or press ⌘R, speak, then stop to send. Escape cancels a recording. Type and press Return as an alternative. Click the stop button during a reply to interrupt it. New chat clears the conversation.
- **Dictation** opens by default. Focus the chat box, switch to OpenDictation and check the destination shown above the microphone instructions. Click the microphone to start and again to paste the new transcript. Turn off Paste into previous app to keep a local note.
- **In T3 Code, Claude, ChatGPT or another editor**, focus a text field and hold Option + Space. Release to replace the clipboard with the transcript and paste it into the original app. It never presses Return. Without Accessibility permission, paste with ⌘V. If the frontmost app changes during shortcut dictation or the original accessible field loses focus, the transcript is only copied. Some apps hide field identity from Accessibility, so keep the cursor in the same box. Another global shortcut may conflict.
- Recordings end after 55 seconds. Automatic stops also paste completed dictation. AI chat leaves automatically stopped prompts in the draft.

## Setup and privacy

Start with the in-app microphone to grant Microphone and Speech Recognition in System Settings → Privacy & Security. Enable Accessibility for OpenDictation there if you want automatic paste. The app prefers the built-in microphone to avoid Bluetooth startup delays. Choose a different microphone in Voice settings. Language availability depends on the on-device speech assets installed on your Mac. Try English (US) or enable Dictation in Keyboard settings if recognition is unavailable.

AI chat needs internet access and a recent Codex CLI in ~/.local/bin, /opt/homebrew/bin or /usr/local/bin. Run `codex login` if needed. Each message and up to six recent exchanges go to Codex in an ephemeral read-only session with an empty temporary working directory. This chat is separate from your coding project. Use the global shortcut for an existing project agent. Codex account usage and data policies apply.

The app keeps chat history in memory and stores language and speech preferences in UserDefaults. It saves no recordings. Codex input and output use temporary files removed during normal operation. Clipboard contents may be visible to other apps or clipboard managers.

## Local checks

```sh
Tests/run.sh
```

These checks cover draft isolation, overlay release, spoken-reply cancellation, the Codex process interface and a local paste field. They require a macOS desktop session and use a local stand-in for Codex. They do not record audio or contact an agent.


## Troubleshooting automatic paste

If text reaches the clipboard but the app still shows “Enable automatic paste” after you granted access, the Accessibility entry may belong to an older local build. Quit OpenDictation, remove only OpenDictation from System Settings → Privacy & Security → Accessibility using the minus button, then reopen the app and click Enable automatic paste. Approve the new entry. Switching the old entry off and on may leave the old signature in place.

For a local test run `swift Tests/PasteField.swift`, focus its blank field and dictate with Option + Space. The test prints a confirmation when text appears. It does not log the text or submit anything.

## Package a release

Run `scripts/package.sh` on macOS to build a Universal app and create `.build/OpenDictation.dmg` and its SHA-256 file. Upload both to a GitHub release marked latest. Keep the disk image filename stable for the download links. This script uses ad hoc signing and does not notarize the app.

## Project website

The static landing page lives in [docs](docs/index.html). It uses relative assets and requires no build step. To publish it on GitHub Pages, select **Settings → Pages → Deploy from a branch**, choose **main** and **/docs**, and save. The interactive demo uses sample text and does not request microphone access.
