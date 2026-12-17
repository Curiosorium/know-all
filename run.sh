#!/bin/bash
set -eu
cd "$(dirname "$0")"
echo "[1/4] 检查 Mac 开发工具"
if ! xcrun --find swiftc >/dev/null || ! command -v python3 >/dev/null; then
  echo "请检查 Swift 和 Python 3。若未安装 Apple 开发工具，请运行 xcode-select --install" >&2
  exit 1
fi
echo "[2/4] 准备离线样例"
mkdir -p build
python3 macos/build_samples.py
echo "[3/4] 编译 Swift，首次编译可能需要一些时间"
xcrun swiftc -swift-version 5 macos/main.swift macos/Client.swift build/Samples.swift -o build/KnowAll
echo "[4/4] 正在启动。请查看屏幕顶部菜单栏 KNOW-ALL → API 设置。运行期间终端会保持占用。"
exec ./build/KnowAll
