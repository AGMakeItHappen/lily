#!/bin/zsh
# Runs the app tests in a folder of their own. VOICES=folder keeps the made-up voices for next time. PICTURES=folder saves what the windows look like.
set -e
cd "${0:A:h}/../.."
work=$(mktemp -d -t lily-test); trap 'rm -rf "$work"' EXIT
mkdir -p "$work/home/Library/Application Support/Lily" "$work/voices"
echo '{"micOn": false, "welcomed": true}' > "$work/home/Library/Application Support/Lily/settings.json"
xcrun swiftc -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macos14.0" $(ls Sources/*.swift | grep -v App.swift) Tests/app/AppTests.swift -o "$work/tests" &
if [[ -n "$VOICES" && -n "$(ls "$VOICES" 2>/dev/null)" ]]; then :
else
  # Made by the Mac's voices and written to files, so nothing is heard.
  VOICES="${VOICES:-$work/voices}"; mkdir -p "$VOICES"; cd "$VOICES"
  for v in Samantha Daniel Karen Rishi Moira; do
    ( for n in Marigold Lily; do
        i=0; for r in 150 165 180 195 170; do say -v $v -r $r -o $v-$n-$i.wav --data-format=LEI16@16000 "[[pbas $((44 + i * 2))]] $n"; i=$((i + 1)); done
        i=0; for t in "$n, open Safari" "so anyway $n what time is it" "hey $n play some music on Spotify" "$n volume up"; do say -v $v -r 185 -o $v-yes-$n-$i.wav --data-format=LEI16@16000 "$t"; i=$((i + 1)); done
        i=0; for t in "I love this game, open the door" "he told me it was really silly" "look at the calendar on the wall" "a merry old gold ring" "you have to live a little" "can you pass me the lemonade please" "marry the golden one" "the hill is hilly, love it"; do say -v $v -r 185 -o $v-no-$n-$i.wav --data-format=LEI16@16000 "$t"; i=$((i + 1)); done
      done ) &
  done
fi
wait
# Two parts at the same time, each in a folder of its own.
cp -R "$work/home" "$work/home2"
failed=0
CFFIXED_USER_HOME="$work/home2" PART=voice VOICES="$VOICES" "$work/tests" > "$work/voice.txt" 2>&1 & part=$!
CFFIXED_USER_HOME="$work/home" PART=rest VOICES="$VOICES" "$work/tests" || failed=1
wait $part || failed=1
cat "$work/voice.txt"
exit $failed
