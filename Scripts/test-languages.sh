#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ! -d .build/TinyScribe.app && $# == 0 ]]; then ./build.sh; fi
mkdir -p .build/test
swiftc -O -target arm64-apple-macosx14.0 -import-objc-header .build/tinyasr/include/tinyasr.h \
    Sources/{Recognition,Formatting,FunctionKey,LanguageCatalog,ModelLibrary,Shortcuts,Microphone}.swift Tests/Engine.swift \
    .build/tinyasr/target/release/libtinyasr.a -o .build/test/languages
say -v Lekha -r 145 -o .build/test/Hindi.aiff 'नमस्ते। आज मौसम बहुत अच्छा है। हम कल सुबह मिलेंगे।'
say -v Mónica -r 145 -o .build/test/Spanish.aiff 'Hola, esta es una prueba de dictado. Nos vemos mañana por la mañana.'
say -v Tingting -r 145 -o .build/test/Chinese.aiff '你好，今天天气很好。我们明天早上见。'
.build/test/languages "${1:-.build/TinyScribe.app/Contents/Resources}" --languages
