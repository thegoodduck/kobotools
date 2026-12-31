#!/bin/sh
# Stand-in for chromium.sh in the screencast bench: the fake DevTools peer on fds 3/4.
exec python3 -I "$(cd "$(dirname "$0")" && pwd)/fake_cdp.py"
