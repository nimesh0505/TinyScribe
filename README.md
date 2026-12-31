<p align="center">
  <img src="docs/icon.png" width="88" alt="">
</p>
<h1 align="center">TinyScribe</h1>
<p align="center">
  English dictation for Apple silicon Macs, powered by <a href="https://github.com/dkaraush/tinyasr">TinyASR</a>.<br>
  Hold <kbd>Fn</kbd> to speak. Release to insert text in a compatible app.
</p>

<p align="center">
  <img src="docs/screenshots/hud.png" width="460" alt="A live text preview above TinyScribe’s waveform, timer, cancel and finish controls">
</p>

TinyScribe lives in the macOS menu bar. It transcribes speech on your Mac without an account, an API key or a network connection after installation. The app bundle measured **43 MiB** on an M4 Mac, including the recognition models.

<p align="center">
  <img src="docs/screenshots/ready.png" width="550" alt="The Dictate tab showing the Fn shortcut, insertion status and two example dictations">
  <br><sub>App screenshots use sample text.</sub>
</p>

## Dictate

| What you want to do | How to do it |
| --- | --- |
| Type into another app | Click a text field, hold **Fn / Globe**, wait for the waveform, speak and release. |
| Dictate hands-free | Tap **Fn** once to start. Tap again or click the checkmark to finish. |
| Discard a recording | Press **Esc** or click **×** on the recording bar. |
| Take a note inside TinyScribe | Click **Dictate a note**. The result appears in **Recents**. |
| Recover a missed paste | Choose **Copy Last Dictation** from the waveform menu, then press **⌘V**. |

Each dictation stops after **five minutes**. The live preview can change when the final pass finishes. Review names, numbers and other important details before sending.

### Customize the text

- **Dictionary** gives the recognizer spelling hints and replaces matching phrases. For example, save `tiny scribe` as `TinyScribe`. Replacements ignore case and match whole words.
- **Remove fillers** strips standalone fillers such as “um”, “uh” and “erm”.
- **Spoken line breaks** turns “new line” and “new paragraph” into breaks. Turn it off to keep those phrases as words.
- **Settings** also lets you change the shortcut, hide the live preview, disable auto-paste or open TinyScribe at login.

<p align="center">
  <img src="docs/screenshots/dictionary.png" width="47%" alt="Dictionary with examples for TinyScribe, GitHub and SwiftUI">
  <img src="docs/screenshots/settings.png" width="47%" alt="Settings for the shortcut, auto-paste, live preview, fillers, line breaks and login">
</p>

## Build and install

The build targets **macOS 14 or later on Apple silicon**. It requires Xcode Command Line Tools, a current Rust toolchain with Cargo and an internet connection for the first build. Install the tools with `xcode-select --install` and [rustup](https://rustup.rs/) if needed.

```sh
git clone https://github.com/nimesh0505/TinyScribe.git
cd TinyScribe
./build.sh
```

The build produces a locally signed `.build/TinyScribe.app`. For a first install, copy the bundle to your Applications folder and launch that copy.

```sh
mkdir -p "$HOME/Applications"
ditto .build/TinyScribe.app "$HOME/Applications/TinyScribe.app"
open "$HOME/Applications/TinyScribe.app"
```

To update, quit the running copy first. Replace it with the newly built bundle. macOS may ask for permissions again because each build is ad-hoc signed. If TinyScribe asks for Accessibility even though its switch is on, use **+** in the Accessibility list and select the installed app again. Check for **Ready to type** in TinyScribe.

### First launch

1. Click **Allow microphone** and accept the macOS prompt. TinyScribe uses the default input from **System Settings → Sound → Input**.
2. For Fn in other apps and automatic insertion, click **Allow Accessibility**. Enable TinyScribe in **System Settings → Privacy & Security → Accessibility**. If it is missing, click **+**, press **⌘⇧G** and enter `~/Applications/TinyScribe.app`.
3. Try dictating in TextEdit. For manual paste without Accessibility, choose a different shortcut in **Settings**, turn off **Auto-paste** and use **⌘V**.

If Fn opens Apple Dictation, emoji or the input menu, set **System Settings → Keyboard → Press 🌐 key to → Do Nothing**. If another dictation app uses Fn, quit it or choose a different shortcut. Closing TinyScribe’s window keeps the menu bar shortcut active.

<details>
<summary>Show the permission setup screen</summary>

<img src="docs/screenshots/setup.png" width="550" alt="TinyScribe first launch with Allow microphone and Allow Accessibility buttons">

</details>

## Which model does it use?

TinyScribe uses [TinyASR’s INT4 Zipformer](https://github.com/dkaraush/tinyasr/tree/c2e03f26442ab2e4b9e14c3919a85eede2f86d84) through its Rust C API. The **`en-ru-uk.tzf`** model contains English, Russian and Ukrainian. TinyScribe passes **`en`** to both recognition paths and offers English dictation only.

| Component | What it does |
| --- | --- |
| [`en-ru-uk.tzf.gz`](https://github.com/dkaraush/tinyasr/blob/c2e03f26442ab2e4b9e14c3919a85eede2f86d84/models/en-ru-uk.tzf.gz) · 31.9 MiB compressed | Produces a streaming preview and a separate full-context transcript with punctuation and capitalization. |
| `silero_vad.onnx` | Detects speech in the microphone audio. |
| `tinypar.tpar` | Adds paragraph boundaries to longer transcripts. |

[The build script](Scripts/prepare.sh) fetches the pinned source and model files, checks their Git blob IDs against [the manifest](Scripts/upstream.lock) and builds the native library. The app bundles the decompressed models. TinyASR and its recognition and paragraph models are licensed under [Apache 2.0](https://github.com/dkaraush/tinyasr/blob/c2e03f26442ab2e4b9e14c3919a85eede2f86d84/LICENSE). Silero VAD uses the [MIT license](Scripts/Silero-LICENSE.txt). The app includes both notices.

## Privacy and insertion

- Audio is processed in memory. TinyScribe does not save recordings or send them to a server. The model loads on demand and is released after a minute of inactivity.
- **Recents** holds up to five transcripts in memory. **Clear** or quit to remove them. Settings and dictionary entries persist in macOS preferences.
- TinyScribe checks the focused field and can inspect the preceding character for spacing. It avoids automatic insertion when it detects a protected field or a change of target.
- For automatic insertion, TinyScribe uses the macOS clipboard and sends **⌘V** to the focused editor. It restores the previous clipboard after about 1.5 seconds if nothing else has changed it. Protected or oversized clipboard items can prevent pasting. If no app requests the text, TinyScribe shows a message. A clipboard manager can also read the text, so a read cannot guarantee the editor accepted it.
- Manual paste mode leaves text on the clipboard. Clipboard managers and Universal Clipboard can retain or sync copied text independently of TinyScribe.

## Tests

```sh
Scripts/test.sh
Scripts/preview.sh
```

The tests use macOS synthetic speech to exercise audio conversion, silence handling, live previews and final recognition. They also cover text formatting, simulated shortcut events, and paste handling in a native text view using a separate test clipboard. An optional [recorded English sample](https://github.com/ggml-org/whisper.cpp/blob/master/samples/jfk.wav) runs when saved as `.build/test/english-speech.wav`. The preview script renders the SwiftUI views with sample data in `.build/`.

The automated checks do not exercise a physical microphone, the global Fn key in another app or insertion into third-party editors. Those checks require a Mac with the corresponding permissions enabled.
