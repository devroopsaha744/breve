<p align="center"><img src="docs/icon.png" width="112" alt=""></p>

<h1 align="center">Breve</h1>

<p align="center">Hold a key, talk, let go. Your words land wherever you were typing.</p>

<p align="center">
  <a href="https://github.com/devroopsaha744/breve/releases/latest/download/Breve.dmg"><b>Download for Mac</b></a> ·
  <a href="https://devroopsaha744.github.io/breve/">Website</a>
</p>

Breve is an open-source dictation app for macOS, an alternative to Wispr Flow that runs small open speech models on
your own Mac. No account, no subscription, and your audio never leaves the computer.

A *breve* (˘) is the mark that makes a sound short.

## Install

You need a Mac with Apple silicon and macOS 15 or later.

1. [Download Breve.dmg](https://github.com/devroopsaha744/breve/releases/latest/download/Breve.dmg) and drag Breve to Applications.
2. Open it. Breve isn't notarized by Apple, so macOS blocks it the first time. Go to
   **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.
3. Allow the microphone and Accessibility, then download a speech model.

Updating? macOS ties the Accessibility permission to the exact build. If shortcuts stop working after an update, remove
Breve from **Privacy & Security → Accessibility** and add it again.

## Use

| Shortcut | Default | What it does |
|---|---|---|
| Push to talk | Right ⌥ | Hold while you speak, let go to paste |
| Hands-free | ⌥ ⇧ Space | Press to start, press again to paste |
| Discard | Esc | Throws away the current dictation |

Change the first two in **Settings → Keys**: click one and press what you want. Single modifier keys (Right ⌘, fn),
combinations (⌃ ⌥ D) and function keys all work. If you pick fn, set *Press 🌐 key to* to *Do Nothing* in the macOS
Keyboard settings.

Breve can also swap words the model gets wrong ("cube control" → `kubectl`), turn "new paragraph" into a real one, and
keep your recent dictations.

## Models

| | Download | Languages | Good for |
|---|---|---|---|
| **Bark 3.0 Clean** (default) | 430 MB | English | Dictation. Trained to leave out ums, repeats and false starts |
| **Parakeet Redux** | 220 MB | 25 European | The smallest download |
| **Parakeet Ultra** | 630 MB | 25 European | The best accuracy |

They run through Core ML using [FluidAudio](https://github.com/FluidInference/FluidAudio). There is no second language
model rewriting your text, which keeps Breve light, but also means it won't restyle or summarize what you say.

## Privacy

Breve uses the network only to download models from Hugging Face. Recordings stay in memory and are dropped after
transcription. Settings and history are in `~/Library/Application Support/Breve`; you can turn history off.

To insert text, Breve puts it on the clipboard, presses ⌘V, then restores what was there.

## Build

```bash
git clone https://github.com/devroopsaha744/breve && cd breve
scripts/build-app.sh      # dist/Breve.app and dist/Breve.dmg
scripts/test.sh
```

Xcode 26 or its Command Line Tools are enough. You can also transcribe a file from the terminal:

```bash
/Applications/Breve.app/Contents/MacOS/Breve --transcribe talk.m4a light
```

The last word picks the model: `clean`, `light` or `world`.

## License

[MIT](LICENSE). Models and libraries have their own licenses, listed in [THIRD_PARTY.md](THIRD_PARTY.md).
Breve isn't affiliated with Wispr.
