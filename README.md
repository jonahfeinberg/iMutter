<p align="center"><img src="site/public/img/icon.png" width="128" alt="iMutter's icon: a glass letter i on blue"></p>

<h1 align="center">iMutter</h1>

<p align="center"><b>You mutter, it gets typed!</b><br>Free, private dictation for Mac, made by <a href="https://jonahfeinberg.com">Jonah Feinberg</a>.</p>

Hold **Fn + Space** in any Mac app and talk. iMutter types as you speak, and fixes it when you change your mind. Everything runs on your Mac.

| You say | It types |
| --- | --- |
| "Um, let's meet Tuesday, wait, I meant Thursday." | Let's meet Thursday. |
| "We need two, no, three tickets." | We need three tickets. |
| "I can't come. Scratch that. I'll be there at 8." | I'll be there at 8. |
| "That was so good, fire emoji." | That was so good 🔥 |

![iMutter's Writing style settings](site/public/img/writing-style.webp)

This is version 0.1, so expect some rough edges.

## What it does

- **Types while you talk**, then fixes "wait, I meant…" and "scratch that" on its own
- **Only fixes mistakes.** It won't swap your words for fancier ones
- **Writes like you.** Texts, emails and everything else can each have their own capitals, punctuation and short forms (142 to pick from)
- **Learns** when you correct a name or a short form by hand
- **Turns speech into emoji, lists, math, dates, money and code names**
- **Edits by voice.** Select some text and say "make this shorter"
- **Stays out of the way.** It's a small glass bubble that only shows up while it's listening or thinking

## What you need

- A Mac with Apple silicon
- macOS 27 or newer
- About 6 GB of disk space for the models
- About 4 GB of memory while you talk. 16 GB Macs or bigger are best, and 8 GB may feel slow

## Install it

1. Download **iMutter.zip** from the [latest release](https://github.com/jonahfeinberg/iMutter/releases/latest) and open it.
2. Drag `iMutter.app` into Applications and open it. Your Mac will say it can't check the app, because it hasn't been through Apple's check yet. Close that message.
3. Go to **System Settings → Privacy & Security**, scroll down to the message about iMutter, and click **Open Anyway**. Only do this for apps you trust.
4. Follow the setup guide. It asks for two permissions (Microphone and Accessibility) and downloads the models, about 6 GB.

After installing a new version, you may need to allow the two permissions again.

### Or build it yourself

You need Xcode 27 or newer and [Homebrew](https://brew.sh).

```bash
git clone https://github.com/jonahfeinberg/iMutter
cd iMutter
brew install llama.cpp
./build.sh
```

Then move `iMutter.app` to Applications and open it.

## Use it

| Do this | To |
| --- | --- |
| Hold Fn + Space | Talk. Let go to finish. |
| Tap Fn + Space twice | Keep listening. Tap once to stop. |
| Fn + Shift + Space | Type exactly what you say |
| Esc | Cancel and take back what was typed |

You can change the keys in Settings.

Things to try saying: "scratch that", "change Tuesday to Thursday", "fire emoji", "new line", "bullet eggs, bullet milk", "make important bold". "Send it" can press Return for you, if you turn it on.

## Privacy

What you say never leaves your Mac. The internet is only used to download models and when you press **Check for updates**. Mistakes you report are saved to a text file on your Mac, and nothing is sent. iMutter turns itself off in password fields.

Plugins are programs you add yourself, and they can do anything a program can, so only add ones you trust.

## How it works

1. **Parakeet** (NVIDIA) turns your voice into words, over and over as you talk.
2. **Quick rules** check whether anything needs fixing. Plain sentences skip the next step.
3. **Gemma** (Google) works out what you meant. If its answer adds words you never said, your own words are used.
4. Your **writing style** goes on last, and only the part that changed is retyped.

Fixing a sentence usually takes about 0.4 seconds on an M5 with 24 GB of memory.

| Folder | What's in it |
| --- | --- |
| `Sources/iMutter/Core` | Speech, cleanup, writing style and the checks |
| `Sources/iMutter/System` | Keys, microphone, typing into apps, sounds |
| `Sources/iMutter/UI` | The bubble, Settings and the setup guide |
| `runner` | A small fix that saves about 2.3 GB of memory |
| `sounds` | The code that makes all 20 sounds |
| `tests` | Test sentences and recordings |
| `site` | The website |

## Plugins

A plugin is a folder in `~/Library/Application Support/iMutter/Plugins` with a `plugin.json` and a script. The script reads the finished text and prints what to type instead.

```json
{ "name": "Shout", "about": "Makes everything uppercase.", "when": "\\bshout\\b", "run": "shout.sh" }
```

`when` is optional. Plugins are off until you turn them on in Settings.

## Tests

```bash
tests/run.sh tests/*.tsv tests/big/*.tsv
iMutter.app/Contents/MacOS/iMutter --check learn
iMutter.app/Contents/MacOS/iMutter --check flow tests/audio/*.wav
```

It gets 484 of the 485 written sentences right. It scored 42 of 45 on the newest batch the first time it saw them, which is closer to what you should expect from new sentences.

## Website

The pages are in `site/pages`. After changing one, run `python3 site/build.py`. `./package.sh` makes the zip that people download.

## Making a release

1. Raise `CFBundleShortVersionString` in `build.sh`.
2. Run `./build.sh`, then the tests, then `./package.sh`.
3. Commit, push, and publish the zip: `gh release create v0.2 site/public/download/iMutter.zip --title "iMutter 0.2"`

"Check for updates" in the app compares that number with its own.

## Help out

Bug reports and ideas are welcome in [Issues](https://github.com/jonahfeinberg/iMutter/issues). For a wrong sentence, include what you said, what it typed, and what you wanted.

## Credits and license

Made by [Jonah Feinberg](https://jonahfeinberg.com), with help from Claude Code.

iMutter's code is open source under the [MIT license](LICENSE): use it, change it and share it for free, as long as you keep the copyright and license with it.

The models are downloaded separately and have their own licenses: [Parakeet](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v2) by NVIDIA and [Gemma](https://huggingface.co/google/gemma-4-E4B-it-qat-q4_0-gguf) by Google. iMutter also uses [FluidAudio](https://github.com/FluidInference/FluidAudio) and [llama.cpp](https://github.com/ggml-org/llama.cpp).
