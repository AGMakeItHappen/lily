#!/bin/zsh
# Draws the app icon again.
set -e
cd "${0:A:h}/.."
work=$(mktemp -d -t lily-icon); trap 'rm -rf "$work"' EXIT
mkdir "$work/AppIcon.iconset"
xcrun swiftc -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macos14.0" $(ls Sources/*.swift | grep -v App.swift) Icon/MakeIcon.swift -o "$work/make"
"$work/make" "$work/AppIcon.iconset"
iconutil -c icns "$work/AppIcon.iconset" -o AppIcon.icns
