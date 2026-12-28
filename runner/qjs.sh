#!/bin/sh
# yt-dlp needs something that runs JavaScript for YouTube links. Every Mac has one, so this passes scripts on to it, the way QuickJS would take them.
case "$1" in
  --script) exec /System/Library/Frameworks/JavaScriptCore.framework/Versions/Current/Helpers/jsc -e 'globalThis.console={log:(...a)=>print(...a)}' "$2" ;;
  *) echo "QuickJS-ng version 1.0.0"; exit 1 ;;
esac
