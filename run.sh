#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p build
xcrun swiftc -swift-version 5 macos/main.swift -o build/KnowAll
python3 -m venv .venv
.venv/bin/python -m pip install -q -r server/requirements.txt
unset PYTHONPATH
.venv/bin/python -m uvicorn server.app:app --host 127.0.0.1 --port 18764 --no-access-log &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
unset OPENAI_API_KEY
sleep 1
kill -0 "$pid"
./build/KnowAll
