#!/bin/zsh
# Builds Lily.app into the folder given. Usage: ./build.sh folder [arm64|x86_64|universal]
set -e
out="${1:?Say which folder to build into}"; mkdir -p "$out"; out="${out:A}"
arch="${2:-$(uname -m)}"
cd "${0:A:h}"
app="$out/Lily.app"; work=$(mktemp -d -t lily-build); trap 'rm -rf "$work"' EXIT
[[ "$arch" == universal ]] && kinds=(arm64 x86_64) || kinds=($arch)
pids=()
for a in $kinds; do
  xcrun --sdk macosx swiftc -swift-version 5 -O -wmo -parse-as-library -target "$a-apple-macos14.0" Sources/*.swift \
    -Xlinker -weak_framework -Xlinker Translation -Xlinker -weak_framework -Xlinker FoundationModels -o "$work/$a" & pids+=($!)
done
for p in $pids; do wait $p; done
rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
lipo -create "$work"/${^kinds} -output "$app/Contents/MacOS/Lily"
cp Info.plist "$app/Contents/Info.plist"
cp AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
# Set LILY_SIGN to a signing identity of yours to keep permissions between builds. Without one it is signed for this Mac only.
codesign --force --sign "${LILY_SIGN:--}" "$app"
echo "Built $app"
