#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
Scripts/prepare.sh
app=".build/TinyScribe.app"
resources="$app/Contents/Resources"
mkdir -p "$app/Contents/MacOS" "$resources" .build/AppIcon.iconset
plutil -lint Info.plist
cp Info.plist "$app/Contents/Info.plist"
swift Scripts/Icon.swift
iconutil -c icns .build/AppIcon.iconset -o "$resources/AppIcon.icns"
cp .build/tinyasr/LICENSE "$resources/TinyASR-LICENSE.txt"
cp Scripts/Silero-LICENSE.txt "$resources/"
for file in .build/tinyasr/models/*.gz; do
    gzip -dc "$file" > "$resources/$(basename "$file" .gz)"
done
swiftc -Osize -whole-module-optimization -target arm64-apple-macosx14.0 -Xlinker -dead_strip \
    -import-objc-header .build/tinyasr/include/tinyasr.h Sources/*.swift \
    .build/tinyasr/target/release/libtinyasr.a -o "$app/Contents/MacOS/TinyScribe"
codesign --force --sign - --identifier local.tinyscribe.desktop "$app"
codesign --verify --strict --verbose=2 "$app"
du -sh "$app"
