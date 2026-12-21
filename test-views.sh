#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/Cache
swiftc -swift-version 5 -target "$(uname -m)-apple-macosx13.0" -module-cache-path .build/Cache \
    Sources/{Clipboard,Collections,Components,Database,Integration,MainView,Model,QuickPanel,Settings}.swift \
    Tests/ViewTests.swift -o .build/ViewTests
.build/ViewTests
