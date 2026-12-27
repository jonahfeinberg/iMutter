<p align="center"><img src="site/public/img/icon.png" width="128" alt="iMutter's icon"></p>

<h1 align="center">iMutter</h1>

<p align="center"><b>You mutter, it gets typed!</b><br>Free Mac dictation by <a href="https://jonahfeinberg.com">Jonah Feinberg</a></p>

Hold **Fn + Space** in any app and talk. It types while you talk, and fixes it if you change your mind. Everything runs locally!

| You say | It types |
| --- | --- |
| "Um, let's meet Tuesday, wait, I meant Thursday." | Let's meet Thursday. |
| "I can't come. Scratch that. I'll be there at 8." | I'll be there at 8. |
| "That was so good, fire emoji." | That was so good 🔥 |

![iMutter's settings](site/public/img/general.webp)

## Install it

Apple silicon Mac, macOS 27, and about 6 GB of space are required. It uses ~4 GB of memory while you talk, so 16+ GB Macs are best.

1. Download **iMutter.zip** from the [latest release](https://github.com/jonahfeinberg/iMutter/releases/latest) and drag the app into Applications.
2. Open it. Your Mac will say it can't check it. Close that.
3. Go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**. (Only do this for apps you trust.)
4. Do the setup.

After an update, you might have to allow the microphone and Accessibility again.

## Use it

| Keys | What happens |
| --- | --- |
| Hold Fn + Space | Talk. Let go when you're done. |
| Tap Fn + Space twice | Talk hands-free. Tap again to stop. |
| Fn + Shift + Space | Types exactly what you say, ums and all |
| Esc | Takes it all back |

Want to hold just Fn? Pick new keys in Settings.

Try saying "scratch that", "change Tuesday to Thursday", "new line", or "bullet eggs, bullet milk". You can also select text and say "make this shorter".

It understands how you would type in different scenarios, so things like texts don't look like professional emails.

## Privacy

Your voice and words never leave your Mac. Everything is stored locally; there's no funny tracking here! :)

The only times iMutter connects to the internet are during setup (to download the models and look for an update), and when you click **Check for updates**.

## How it works

1. **Parakeet** (by NVIDIA) turns your voice into words.
2. It looks for anything to fix. If there's nothing, it skips step 3.
3. **Gemma** (by Google) figures out what you meant.
4. It types it in your style.

## Build it yourself!

You need Xcode 27 and [Homebrew](https://brew.sh).

```bash
git clone https://github.com/jonahfeinberg/iMutter
cd iMutter
brew install llama.cpp
./build.sh
```

| Folder | What's in it |
| --- | --- |
| `Sources/iMutter/Core` | Speech, cleanup and writing style |
| `Sources/iMutter/System` | Keys, microphone, typing and sounds |
| `Sources/iMutter/UI` | The bubble, Settings and setup |
| `runner` | The trick that saves 2.3 GB of memory |
| `sounds` | Code that makes the sounds |
| `tests` | Messy sentences and recordings |
| `site` | The website |

**Test it:** `tests/run.sh tests/*.tsv tests/big/*.tsv`. It gets 558 of 559 right. On 45 it had never seen, it got 42.

**Change the website:** edit `site/pages`, then run `python3 site/build.py`.

**Make a release:** raise the version in `build.sh`, run `./build.sh` and `./package.sh`, push, then:

```bash
gh release create v1.2 site/public/download/iMutter.zip --title "iMutter 1.2"
```

## Plugins

A plugin is a folder in `~/Library/Application Support/iMutter/Plugins` with a `plugin.json` and a script. The script reads what you said and prints what to type instead. `when` is optional.

```json
{ "name": "Shout", "about": "Makes everything uppercase.", "when": "\\bshout\\b", "run": "shout.sh" }
```

They're off until you turn them on. Plugins can do whatever they want, so only use ones you trust.

## Found a bug?

[Tell me here.](https://github.com/jonahfeinberg/iMutter/issues) Include what you said, what it typed, and what you wanted.

## Credits

Made by [Jonah Feinberg](https://jonahfeinberg.com) with help from Claude Code.

It uses [Parakeet](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v2), [Gemma](https://huggingface.co/google/gemma-4-E4B-it-qat-q4_0-gguf), [FluidAudio](https://github.com/FluidInference/FluidAudio) and [llama.cpp](https://github.com/ggml-org/llama.cpp). The models have their own licenses.

My code is under the [MIT license](LICENSE). Use it, change it, share it. Just keep my copyright and the license with it.
