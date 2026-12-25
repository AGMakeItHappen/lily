#!/bin/zsh
# Builds Lily from the files next to this script and puts it in your own Applications folder.
set -e
cd "${0:A:h}"
if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Apple's developer tools are needed. A window will ask to install them; run this again after."
  xcode-select --install; exit 1
fi
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
echo "Building. This takes a minute or two..."
./build.sh "$work"
osascript -e 'if application id "io.github.agmakeithappen.lily" is running then tell application id "io.github.agmakeithappen.lily" to quit' >/dev/null 2>&1 || true
sleep 1
app="$HOME/Applications/Lily.app"; mkdir -p "$HOME/Applications"
rm -rf "$app"
ditto "$work/Lily.app" "$app"
echo "Installed at $app"
[[ "$1" == "--no-open" ]] || open "$app"
