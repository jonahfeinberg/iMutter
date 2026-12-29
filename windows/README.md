# iMutter for Windows

The Windows version, written in C#. It does what the Mac one does, and it gets every change after the Mac does.

| Folder | What's in it |
| --- | --- |
| `Core` | Speech, cleanup and writing style. Works on any computer. |
| `App` | Everything that needs Windows: keys, microphone, typing, and all the pages |
| `Checks` | Tests for `Core` |
| `installer` | Makes `iMutter-Setup.exe` |

## Mac first, then Windows

1. Make the change on the Mac, test it, and commit it.
2. Run `windows/behind.sh`. It lists what the Mac has and Windows doesn't. `windows/behind.sh diff` shows the code.
3. Do the same thing here. The Swift files and the C# files have the same names (`Core/Clicking.cs` is `System/Clicker.swift`, and `Pages.cs` is `SettingsWindow.swift`).
4. Run `windows/test.sh`. It uses the same sentences in `tests` as the Mac, so both have to get them right.
5. Commit, then run `windows/ci.sh some-folder`. GitHub's Windows computers try everything, and the folder gets the installer and pictures of every page.
6. Run `windows/behind.sh done` and commit that too.

Both versions go in the same release: `iMutter.zip` for Macs and `iMutter-Setup.exe` for Windows. Each app only looks for its own file.

## Build it

You need the .NET 11 SDK. It compiles on a Mac too, but only runs on Windows.

```bash
dotnet publish windows/App -c Release -o windows/out/app
```

That's everything but the model runner and the installer. `.github/workflows/windows.yml` has every step.

Fun fact: it isn't signed, because that costs money. That's why Windows says it doesn't know me.
