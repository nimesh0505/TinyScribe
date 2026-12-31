#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ! -e .build/tinyasr/target/release/libtinyasr.a || ! -d .build/AppIcon.iconset ]]; then ./build.sh; fi
swiftc -target arm64-apple-macosx14.0 -import-objc-header .build/tinyasr/include/tinyasr.h \
  Sources/{Dictation,Formatting,FunctionKey,LanguageCatalog,LanguagePicker,ModelLibrary,Insertion,Microphone,Overlay,Recognition,Shortcuts,Views}.swift \
  Tests/Preview.swift .build/tinyasr/target/release/libtinyasr.a -o .build/previews
.build/previews
for file in .build/{setup,ready,settings,dictionary,hud,languages,languages-dark}.png; do
    sips -Z 710 "$file" --out "${file%.png}-small.png" >/dev/null
done
