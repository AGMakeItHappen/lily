#!/bin/zsh
# Checks what the words mean. Opens nothing.
set -e
cd "${0:A:h}/.."
work=$(mktemp -d -t lily-core); trap 'rm -rf "$work"' EXIT
xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" Sources/Core.swift Sources/Abilities.swift Sources/Phrasing.swift Sources/Voice.swift Sources/Brain.swift Sources/Editing.swift Sources/Vocabulary.swift Sources/CalendarJob.swift Sources/Shortcuts.swift Sources/RoutineJob.swift Sources/FinderJob.swift Sources/LaterJob.swift Sources/CheckJob.swift Sources/PeopleJob.swift Sources/WatchJob.swift Sources/LineJob.swift Sources/KeepJob.swift Sources/Sums.swift Sources/HabitJob.swift Sources/VideoJob.swift Sources/LinkJob.swift Sources/PictureJob.swift Sources/OwnJob.swift Sources/Moon.swift Sources/ChoiceJob.swift Sources/TriggerJob.swift Sources/InsertJob.swift Sources/LookJob.swift Sources/FindJob.swift Sources/Lesson.swift Tests/main.swift -o "$work/tests"
"$work/tests"
