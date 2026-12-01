#!/bin/bash
# PeakShot Quick Launcher
DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" >/dev/null 2>&1 && pwd )"
cd "$DIR"

if command -v godot &> /dev/null; then
    godot
elif [ -f "/opt/homebrew/bin/godot" ]; then
    /opt/homebrew/bin/godot
elif [ -d "/Applications/Godot.app" ]; then
    open -a Godot --args --path "$DIR"
else
    echo "Godot not found in PATH. Please open Godot and select this folder."
fi
