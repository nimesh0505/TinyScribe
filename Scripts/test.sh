#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ! -d .build/TinyScribe.app ]]; then ./build.sh; fi
mkdir -p .build/test
swiftc -O -target arm64-apple-macosx14.0 -import-objc-header .build/tinyasr/include/tinyasr.h \
    Sources/{Recognition,Formatting,FunctionKey,LanguageCatalog,ModelLibrary,Shortcuts,Microphone}.swift Tests/Engine.swift \
    .build/tinyasr/target/release/libtinyasr.a -o .build/test/engine
for voice in Samantha Aman Daniel; do
    if [[ ! -s ".build/test/$voice.aiff" ]]; then
        say -v "$voice" -r 145 -o ".build/test/$voice.aiff" "Hello. This is a test of local English dictation. Please send the report tomorrow morning."
    fi
done
samples=(.build/test/{Samantha,Aman,Daniel}.aiff)
if [[ -e .build/test/english-speech.wav ]]; then samples+=(.build/test/english-speech.wav); fi
.build/test/engine "${1:-.build/TinyScribe.app/Contents/Resources}" "${samples[@]}"
swiftc -O Sources/FunctionKey.swift Sources/Shortcuts.swift Tests/ShortcutEvents.swift -o .build/test/shortcuts
.build/test/shortcuts
swiftc -O Sources/Insertion.swift Tests/PasteTests.swift -o .build/test/insertion
.build/test/insertion
