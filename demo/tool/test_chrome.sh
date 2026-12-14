#!/usr/bin/env bash
# CHROME_EXECUTABLE for Flutter's isolated headless media tests only.
set -eu
case "$(uname -s)" in
  Darwin) chrome='/Applications/Google Chrome.app/Contents/MacOS/Google Chrome' ;;
  *) chrome=google-chrome ;;
esac
exec "${TEST_CHROME:-$chrome}" --mute-audio --autoplay-policy=no-user-gesture-required "$@"
