<p align="center"><img src="site/public/img/icon.png" width="128" alt="iMutter's icon"></p>

<h1 align="center">iMutter</h1>

<p align="center"><b>You mutter, it gets typed!</b><br>Free dictation for Mac and Windows by <a href="https://jonahfeinberg.com">Jonah Feinberg</a></p>

Hold **Fn + Space** (or **Ctrl + Windows** on a PC) in any app and talk. It types when you pause, and fixes it if you change your mind. Everything runs locally!

| You say | It types |
| --- | --- |
| "Um, let's meet Tuesday, wait, I meant Thursday." | Let's meet Thursday. |
| "I can't come. Scratch that. I'll be there at 8." | I'll be there at 8. |
| "That was so good, fire emoji." | That was so good 🔥 |
| "Go to the tab about pizza." | (goes to your pizza tab) |

![iMutter's settings](site/public/img/general.webp)

## Install it on a Mac

Apple silicon Mac, macOS 27, and about 6 GB of space are required. It uses ~4 GB of memory while you talk, so 16+ GB Macs are best.

1. Download **iMutter.zip** from the [latest release](https://github.com/jonahfeinberg/iMutter/releases/latest) and open the zip.
2. Open iMutter. Your Mac will ask if you're sure, since it's from the internet. Click **Open**. (Apple checked it for malware!)
3. Click **Move it**, and it puts itself in Applications.
4. Do the setup.

If you're updating from 1.2.1 or older, you might have to allow the microphone and Accessibility again.

**Want it gone?** Go to Settings → General and click **Uninstall**. It deletes the models and puts the app in the Trash. If you just drag the app to the Trash, the models (about 5 GB) stay behind.

## Install it on Windows

Windows 10 or 11, about 7 GB of space, and 16 GB of memory are best. A graphics card makes it a lot faster. It's new, so expect a few bugs!

1. Download **iMutter-Setup.exe** from the [latest release](https://github.com/jonahfeinberg/iMutter/releases/latest) and open it.
2. Windows doesn't know me yet, so click **More info**, then **Run anyway**.
3. Do the setup.

**Want it gone?** Uninstall it like any other app. The models go with it.

**Only want the space back?** On either one, go to Settings → Models and click **Remove**. You can download them again whenever you want.

## Use it

| Keys | What happens |
| --- | --- |
| Hold Fn + Space | Talk. It types when you pause, or when you let go. |
| Tap Fn + Space twice | Talk hands-free. Tap again to stop. |
| Fn + Shift + Space | Types exactly what you say, ums and all |
| Esc | Takes it all back (click **Bring it back** if you didn't mean to) |

On Windows, it's Ctrl + Windows instead of Fn + Space, and you add Shift the same way.

Want different keys? Pick new ones in Settings. (You can click the black shape to get there!)

Your computer goes quiet while you talk, unless you're wearing headphones or in a call. If iMutter gets something wrong, click it in your menu bar (or by the clock on Windows) and choose **That was wrong…**. Fix the words, and it'll remember!

Try saying "scratch that", "quote hello end quote", "change Tuesday to Thursday", "new line", or "bullet eggs, bullet milk". You can also select text and say "make this shorter".

It can do things too! If one of these is all you say, it happens. If it's part of a sentence, it gets typed.

- "New tab", "close this tab", "go to the tab about pizza"
- "Go to Chrome", "open Spotify"
- "Full screen", "minimize this", "scroll down"
- "Search for whale facts", "open Chrome and search for shoes"
- "What's 18% of 42?", then "what was that plus 5?"
- "Set a pasta timer for 8 minutes", "remind me to call Mom at 5"
- "Pause", "next song", "turn it up"
- "Click Sign in", or just "start the timer", if there's a button for it
- "Transcribe the video I'm watching"
- "Send it" or "enter", at the end of a message
- "No no, type it" to undo that and type your words instead

You can make your own commands too. Say "homework time", and it opens the apps and websites you picked! They're in Settings → Assistant, and that's also where you turn all of this off if you only want typing.

**Videos and recordings:** drag a file or a link to where the black shape comes out, and drop it on there. Watching a video? Push your mouse against that side of the screen, and click **Transcribe this video**. Or say "transcribe the video I'm watching". There's also a Transcribe tab in Settings, and you can stop whenever you want. A minute takes less than a second on my M5. For sites like YouTube, it asks before it downloads [yt-dlp](https://github.com/yt-dlp/yt-dlp).

It understands how you would type in different scenarios, so things like texts don't look like professional emails. Long emails get paragraphs.

## Privacy

Your voice never leaves your computer, and neither does what you type with it. Everything is stored locally; there's no funny tracking here! :)

While you talk, it looks at the app you're in so it can spell the names on your screen. That stays on your computer too, and it forgets them when you're done.

iMutter only connects to the internet:

- during setup, to download the models and look for an update
- when it opens and every day at 12, to look for an update (you can turn that off in Settings), and when you click **Check for updates**
- when you ask it to search for something or open a website
- when you give it a link to transcribe (it downloads the sound, and your computer does the rest)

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
| `Sources/iMutter/UI` | The black shape, Settings and setup |
| `runner` | The trick that saves 2.3 GB of memory |
| `windows` | [The Windows version](windows/README.md) |
| `sounds` | Code that makes the sounds |
| `tests` | Messy sentences and recordings |
| `site` | The website |

**Test it:** `tests/run.sh tests/*.tsv tests/big/*.tsv`. It gets 578 of 578 right. On 45 it had never seen, it got 42.

**Change the website:** edit `site/pages`, then run `python3 site/build.py`.

**Make a release:** raise the version in `build.sh`, run `./build.sh` and `./release.sh`, push, then:

```bash
gh release create v1.3 iMutter.zip iMutter-Setup.exe --title "iMutter 1.3"
```

`iMutter-Setup.exe` comes from `windows/ci.sh`. `release.sh` gets the Mac app signed and notarized on my dad's Mac, so it only works for me. It checks everything that comes back before it replaces `iMutter.zip`. If you're making your own version, use `./package.sh` instead. That one isn't notarized, so people have to click **Open Anyway** in System Settings → Privacy & Security.

## Plugins

A plugin is a folder in `~/Library/Application Support/iMutter/Plugins` (or `%LOCALAPPDATA%\iMutter\Plugins`) with a `plugin.json` and a script. The script reads what you said and prints what to type instead. `when` is optional.

```json
{ "name": "Shout", "about": "Makes everything uppercase.", "when": "\\bshout\\b", "run": "shout.sh" }
```

They're off until you turn them on. Plugins can do whatever they want, so only use ones you trust.

## Found a bug?

[Tell me here.](https://github.com/jonahfeinberg/iMutter/issues) Include what you said, what it typed, and what you wanted.

## Credits

Made by [Jonah Feinberg](https://jonahfeinberg.com) with help from Claude Code.

It uses [Parakeet](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v2), [Gemma](https://huggingface.co/google/gemma-4-E4B-it-qat-q4_0-gguf), [FluidAudio](https://github.com/FluidInference/FluidAudio), [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) (on Windows) and [llama.cpp](https://github.com/ggml-org/llama.cpp). Video links use [yt-dlp](https://github.com/yt-dlp/yt-dlp), if you let it. The big letters in the app are [Funnel Display](https://github.com/Dicotype/Funnel). The models have their own licenses.

My code is under the [MIT license](LICENSE). Use it, change it, share it. Just keep my copyright and the license with it.
