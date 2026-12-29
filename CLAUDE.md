# iMutter

The Mac app is in `Sources`, and the Windows app is in `windows`. They do the same things.

**Mac first, then Windows.** Make and test every change in the Mac app. When it's done, bring it to Windows with the steps in `windows/README.md` (`windows/behind.sh` shows what's missing). A bug that's only on Windows gets fixed there directly.

- New test sentences go in `tests`, which both apps use.
- The same words, settings and pages on both, except where the systems differ (Fn + Space or Ctrl + Windows, Mac or PC).
- `./build.sh` replaces `iMutter.app`, and `./release.sh` needs Jonah to type a key. Nothing gets released, pushed to `main` or put on the website unless Jonah says so.
- Both apps have the same version number: `build.sh`, `windows/Directory.Build.props`, `windows/App/App.csproj` and `windows/installer/iMutter.iss`.
- A release needs `iMutter.zip`, since Macs look at the newest one. `iMutter-Setup.exe` goes in the same release.
- For the website, edit `site/pages` and run `python3 site/build.py`. Jonah uploads `site/public`.
