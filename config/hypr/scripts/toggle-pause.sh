#!/bin/sh
# Flip the showmethekey paused state.
set -eu
cur=$(gsettings get one.alynx.showmethekey paused)
if [ "$cur" = "true" ]; then
    gsettings set one.alynx.showmethekey paused false
else
    gsettings set one.alynx.showmethekey paused true
fi
