# iMutter

Hold **Fn + Space** in any Mac app and talk. iMutter types as you speak, and fixes it when you change your mind. Everything runs on your Mac.

> "Let's meet Tuesday, wait, I meant Thursday." → Let's meet Thursday.

This is an early version. Expect rough edges.

## What you need

- A Mac with Apple silicon and macOS 26 or newer
- About 6 GB of disk space for the models, and about 4 GB of memory while you talk (16 GB Macs or bigger are best; 8 GB may feel slow)

## Build it

You need Xcode 26 or newer and [Homebrew](https://brew.sh).

```bash
brew install llama.cpp
./build.sh
```

Move `iMutter.app` to Applications and open it. The setup guide walks through the two permissions (Microphone and Accessibility) and downloads the models.

## Using it

| Do this | To |
| --- | --- |
| Hold Fn + Space | Talk. Let go to finish. |
| Tap Fn + Space twice | Keep listening. Tap once to stop. |
| Fn + Shift + Space | Type exactly what you say |
| Esc | Cancel and take back what was typed |

Things you can say: "scratch that", "change Tuesday to Thursday", "fire emoji", "new line", "first… second… third…". Select text first and say how to change it. "Send it" can press Return for you, if you turn it on.

## Privacy

What you say never leaves your Mac. The internet is only used to download models and when you press **Check for updates**. Mistakes you report are saved to a text file on your Mac, and nothing is sent.

## Plugins

A plugin is a folder in `~/Library/Application Support/iMutter/Plugins` with a `plugin.json` and a script. The script reads the finished text and prints what to type instead.

```json
{ "name": "Shout", "about": "Makes everything uppercase.", "when": "\\bshout\\b", "run": "shout.sh" }
```

`when` is optional. Plugins are off until you turn them on in Settings.

## Tests

```bash
iMutter.app/Contents/MacOS/iMutter --check text tests/text.tsv
iMutter.app/Contents/MacOS/iMutter --check flow tests/audio/*.wav
```

## License

iMutter's code is [MIT](LICENSE). The models are downloaded separately and have their own licenses: [Parakeet](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v2) by NVIDIA and [Gemma](https://huggingface.co/google/gemma-4-E4B-it-qat-q4_0-gguf) by Google. iMutter also uses [FluidAudio](https://github.com/FluidInference/FluidAudio) and [llama.cpp](https://github.com/ggml-org/llama.cpp).
