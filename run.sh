#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p build
python3 macos/build_samples.py
xcrun swiftc -swift-version 5 macos/main.swift macos/Client.swift build/Samples.swift -o build/KnowAll
exec ./build/KnowAll
