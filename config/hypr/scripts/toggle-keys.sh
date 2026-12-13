#!/bin/sh
# Toggle the showmethekey overlay.
# File name avoids the target string on purpose,
# so pkill -f never matches this script itself.
set -eu
if pgrep -f "showmethekey-gtk" >/dev/null 2>&1; then
    pkill -f "showmethekey-gtk"
else
    exec showmethekey-gtk -A -C -k
fi
