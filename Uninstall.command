#!/bin/zsh
# Quits Lily and moves the app to the Trash. Your commands are kept.
pkill -x Lily
sleep 1
app="$HOME/Applications/Lily.app"
[[ -d "$app" ]] && mv "$app" "$HOME/.Trash/Lily $(date +%Y%m%d-%H%M%S).app"
echo "Removed. Your commands are still in ~/Library/Application Support/Lily."
echo "If Lily is still listed in System Settings > General > Login Items, remove it there."
