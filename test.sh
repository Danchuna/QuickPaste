#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/Cache
TEST=CoreTests
if [[ "${1:-}" == "--shortcuts" ]]; then
    TEST=ShortcutTests
    shift
fi
swiftc -swift-version 5 -target "$(uname -m)-apple-macosx13.0" -module-cache-path .build/Cache \
  Sources/{Clipboard,Database,Integration}.swift "Tests/$TEST.swift" -o ".build/$TEST"
".build/$TEST" "$@"
